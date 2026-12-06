"""
Database migration v5: Add nullable age, sex, and activity_level columns to
`user_profiles`, and create `nutrition_plans` table in Neon Postgres.

Does NOT drop, recreate, or alter any other tables or columns.
Idempotent — safe to run multiple times.

Usage:
    cd backend && python -m app.db.migrate_v5
"""

import os
import sys

from dotenv import load_dotenv
from sqlalchemy import create_engine, text

from app.db.database import Base
from app.db.models import NutritionPlan

load_dotenv()

DATABASE_URL = os.environ.get("DATABASE_URL_UNPOOLED")
if not DATABASE_URL:
    print("ERROR: DATABASE_URL_UNPOOLED not set in .env")
    sys.exit(1)

if DATABASE_URL.startswith("postgresql://"):
    DATABASE_URL = DATABASE_URL.replace("postgresql://", "postgresql+psycopg2://", 1)


def run_migration() -> None:
    """Add nullable profile columns and create the `nutrition_plans` table."""
    engine = create_engine(DATABASE_URL)

    with engine.begin() as conn:
        conn.execute(
            text("ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS age INTEGER;")
        )
        conn.execute(
            text("ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS sex VARCHAR(20);")
        )
        conn.execute(
            text(
                "ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS activity_level VARCHAR(30);"
            )
        )

    Base.metadata.create_all(
        bind=engine, tables=[NutritionPlan.__table__], checkfirst=True
    )
    engine.dispose()
    print(
        "Migration v5 complete: user_profiles columns and nutrition_plans table ensured."
    )


if __name__ == "__main__":
    run_migration()
