"""Gentle 4-call post-fix latency & TTFT check respecting Free Tier rate limits."""

import asyncio
import json
import sys
import time
from pathlib import Path

from dotenv import load_dotenv
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session

ROOT = Path(__file__).resolve().parent.parent
BACKEND = ROOT / "backend"
sys.path.insert(0, str(BACKEND))
load_dotenv(BACKEND / ".env")

from app.db.database import engine
from app.db.models import User
from app.routers.coach import get_current_user, get_db
from app.services import llm_service
from app.utils.schemas import ScheduleRequest
from main import app


async def bench_direct() -> None:
    t0 = time.perf_counter()
    nut = await llm_service.evaluate_nutrition("chicken breast", 150.0, "grams", "food")
    nut_ms = round((time.perf_counter() - t0) * 1000, 1)
    print(f"Nutrition post-fix: {nut_ms}ms -> consumable={nut.is_consumable}, cal={nut.calories}", flush=True)

    await asyncio.sleep(1.5)

    t0 = time.perf_counter()
    sched = await llm_service.generate_schedule_with_notes(
        {"weight_kg": 72.0, "height_cm": 175.0, "fitness_goal": "Build endurance"},
        ScheduleRequest(time_slot="Morning", intensity_level="Intermediate", equipment=False),
    )
    sched_ms = round((time.perf_counter() - t0) * 1000, 1)
    print(
        f"Schedule post-fix: {sched_ms}ms -> title={sched.get('plan_title')!r}, count={len(sched.get('exercises', []))}",
        flush=True,
    )


def main() -> None:
    asyncio.run(bench_direct())
    time.sleep(1.5)

    conn = engine.connect()
    outer_tx = conn.begin()
    db = Session(bind=conn, join_transaction_mode="create_savepoint")
    try:
        user = db.execute(select(User).limit(1)).scalar_one()
        app.dependency_overrides[get_current_user] = lambda: user
        app.dependency_overrides[get_db] = lambda: db

        with TestClient(app) as client:
            for idx, msg in enumerate(
                [
                    "Give 2 short squat depth cues.",
                    "What is my active workout plan and recent weekly activity?",
                ],
                1,
            ):
                t0 = time.perf_counter()
                ttft = None
                chunks = 0
                reply_len = 0
                status_events = []
                with client.stream("POST", "/coach/chat/stream", json={"message": msg}) as resp:
                    assert resp.status_code == 200, resp.text
                    for line in resp.iter_lines():
                        if not line.startswith("data:"):
                            continue
                        ev = json.loads(line[5:].strip())
                        if ev["type"] == "status":
                            status_events.append(ev["text"])
                        elif ev["type"] == "delta":
                            if ttft is None:
                                ttft = round((time.perf_counter() - t0) * 1000, 1)
                            chunks += 1
                        elif ev["type"] == "done":
                            reply_len = len(ev["reply"])
                tot = round((time.perf_counter() - t0) * 1000, 1)
                print(
                    f"Coach SSE turn {idx}: TTFT={ttft}ms | total={tot}ms | "
                    f"chunks={chunks} | chars={reply_len} | status={status_events}",
                    flush=True,
                )
                time.sleep(1.5)
    finally:
        app.dependency_overrides.clear()
        db.close()
        outer_tx.rollback()
        conn.close()


if __name__ == "__main__":
    main()

