"""
Database migration v6: Add `is_active`, `plan_title`, and `coach_note` columns
to `workout_schedules` and enforce at most one active plan per user.

Does NOT drop or recreate any existing tables.
Idempotent - safe to run multiple times.

Usage:
    cd backend
    python -m app.db.migrate_v6
"""

import os
import sys

from dotenv import load_dotenv
from sqlalchemy import create_engine, text

load_dotenv()

DATABASE_URL = os.environ.get("DATABASE_URL_UNPOOLED")
if not DATABASE_URL:
    print("ERROR: DATABASE_URL_UNPOOLED not set in .env")
    sys.exit(1)

if DATABASE_URL.startswith("postgresql://"):
    DATABASE_URL = DATABASE_URL.replace("postgresql://", "postgresql+psycopg2://", 1)


def run_migration() -> None:
    """Safely extend workout_schedules for active-plan selection and metadata."""
    engine = create_engine(DATABASE_URL)
    with engine.begin() as conn:
        conn.execute(
            text(
                """
                ALTER TABLE workout_schedules
                ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT false,
                ADD COLUMN IF NOT EXISTS plan_title VARCHAR(150),
                ADD COLUMN IF NOT EXISTS coach_note TEXT;
                """
            )
        )
        # Ensure at most one existing plan per user is active, and promote the
        # latest plan if a user has saved plans with none marked active yet.
        conn.execute(
            text(
                """
                WITH ranked AS (
                    SELECT id, user_id,
                           ROW_NUMBER() OVER (
                               PARTITION BY user_id
                               ORDER BY is_active DESC, id DESC
                           ) AS rn
                    FROM workout_schedules
                )
                UPDATE workout_schedules ws
                SET is_active = (ranked.rn = 1)
                FROM ranked
                WHERE ws.id = ranked.id;
                """
            )
        )
        conn.execute(
            text(
                """
                CREATE UNIQUE INDEX IF NOT EXISTS uq_workout_schedules_one_active_per_user
                ON workout_schedules (user_id)
                WHERE is_active = true;
                """
            )
        )
        conn.execute(
            text(
                """
                CREATE INDEX IF NOT EXISTS ix_workout_logs_user_id_logged_at
                ON workout_logs (user_id, logged_at);
                """
            )
        )
    engine.dispose()
    print("Migration v6 complete: workout_schedules columns, unique active-plan index, and workout_logs composite index ensured.")


if __name__ == "__main__":
    run_migration()

