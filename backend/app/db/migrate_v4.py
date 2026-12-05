"""
Database migration v4: Create `chat_messages` table in Neon Postgres.

Does NOT drop, recreate, or alter any existing tables.
Idempotent — safe to run multiple times (checkfirst=True).

Usage:
    cd backend
    python -m app.db.migrate_v4
"""

import os
import sys

from dotenv import load_dotenv
from sqlalchemy import create_engine

from app.db.database import Base
from app.db.models import ChatMessage

load_dotenv()

DATABASE_URL = os.environ.get("DATABASE_URL_UNPOOLED")
if not DATABASE_URL:
    print("ERROR: DATABASE_URL_UNPOOLED not set in .env")
    sys.exit(1)

if DATABASE_URL.startswith("postgresql://"):
    DATABASE_URL = DATABASE_URL.replace("postgresql://", "postgresql+psycopg2://", 1)


def run_migration() -> None:
    """Create only the `chat_messages` table."""
    engine = create_engine(DATABASE_URL)
    Base.metadata.create_all(bind=engine, tables=[ChatMessage.__table__], checkfirst=True)
    engine.dispose()
    print("Migration v4 complete: chat_messages table ensured.")


if __name__ == "__main__":
    run_migration()

