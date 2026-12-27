"""Structured JSON logging configuration with secret and PII redaction."""

import json
import logging
import re
import sys
from datetime import datetime, timezone
from typing import Any, Dict

_SECRET_PATTERNS = [
    (re.compile(r"AIza[0-9A-Za-z_\-]{12,}"), "[REDACTED_API_KEY]"),
    (re.compile(r"Bearer\s+[A-Za-z0-9\-_\.=]+", re.IGNORECASE), "Bearer [REDACTED_TOKEN]"),
    (
        re.compile(r"(postgresql(?:\+\w+)?://[^:\s]+:)[^@\s]+(@)", re.IGNORECASE),
        r"\1[REDACTED_DB_PASSWORD]\2",
    ),
    (
        re.compile(
            r'("(?:password|hashed_password|jwt_secret_key|secret|token|api_key)"\s*:\s*")[^"]*(")',
            re.IGNORECASE,
        ),
        r"\1[REDACTED]\2",
    ),
]


def scrub_sensitive_text(text: str) -> str:
    """Redact API keys, JWTs, database passwords, and credential fields from logs."""
    cleaned = str(text or "")
    for pattern, replacement in _SECRET_PATTERNS:
        cleaned = pattern.sub(replacement, cleaned)
    return cleaned


class JsonFormatter(logging.Formatter):
    """Formats log records as single-line structured JSON with scrubbed fields."""

    def format(self, record: logging.LogRecord) -> str:
        payload: Dict[str, Any] = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "level": record.levelname,
            "logger": record.name,
            "message": scrub_sensitive_text(record.getMessage()),
        }
        if record.exc_info:
            payload["exception"] = scrub_sensitive_text(self.formatException(record.exc_info))
        for key in ("request_id", "path", "method", "status_code", "duration_ms", "agent", "error_code"):
            if hasattr(record, key):
                val = getattr(record, key)
                payload[key] = scrub_sensitive_text(val) if isinstance(val, str) else val
        return json.dumps(payload, default=str)


def configure_logging(log_level: str = "INFO") -> None:
    """Configure root and uvicorn loggers to emit structured JSON logs."""
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JsonFormatter())

    level = str(log_level or "INFO").upper()
    root_logger = logging.getLogger()
    root_logger.handlers.clear()
    root_logger.addHandler(handler)
    root_logger.setLevel(level)

    for logger_name in ("uvicorn", "uvicorn.error", "uvicorn.access"):
        target = logging.getLogger(logger_name)
        target.handlers.clear()
        target.addHandler(handler)
        target.propagate = False
