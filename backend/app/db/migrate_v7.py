"""
Database migration v7: Link `nutrition_plans` to `workout_schedules` so users
can keep up to 1 tailored NutritionPlan per WorkoutSchedule (up to 5 total),
plus 1 optional standalone NutritionPlan when no workout plan is selected.

Does NOT drop or recreate existing tables. Idempotent — safe to run repeatedly.

Usage:
    cd backend
    python -m app.db.migrate_v7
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
    """Add workout_schedule_id FK and swap unique index to per-workout-plan uniqueness."""
    engine = create_engine(DATABASE_URL)
    with engine.begin() as conn:
        conn.execute(
            text(
                """
                ALTER TABLE nutrition_plans
                ADD COLUMN IF NOT EXISTS workout_schedule_id INTEGER
                REFERENCES workout_schedules(id) ON DELETE CASCADE;
                """
            )
        )
        conn.execute(
            text("DROP INDEX IF EXISTS uq_nutrition_plans_one_per_user;")
        )
        # Drop any unnamed/named unique constraint on user_id only if created directly.
        conn.execute(
            text(
                """
                DO $$
                DECLARE
                    c_name text;
                BEGIN
                    FOR c_name IN
                        SELECT con.conname
                        FROM pg_constraint con
                        JOIN pg_class rel ON rel.oid = con.conrelid
                        JOIN pg_attribute att ON att.attrelid = rel.oid AND att.attnum = ANY(con.conkey)
                        WHERE rel.relname = 'nutrition_plans'
                          AND con.contype = 'u'
                          AND array_length(con.conkey, 1) = 1
                          AND att.attname = 'user_id'
                    LOOP
                        EXECUTE format('ALTER TABLE nutrition_plans DROP CONSTRAINT %I', c_name);
                    END LOOP;
                END $$;
                """
            )
        )
        # Link existing orphan nutrition plan to the user's current active workout plan (if any).
        conn.execute(
            text(
                """
                UPDATE nutrition_plans np
                SET workout_schedule_id = ws.id
                FROM workout_schedules ws
                WHERE np.workout_schedule_id IS NULL
                  AND ws.user_id = np.user_id
                  AND ws.is_active = true
                  AND NOT EXISTS (
                      SELECT 1 FROM nutrition_plans existing
                      WHERE existing.user_id = np.user_id
                        AND existing.workout_schedule_id = ws.id
                  );
                """
            )
        )
        conn.execute(
            text(
                """
                CREATE INDEX IF NOT EXISTS ix_nutrition_plans_workout_schedule_id
                ON nutrition_plans (workout_schedule_id);
                """
            )
        )
        conn.execute(
            text(
                """
                CREATE UNIQUE INDEX IF NOT EXISTS uq_nutrition_plans_per_workout
                ON nutrition_plans (user_id, workout_schedule_id)
                WHERE workout_schedule_id IS NOT NULL;
                """
            )
        )
        conn.execute(
            text(
                """
                CREATE UNIQUE INDEX IF NOT EXISTS uq_nutrition_plans_standalone_per_user
                ON nutrition_plans (user_id)
                WHERE workout_schedule_id IS NULL;
                """
            )
        )
    engine.dispose()
    print(
        "Migration v7 complete: nutrition_plans linked to workout_schedules (1 per active workout plan)."
    )


if __name__ == "__main__":
    run_migration()

