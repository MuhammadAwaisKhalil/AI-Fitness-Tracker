"""
AI Coach router — nutrition logging, workout schedule generation, and chat.

All endpoints are secured via OAuth2PasswordBearer (get_current_user).
LLM calls are delegated to `app.services.llm_service`.
"""

import asyncio
from datetime import date, datetime, timedelta, timezone
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, status
from google.genai import errors as genai_errors
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.auth_utils import get_current_user
from app.db.database import get_db
from app.db.models import (
    ChatMessage,
    NutritionLog,
    NutritionPlan,
    User,
    UserProfile,
    WorkoutLog,
    WorkoutSchedule,
)
from app.services.coach_tools import CoachToolExecutor
from app.services.llm_service import (
    LLM_DEADLINE_SECONDS,
    chat_with_coach,
    evaluate_nutrition,
    generate_nutrition_plan,
    generate_schedule,
)
from app.services.nutrition_service import calculate_nutrition_targets, plan_blocker
from app.utils.schemas import (
    ChatRequest,
    ChatResponse,
    NutritionLogRequest,
    NutritionLogResponse,
    NutritionPlanRequest,
    NutritionPlanResponse,
    ScheduleRequest,
    WorkoutLogRequest,
    WorkoutLogResponse,
    WorkoutScheduleResponse,
)

router = APIRouter()


def _too_slow(service: str) -> HTTPException:
    """504 for an AI call that hit LLM_DEADLINE_SECONDS. Routes save nothing in that case."""
    return HTTPException(
        status_code=status.HTTP_504_GATEWAY_TIMEOUT,
        detail=f"{service} took too long to respond. Nothing was saved, please try again.",
    )


def _build_profile_context(db: Session, user_id: int) -> dict[str, Any]:
    """Fetch UserProfile (Hot Context) and serialize it for the LLM service."""
    profile = db.execute(
        select(UserProfile).where(UserProfile.user_id == user_id)
    ).scalar_one_or_none()

    if profile is None:
        return {}

    return {
        "age": profile.age,
        "sex": profile.sex,
        "weight_kg": profile.weight_kg,
        "height_cm": profile.height_cm,
        "activity_level": profile.activity_level,
        "fitness_goal": profile.fitness_goal,
        "medical_conditions": profile.medical_conditions,
    }


@router.post(
    "/nutrition/log",
    response_model=NutritionLogResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Validate and log a food or drink item",
)
async def log_nutrition(
    body: NutritionLogRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> NutritionLog:
    """Validate a consumable item via the Nutrition Agent, then persist to NutritionLog."""
    try:
        validation = await asyncio.wait_for(
            evaluate_nutrition(
                item=body.item,
                quantity=body.quantity,
                unit=body.unit,
                item_type=body.item_type,
            ),
            timeout=LLM_DEADLINE_SECONDS,
        )
    except asyncio.TimeoutError as exc:
        raise _too_slow("The AI Nutrition service") from exc
    except genai_errors.APIError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"AI Nutrition service temporarily unavailable: {exc.message}",
        ) from exc

    if not validation.is_consumable:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=validation.rejection_reason or "Item is not consumable.",
        )

    entry = NutritionLog(
        user_id=current_user.id,
        item_name=validation.item_name,
        item_type=body.item_type,
        quantity=body.quantity,
        unit=validation.unit_used,
        calories=validation.calories,
    )
    db.add(entry)
    db.commit()
    db.refresh(entry)
    return entry


@router.post(
    "/workout/log",
    response_model=WorkoutLogResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Save a completed workout (e.g. a camera-tracked set from the app)",
)
def log_workout(
    body: WorkoutLogRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WorkoutLog:
    """Persist a finished workout so the AI Coach's history tools can see it."""
    entry = WorkoutLog(
        user_id=current_user.id,
        exercise_name=body.exercise_name,
        reps=body.reps,
        duration_minutes=body.duration_minutes,
        calories_burned=body.calories_burned,
    )
    db.add(entry)
    db.commit()
    db.refresh(entry)
    return entry


@router.get(
    "/workout/logs",
    response_model=list[WorkoutLogResponse],
    status_code=status.HTTP_200_OK,
    summary="List the user's saved workouts, newest first",
)
def list_workout_logs(
    days: int = Query(
        default=60, ge=1, le=365, description="How many days back to include."
    ),
    limit: int = Query(default=500, ge=1, le=2000),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[WorkoutLog]:
    """Read-only: sets saved by /workout/log, so the app can restore progress
    and history after a restart or on another phone."""
    since = datetime.now(timezone.utc) - timedelta(days=days)
    return list(
        db.execute(
            select(WorkoutLog)
            .where(
                WorkoutLog.user_id == current_user.id,
                WorkoutLog.logged_at >= since,
            )
            .order_by(WorkoutLog.logged_at.desc(), WorkoutLog.id.desc())
            .limit(limit)
        )
        .scalars()
        .all()
    )


@router.post(
    "/schedule/generate",
    response_model=WorkoutScheduleResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Generate and save a workout schedule",
)
async def create_workout_schedule(
    body: ScheduleRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WorkoutSchedule:
    """Fetch user's Hot Context profile, generate a workout plan via LLM, and save to DB."""
    profile_context = _build_profile_context(db, current_user.id)
    try:
        exercises = await asyncio.wait_for(
            generate_schedule(profile_context, body),
            timeout=LLM_DEADLINE_SECONDS,
        )
    except asyncio.TimeoutError as exc:
        raise _too_slow("The AI Schedule service") from exc
    except genai_errors.APIError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"AI Schedule service temporarily unavailable: {exc.message}",
        ) from exc
    target_date = body.scheduled_date or datetime.now(timezone.utc).date()

    schedule = WorkoutSchedule(
        user_id=current_user.id,
        scheduled_date=target_date,
        time_slot=body.time_slot,
        intensity_level=body.intensity_level,
        equipment_available=body.equipment,
        exercises=exercises,
        synced_to_calendar=False,
    )
    db.add(schedule)
    db.commit()
    db.refresh(schedule)

    # TODO: If auth_provider == 'google', trigger Google Calendar sync.
    if current_user.auth_provider == "google":
        pass

    return schedule


MAX_SCHEDULE_RANGE_DAYS = 366


@router.get(
    "/schedules",
    response_model=list[WorkoutScheduleResponse],
    status_code=status.HTTP_200_OK,
    summary="List the user's saved workout schedules",
)
def list_workout_schedules(
    start: date | None = Query(
        default=None, description="First date to include (defaults to 7 days ago, UTC)."
    ),
    end: date | None = Query(
        default=None, description="Last date to include (defaults to 14 days ahead, UTC)."
    ),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[WorkoutSchedule]:
    """Read-only: schedules saved by /schedule/generate, oldest date first.

    A date can hold several generated plans; they are ordered by id so the
    client can treat the last one for a date as the current plan.
    """
    today = datetime.now(timezone.utc).date()
    start = start or today - timedelta(days=7)
    end = end or today + timedelta(days=14)
    if end < start:
        raise HTTPException(
            status_code=422,
            detail="'end' must be on or after 'start'.",
        )
    if (end - start).days > MAX_SCHEDULE_RANGE_DAYS:
        raise HTTPException(
            status_code=422,
            detail=f"Date range is limited to {MAX_SCHEDULE_RANGE_DAYS} days.",
        )
    return list(
        db.execute(
            select(WorkoutSchedule)
            .where(
                WorkoutSchedule.user_id == current_user.id,
                WorkoutSchedule.scheduled_date >= start,
                WorkoutSchedule.scheduled_date <= end,
            )
            .order_by(WorkoutSchedule.scheduled_date, WorkoutSchedule.id)
        )
        .scalars()
        .all()
    )


_GOAL_LABELS = {
    "lose": "Lose weight",
    "maintain": "Maintain weight",
    "gain": "Gain weight",
}


@router.post(
    "/nutrition/plan",
    response_model=NutritionPlanResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Calculate daily calorie/macro targets and generate a meal plan",
)
async def create_nutrition_plan(
    body: NutritionPlanRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> NutritionPlan:
    """Compute nutrition targets from resolved profile inputs, suggest meals via LLM, and save."""
    profile = db.execute(
        select(UserProfile).where(UserProfile.user_id == current_user.id)
    ).scalar_one_or_none()

    age = body.age if body.age is not None else (profile.age if profile else None)
    sex = body.sex if body.sex is not None else (profile.sex if profile else None)
    weight_kg = (
        body.weight_kg
        if body.weight_kg is not None
        else (profile.weight_kg if profile else None)
    )
    height_cm = (
        body.height_cm
        if body.height_cm is not None
        else (profile.height_cm if profile else None)
    )
    activity_level = (
        body.activity_level
        if body.activity_level is not None
        else (profile.activity_level if profile else None)
    )

    missing = [
        name
        for name, val in (
            ("age", age),
            ("sex", sex),
            ("weight_kg", weight_kg),
            ("height_cm", height_cm),
            ("activity_level", activity_level),
        )
        if val is None
    ]
    if missing:
        raise HTTPException(
            status_code=422,
            detail=f"Missing required profile fields for nutrition plan: {', '.join(missing)}.",
        )

    medical_conditions = profile.medical_conditions if profile else None
    blocker_message = plan_blocker(medical_conditions, body.goal)
    if blocker_message:
        raise HTTPException(status_code=422, detail=blocker_message)

    try:
        targets = calculate_nutrition_targets(
            age=age,
            sex=sex,
            weight_kg=weight_kg,
            height_cm=height_cm,
            activity_level=activity_level,
            goal=body.goal,
        )
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    plan_profile_context = {
        "age": age,
        "sex": sex,
        "weight_kg": weight_kg,
        "height_cm": height_cm,
        "activity_level": activity_level,
        "fitness_goal": (
            profile.fitness_goal if profile and profile.fitness_goal else _GOAL_LABELS[body.goal]
        ),
        "medical_conditions": medical_conditions,
    }

    try:
        meals = await asyncio.wait_for(
            generate_nutrition_plan(
                plan_profile_context,
                targets.as_dict(),
                body.goal,
                body.diet_preference,
            ),
            timeout=LLM_DEADLINE_SECONDS,
        )
    except asyncio.TimeoutError as exc:
        raise _too_slow("The AI Nutrition Plan service") from exc
    except genai_errors.APIError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"AI Nutrition Plan service temporarily unavailable: {exc.message}",
        ) from exc

    if not meals:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="The AI Nutrition Plan service returned no meals. Please try again.",
        )

    if profile is None:
        profile = UserProfile(
            user_id=current_user.id,
            age=age,
            sex=sex,
            weight_kg=weight_kg,
            height_cm=height_cm,
            activity_level=activity_level,
            fitness_goal=_GOAL_LABELS[body.goal],
        )
        db.add(profile)
    else:
        profile.age = age
        profile.sex = sex
        profile.weight_kg = weight_kg
        profile.height_cm = height_cm
        profile.activity_level = activity_level

    plan = NutritionPlan(
        user_id=current_user.id,
        goal=body.goal,
        activity_level=activity_level,
        diet_preference=body.diet_preference,
        age=age,
        sex=sex,
        weight_kg=weight_kg,
        height_cm=height_cm,
        bmr=targets.bmr,
        tdee=targets.tdee,
        calorie_target=targets.calorie_target,
        protein_g=targets.protein_g,
        carbs_g=targets.carbs_g,
        fat_g=targets.fat_g,
        meals=meals,
    )
    db.add(plan)
    db.commit()
    db.refresh(plan)
    return plan


@router.get(
    "/nutrition/plan",
    response_model=NutritionPlanResponse,
    status_code=status.HTTP_200_OK,
    summary="Fetch the user's latest saved daily nutrition plan",
)
def get_latest_nutrition_plan(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> NutritionPlan:
    """Return the user's newest nutrition plan, or 404 if none has been created yet."""
    plan = db.execute(
        select(NutritionPlan)
        .where(NutritionPlan.user_id == current_user.id)
        .order_by(NutritionPlan.created_at.desc(), NutritionPlan.id.desc())
        .limit(1)
    ).scalar_one_or_none()

    if plan is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No nutrition plan found. Generate a plan first.",
        )
    return plan


@router.post(
    "/chat",
    response_model=ChatResponse,
    status_code=status.HTTP_200_OK,
    summary="Chat with the AI Fitness Coach",
)
async def coach_chat(
    body: ChatRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ChatResponse:
    """Fetch recent conversation history + Hot Context profile, call LLM, and persist turn."""
    profile_context = _build_profile_context(db, current_user.id)

    # Fetch the last 10 messages for this user, then order ascending by timestamp
    recent_rows = list(
        reversed(
            db.execute(
                select(ChatMessage)
                .where(ChatMessage.user_id == current_user.id)
                .order_by(ChatMessage.timestamp.desc(), ChatMessage.id.desc())
                .limit(10)
            )
            .scalars()
            .all()
        )
    )
    previous_messages = [
        {"role": row.role, "content": row.message_text} for row in recent_rows
    ]

    # Tools are bound to the JWT user here, so the model can only touch this user's data.
    # Their writes are flushed, not committed: they are saved by the commit below
    # together with the chat messages, or discarded if the LLM call fails.
    tools = CoachToolExecutor(db, current_user.id)
    try:
        reply = await asyncio.wait_for(
            chat_with_coach(
                profile_context,
                body.message,
                previous_messages,
                tools,
            ),
            timeout=LLM_DEADLINE_SECONDS,
        )
    except asyncio.TimeoutError as exc:
        db.rollback()
        raise _too_slow("The AI Coach") from exc
    except genai_errors.APIError as exc:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=f"AI Coach temporarily unavailable: {exc.message}",
        ) from exc

    db.add_all(
        [
            ChatMessage(
                user_id=current_user.id,
                role="user",
                message_text=body.message,
            ),
            ChatMessage(
                user_id=current_user.id,
                role="model",
                message_text=reply,
            ),
        ]
    )
    db.commit()

    return ChatResponse(reply=reply)
