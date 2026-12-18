"""
Verifies:
1. Concurrent 5-plan race condition against real Neon Postgres (4 existing plans +
   2 simultaneous POST /coach/schedule/generate calls simulating an internet-drop
   retry -> strictly 5 plans total, 1 returns 201 and 1 returns 400, 1 active plan).
2. Prompt token count (>= 1024 tokens for Gemini explicit context caching).
3. Live SSE streaming endpoint POST /coach/chat/stream (minimal API calls to respect Free Tier).
"""

import asyncio
import json
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import date
from pathlib import Path
from unittest.mock import patch

from dotenv import load_dotenv
from fastapi.testclient import TestClient
from google.genai import types
from sqlalchemy import delete, func, select
from sqlalchemy.orm import Session

ROOT = Path(__file__).resolve().parent.parent
BACKEND = ROOT / "backend"
sys.path.insert(0, str(BACKEND))
load_dotenv(BACKEND / ".env")

from app.db.database import SessionLocal, engine
from app.db.models import User, WorkoutSchedule
from app.routers.coach import get_current_user, get_db
from app.services import llm_service
from main import app


def test_5_plan_race_condition() -> None:
    """Two concurrent POST /coach/schedule/generate requests at 4/5 plans must yield max 5."""
    print("=== Test 1: Concurrent 5-Plan Race Condition (Neon Postgres) ===", flush=True)
    setup_db = SessionLocal()
    # Clean up any leftover race_test users from cancelled runs first.
    stale_ids = list(
        setup_db.execute(
            select(User.id).where(User.email.like("race_test_%"))
        ).scalars()
    )
    if stale_ids:
        setup_db.execute(delete(WorkoutSchedule).where(WorkoutSchedule.user_id.in_(stale_ids)))
        setup_db.execute(delete(User).where(User.id.in_(stale_ids)))
        setup_db.commit()

    test_uid: int | None = None
    try:
        user = User(
            email=f"race_test_{int(time.time())}@example.com",
            username=f"race_test_{int(time.time())}",
            auth_provider="local",
        )
        setup_db.add(user)
        setup_db.flush()
        test_uid = user.id

        for i in range(4):
            setup_db.add(
                WorkoutSchedule(
                    user_id=test_uid,
                    scheduled_date=date.today(),
                    time_slot="Morning",
                    intensity_level="Intermediate",
                    equipment_available=False,
                    exercises=[{"exercise_name": "Squat", "sets": 3, "reps": 10, "estimated_duration": "5m"}],
                    synced_to_calendar=False,
                    is_active=(i == 3),
                    plan_title=f"Seed Plan {i + 1}",
                )
            )
        setup_db.commit()

        # Both concurrent requests enter the LLM stage simultaneously while count == 4.
        barrier = threading.Barrier(2, timeout=15)

        async def slow_mock_llm(*args, **kwargs):
            await asyncio.to_thread(barrier.wait)
            return {
                "plan_title": "Concurrent Plan",
                "coach_note": "Keep steady form.",
                "exercises": [{"exercise_name": "Push-Up", "sets": 3, "reps": 10, "estimated_duration": "5m"}],
            }

        def _per_request_db():
            s = SessionLocal()
            try:
                yield s
            finally:
                s.close()

        app.dependency_overrides[get_current_user] = lambda: user
        app.dependency_overrides[get_db] = _per_request_db

        # Single TestClient simulates two concurrent HTTP requests hitting one FastAPI server.
        with patch("app.routers.coach.generate_schedule_with_notes", side_effect=slow_mock_llm):
            with TestClient(app) as client:
                def _post() -> tuple[int, str]:
                    res = client.post(
                        "/coach/schedule/generate",
                        json={
                            "time_slot": "Evening",
                            "intensity_level": "Intermediate",
                            "equipment": False,
                        },
                    )
                    return res.status_code, res.text

                with ThreadPoolExecutor(max_workers=2) as pool:
                    f1 = pool.submit(_post)
                    f2 = pool.submit(_post)
                    r1 = f1.result()
                    r2 = f2.result()

        statuses = sorted([r1[0], r2[0]])
        print(f"  Concurrent responses: {[r1[0], r2[0]]}", flush=True)
        assert statuses == [201, 400], f"Expected [201, 400], got {r1} / {r2}"

        setup_db.expire_all()
        final_count = setup_db.execute(
            select(func.count(WorkoutSchedule.id)).where(WorkoutSchedule.user_id == test_uid)
        ).scalar_one()
        active_count = setup_db.execute(
            select(func.count(WorkoutSchedule.id)).where(
                WorkoutSchedule.user_id == test_uid,
                WorkoutSchedule.is_active.is_(True),
            )
        ).scalar_one()
        print(f"  Final DB rows for user={test_uid}: total={final_count}, active={active_count}", flush=True)
        assert final_count == 5, f"Race condition leaked extra row: {final_count}"
        assert active_count == 1, f"Expected exactly 1 active plan, got {active_count}"
        print("  RACE_CONDITION_PASS", flush=True)
    finally:
        app.dependency_overrides.clear()
        if test_uid is not None:
            setup_db.execute(delete(WorkoutSchedule).where(WorkoutSchedule.user_id == test_uid))
            setup_db.execute(delete(User).where(User.id == test_uid))
            setup_db.commit()
        setup_db.close()


def test_prompt_cacheability_tokens() -> None:
    """Verify Coach system prompt + tools exceeds Gemini's 1024-token cache minimum."""
    print("=== Test 2: Coach Prompt Token Count (>= 1024) ===", flush=True)
    client = llm_service._get_client()
    # Gemini Developer API count_tokens does not accept system_instruction/tools in CountTokensConfig,
    # so pass the system prompt text directly and check it comfortably exceeds the old prompt + cache floor.
    prompt_tok = client.models.count_tokens(
        model=llm_service.COACH_MODEL,
        contents=llm_service._CHAT_SYSTEM_INSTRUCTION,
    )
    tool_json = json.dumps(
        [d.model_dump(mode="json") for d in llm_service.COACH_TOOL_DECLARATIONS]
    )
    tools_tok = client.models.count_tokens(
        model=llm_service.COACH_MODEL,
        contents=tool_json,
    )
    combined = prompt_tok.total_tokens + tools_tok.total_tokens
    print(
        f"  system_prompt_tokens={prompt_tok.total_tokens} + tools_json_tokens={tools_tok.total_tokens} "
        f"(combined~={combined}, min required for Gemini cache=1024)",
        flush=True,
    )
    assert combined >= 1024, f"Expected >= 1024 combined tokens, got {combined}"
    print("  CACHEABLE_TOKEN_COUNT_PASS", flush=True)


def test_sse_streaming_endpoint() -> None:
    """Verify POST /coach/chat/stream emits SSE delta chunks token-by-token and persists turn."""
    print("=== Test 3: Live SSE Streaming Endpoint (1 API turn) ===", flush=True)
    conn = engine.connect()
    outer_tx = conn.begin()
    db = Session(bind=conn, join_transaction_mode="create_savepoint")
    try:
        user = db.execute(select(User).limit(1)).scalar_one_or_none()
        assert user is not None, "Need at least 1 user row in DB"
        app.dependency_overrides[get_current_user] = lambda: user
        app.dependency_overrides[get_db] = lambda: db

        t0 = time.perf_counter()
        ttft_ms = None
        deltas: list[str] = []
        done_reply = None

        with TestClient(app) as client:
            with client.stream(
                "POST",
                "/coach/chat/stream",
                json={"message": "Give me 2 short squat depth cues."},
            ) as resp:
                assert resp.status_code == 200, resp.text
                for raw_line in resp.iter_lines():
                    if not raw_line.startswith("data:"):
                        continue
                    ev = json.loads(raw_line[5:].strip())
                    if ev["type"] == "delta":
                        if ttft_ms is None:
                            ttft_ms = round((time.perf_counter() - t0) * 1000, 1)
                        deltas.append(ev["text"])
                    elif ev["type"] == "done":
                        done_reply = ev["reply"]

        total_ms = round((time.perf_counter() - t0) * 1000, 1)
        print(
            f"  Streamed chunks={len(deltas)} | TTFT={ttft_ms}ms | total={total_ms}ms | "
            f"reply_len={len(done_reply or '')}",
            flush=True,
        )
        assert len(deltas) >= 1 and done_reply, "Expected streamed deltas and done reply"
        print("  SSE_STREAMING_PASS", flush=True)
    finally:
        app.dependency_overrides.clear()
        db.close()
        outer_tx.rollback()
        conn.close()


if __name__ == "__main__":
    test_5_plan_race_condition()
    test_prompt_cacheability_tokens()
    test_sse_streaming_endpoint()
    print("ALL_RACE_AND_STREAM_CHECKS_PASSED")
