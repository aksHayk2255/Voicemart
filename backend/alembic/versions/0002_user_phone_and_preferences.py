"""Add phone_number to users and auto_speak_screens + theme_mode to user_preferences.

Revision ID: 0002_user_phone_and_preferences
Revises: 0001_initial_schema
Create Date: 2026-12-16
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "0002_user_phone_and_preferences"
down_revision: Union[str, None] = "0001_initial_schema"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "users",
        sa.Column("phone_number", sa.String(length=32), nullable=True),
    )
    op.add_column(
        "user_preferences",
        sa.Column(
            "auto_speak_screens",
            sa.Boolean(),
            nullable=False,
            server_default=sa.true(),
        ),
    )
    op.add_column(
        "user_preferences",
        sa.Column(
            "theme_mode",
            sa.String(length=16),
            nullable=False,
            server_default="system",
        ),
    )
    op.create_check_constraint(
        "ck_user_preferences_theme_mode",
        "user_preferences",
        "theme_mode IN ('system', 'light', 'dark')",
    )


def downgrade() -> None:
    op.drop_constraint(
        "ck_user_preferences_theme_mode",
        "user_preferences",
        type_="check",
    )
    op.drop_column("user_preferences", "theme_mode")
    op.drop_column("user_preferences", "auto_speak_screens")
    op.drop_column("users", "phone_number")
