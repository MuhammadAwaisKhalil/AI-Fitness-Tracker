"""
Database migration v3: Create user_profiles, nutrition_logs, workout_logs,
and workout_schedules tables in Neon Postgres.

Does NOT drop, recreate, or alter the existing `users` table.
Idempotent — safe to run multiple times (checkfirst=True).

Usage:
    cd backend
    python -m app.db.migrate_v3
"""

import os
import sys

from dotenv import load_dotenv
from sqlalchemy import create_engine

from app.db.database import Base
from app.db.models import (  # noqa: F401
    NutritionLog,
    UserProfile,
    WorkoutLog,
    WorkoutSchedule,
)

load_dotenv()

DATABASE_URL = os.environ.get("DATABASE_URL_UNPOOLED")
if not DATABASE_URL:
    print("ERROR: DATABASE_URL_UNPOOLED not set in .env")
    sys.exit(1)

if DATABASE_URL.startswith("postgresql://"):
    DATABASE_URL = DATABASE_URL.replace("postgresql://", "postgresql+psycopg2://", 1)


def run_migration() -> None:
    """Create only the 4 new tables; leave `users` untouched."""
    engine = create_engine(DATABASE_URL)
    target_tables = [
        UserProfile.__table__,
        NutritionLog.__table__,
        WorkoutLog.__table__,
        WorkoutSchedule.__table__,
    ]
    Base.metadata.create_all(bind=engine, tables=target_tables, checkfirst=True)
    engine.dispose()
    print("Migration v3 complete: user_profiles, nutrition_logs, workout_logs, workout_schedules ensured.")


if __name__ == "__main__":
    run_migration()

