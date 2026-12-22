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
    with engine.begin() as conn:
        # Enforce at most 1 saved nutrition plan per user: keep only the newest row
        # if duplicates exist before creating the unique index.
        conn.execute(
            text(
                """
                WITH ranked AS (
                    SELECT id,
                           ROW_NUMBER() OVER (
                               PARTITION BY user_id
                               ORDER BY created_at DESC, id DESC
                           ) AS rn
                    FROM nutrition_plans
                )
                DELETE FROM nutrition_plans np
                USING ranked
                WHERE np.id = ranked.id AND ranked.rn > 1;
                """
            )
        )
        conn.execute(
            text(
                """
                CREATE UNIQUE INDEX IF NOT EXISTS uq_nutrition_plans_one_per_user
                ON nutrition_plans (user_id);
                """
            )
        )
    engine.dispose()
    print(
        "Migration v5 complete: user_profiles columns, nutrition_plans table, and 1-plan unique index ensured."
    )


if __name__ == "__main__":
    run_migration()
