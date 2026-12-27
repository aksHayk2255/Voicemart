"""PostgreSQL production backup, restoration, and verification utility for VoiceMart AI."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
from typing import Optional
from urllib.parse import urlparse


def _find_pg_tool(tool_name: str) -> str:
    found = shutil.which(tool_name)
    if found:
        return found
    win_default = Path(r"C:\Users\aksha\postgresql\17\bin") / f"{tool_name}.exe"
    if win_default.exists():
        return str(win_default)
    raise FileNotFoundError(
        f"PostgreSQL utility '{tool_name}' was not found on PATH or at {win_default}."
    )


def _normalize_libpq_url(sqlalchemy_url: str) -> tuple[str, Optional[str]]:
    """Strip SQLAlchemy driver suffix (+psycopg) and extract password out of CLI args cleanly."""
    clean = sqlalchemy_url.replace("postgresql+psycopg://", "postgresql://", 1)
    parsed = urlparse(clean)
    password = parsed.password
    if password is not None:
        netloc_no_pw = parsed.hostname or "localhost"
        if parsed.port:
            netloc_no_pw = f"{netloc_no_pw}:{parsed.port}"
        if parsed.username:
            netloc_no_pw = f"{parsed.username}@{netloc_no_pw}"
        clean = parsed._replace(netloc=netloc_no_pw).geturl()
    return clean, password


def run_backup(database_url: str, output_file: Path) -> None:
    pg_dump = _find_pg_tool("pg_dump")
    libpq_url, password = _normalize_libpq_url(database_url)
    output_file.parent.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    if password:
        env["PGPASSWORD"] = password
    cmd = [
        pg_dump,
        "--format=custom",
        "--no-owner",
        "--no-privileges",
        "--file",
        str(output_file),
        libpq_url,
    ]
    subprocess.run(cmd, env=env, check=True)
    print(f"Backup created successfully: {output_file} ({output_file.stat().st_size} bytes)")


def run_restore(database_url: str, backup_file: Path, *, recreate_db: bool = False) -> None:
    if not backup_file.exists():
        raise FileNotFoundError(f"Backup file does not exist: {backup_file}")
    pg_restore = _find_pg_tool("pg_restore")
    psql = _find_pg_tool("psql")
    libpq_url, password = _normalize_libpq_url(database_url)
    parsed = urlparse(libpq_url)
    db_name = parsed.path.lstrip("/")
    admin_url = parsed._replace(path="/postgres").geturl()

    env = os.environ.copy()
    if password:
        env["PGPASSWORD"] = password

    if recreate_db and db_name:
        subprocess.run(
            [
                psql,
                admin_url,
                "-v",
                "ON_ERROR_STOP=1",
                "-c",
                f'DROP DATABASE IF EXISTS "{db_name}";',
            ],
            env=env,
            check=True,
        )
        subprocess.run(
            [
                psql,
                admin_url,
                "-v",
                "ON_ERROR_STOP=1",
                "-c",
                f'CREATE DATABASE "{db_name}";',
            ],
            env=env,
            check=True,
        )

    cmd = [
        pg_restore,
        "--clean",
        "--if-exists",
        "--no-owner",
        "--no-privileges",
        "--dbname",
        libpq_url,
        str(backup_file),
    ]
    subprocess.run(cmd, env=env, check=True)

    # Verify restored core tables cleanly
    verify_sql = (
        "SELECT "
        "(SELECT COUNT(*) FROM categories) AS categories_count, "
        "(SELECT COUNT(*) FROM products) AS products_count, "
        "(SELECT COUNT(*) FROM users) AS users_count;"
    )
    subprocess.run([psql, libpq_url, "-c", verify_sql], env=env, check=True)
    print(f"Restore and verification succeeded against database '{db_name}'.")


def main() -> int:
    parser = argparse.ArgumentParser(description="VoiceMart AI PostgreSQL Backup & Restore Tool")
    sub = parser.add_subparsers(dest="command", required=True)

    b = sub.add_parser("backup", help="Create a compressed custom pg_dump backup")
    b.add_argument("--database-url", required=True, help="Source PostgreSQL URL")
    b.add_argument("--output", required=True, help="Target .dump file path")

    r = sub.add_parser("restore", help="Restore a .dump backup into target PostgreSQL database")
    r.add_argument("--database-url", required=True, help="Target PostgreSQL URL (use separate test DB when verifying)")
    r.add_argument("--input", required=True, help="Source .dump file path")
    r.add_argument("--recreate-db", action="store_true", help="Drop and recreate target DB cleanly before restore")

    args = parser.parse_args()
    if args.command == "backup":
        run_backup(args.database_url, Path(args.output))
    elif args.command == "restore":
        run_restore(args.database_url, Path(args.input), recreate_db=bool(args.recreate_db))
    return 0


if __name__ == "__main__":
    sys.exit(main())
