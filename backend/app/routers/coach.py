"""
AI Coach router — nutrition logging, workout schedule generation, and chat.

All endpoints are secured via OAuth2PasswordBearer (get_current_user).
LLM calls are delegated to `app.services.llm_service`.
"""

import asyncio
import json
from datetime import date, datetime, timedelta, timezone
from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query, status
from fastapi.responses import StreamingResponse
from google.genai import errors as genai_errors
from sqlalchemy import delete, func, select, update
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
    chat_with_coach_stream,
    evaluate_nutrition,
    generate_nutrition_plan,
    generate_schedule_with_notes,
)
from app.services.nutrition_service import calculate_nutrition_targets, plan_blocker
from app.utils.schemas import (
    ChatHistoryResponse,
    ChatMessageItem,
    ChatRequest,
    ChatResponse,
    DeleteChatHistoryResponse,
    DeleteNutritionLogResponse,
    DeleteNutritionPlanResponse,
    DeleteScheduleResponse,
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
MAX_SAVED_PLANS = 5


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


def _build_schedule_history_context(db: Session, user_id: int) -> dict[str, Any]:
    """Summarize recent 7-day workouts and current active plan for schedule generation."""
    since = datetime.now(timezone.utc) - timedelta(days=7)
    recent_logs = list(
        db.execute(
            select(WorkoutLog)
            .where(
                WorkoutLog.user_id == user_id,
                WorkoutLog.logged_at >= since,
            )
            .order_by(WorkoutLog.logged_at.desc())
            .limit(15)
        )
        .scalars()
        .all()
    )
    active = db.execute(
        select(WorkoutSchedule).where(
            WorkoutSchedule.user_id == user_id,
            WorkoutSchedule.is_active.is_(True),
        )
    ).scalar_one_or_none()
    return {
        "recent_7d_sessions": len(recent_logs),
        "recent_exercises": [
            {
                "exercise_name": r.exercise_name,
                "reps": r.reps,
                "duration_minutes": r.duration_minutes,
            }
            for r in recent_logs[:8]
        ],
        "current_active_plan": active.plan_title if active else None,
    }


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
    """Validate 5-plan limit before LLM inference, generate plan, and mark active."""
    saved_count = db.execute(
        select(func.count(WorkoutSchedule.id)).where(
            WorkoutSchedule.user_id == current_user.id
        )
    ).scalar_one()
    if saved_count >= MAX_SAVED_PLANS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                f"You have reached the maximum of {MAX_SAVED_PLANS} saved workout plans. "
                "Please delete one of your previous plans before generating a new one."
            ),
        )

    profile_context = _build_profile_context(db, current_user.id)
    history_context = _build_schedule_history_context(db, current_user.id)
    try:
        generated = await asyncio.wait_for(
            generate_schedule_with_notes(profile_context, body, history_context),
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

    # Lock the user's parent row so concurrent/retried requests serialize cleanly
    # and can never insert a 6th plan past the 5-plan limit.
    db.execute(
        select(User.id).where(User.id == current_user.id).with_for_update()
    ).scalar_one()

    current_count = db.execute(
        select(func.count(WorkoutSchedule.id)).where(
            WorkoutSchedule.user_id == current_user.id
        )
    ).scalar_one()
    if current_count >= MAX_SAVED_PLANS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                f"You have reached the maximum of {MAX_SAVED_PLANS} saved workout plans. "
                "Please delete one of your previous plans before generating a new one."
            ),
        )

    # Enforce at most one active plan per user before inserting the new active plan.
    db.execute(
        update(WorkoutSchedule)
        .where(
            WorkoutSchedule.user_id == current_user.id,
            WorkoutSchedule.is_active.is_(True),
        )
        .values(is_active=False)
    )
    db.flush()

    schedule = WorkoutSchedule(
        user_id=current_user.id,
        scheduled_date=target_date,
        time_slot=body.time_slot,
        intensity_level=body.intensity_level,
        equipment_available=body.equipment,
        exercises=generated["exercises"],
        synced_to_calendar=False,
        is_active=True,
        plan_title=generated.get("plan_title"),
        coach_note=generated.get("coach_note"),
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
    all_plans: bool = Query(
        default=False,
        description="If true, return all saved plans for the user ordered active/newest first.",
    ),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[WorkoutSchedule]:
    """List saved schedules either across all plans or within a date window."""
    if all_plans:
        return list(
            db.execute(
                select(WorkoutSchedule)
                .where(WorkoutSchedule.user_id == current_user.id)
                .order_by(WorkoutSchedule.is_active.desc(), WorkoutSchedule.id.desc())
            )
            .scalars()
            .all()
        )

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


@router.patch(
    "/schedules/{schedule_id}/activate",
    response_model=WorkoutScheduleResponse,
    status_code=status.HTTP_200_OK,
    summary="Select one saved workout plan as the user's active plan",
)
def activate_workout_schedule(
    schedule_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WorkoutSchedule:
    """Mark one saved plan as active and deactivate all others for the user."""
    target = db.execute(
        select(WorkoutSchedule).where(
            WorkoutSchedule.id == schedule_id,
            WorkoutSchedule.user_id == current_user.id,
        )
    ).scalar_one_or_none()
    if target is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Workout plan not found.",
        )

    db.execute(
        update(WorkoutSchedule)
        .where(
            WorkoutSchedule.user_id == current_user.id,
            WorkoutSchedule.id != schedule_id,
            WorkoutSchedule.is_active.is_(True),
        )
        .values(is_active=False)
    )
    db.flush()
    target.is_active = True
    db.commit()
    db.refresh(target)
    return target


@router.delete(
    "/schedules/{schedule_id}",
    response_model=DeleteScheduleResponse,
    status_code=status.HTTP_200_OK,
    summary="Delete a saved workout plan",
)
def delete_workout_schedule(
    schedule_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DeleteScheduleResponse:
    """Delete an owned workout plan and promote the latest remaining one if needed."""
    target = db.execute(
        select(WorkoutSchedule).where(
            WorkoutSchedule.id == schedule_id,
            WorkoutSchedule.user_id == current_user.id,
        )
    ).scalar_one_or_none()
    if target is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Workout plan not found.",
        )

    was_active = target.is_active
    db.delete(target)
    db.flush()

    new_active_id: int | None = None
    if was_active:
        next_plan = db.execute(
            select(WorkoutSchedule)
            .where(WorkoutSchedule.user_id == current_user.id)
            .order_by(WorkoutSchedule.id.desc())
            .limit(1)
        ).scalar_one_or_none()
        if next_plan is not None:
            next_plan.is_active = True
            new_active_id = next_plan.id
    else:
        existing_active = db.execute(
            select(WorkoutSchedule.id).where(
                WorkoutSchedule.user_id == current_user.id,
                WorkoutSchedule.is_active.is_(True),
            )
        ).scalar_one_or_none()
        new_active_id = existing_active

    db.commit()
    return DeleteScheduleResponse(deleted_id=schedule_id, new_active_id=new_active_id)


_GOAL_LABELS = {
    "lose": "Lose weight",
    "maintain": "Maintain weight",
    "gain": "Gain weight",
}


@router.get(
    "/nutrition/logs",
    response_model=list[NutritionLogResponse],
    status_code=status.HTTP_200_OK,
    summary="Fetch logged food and drink entries for a day (default: today UTC)",
)
def list_nutrition_logs(
    log_date: date | None = Query(default=None, alias="date"),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[NutritionLog]:
    """Return persisted NutritionLog entries for the given date, newest first."""
    target = log_date or datetime.now(timezone.utc).date()
    start_dt = datetime(target.year, target.month, target.day, tzinfo=timezone.utc)
    end_dt = start_dt + timedelta(days=1)
    return list(
        db.execute(
            select(NutritionLog)
            .where(
                NutritionLog.user_id == current_user.id,
                NutritionLog.logged_at >= start_dt,
                NutritionLog.logged_at < end_dt,
            )
            .order_by(NutritionLog.logged_at.desc(), NutritionLog.id.desc())
        )
        .scalars()
        .all()
    )


@router.delete(
    "/nutrition/logs/{log_id}",
    response_model=DeleteNutritionLogResponse,
    status_code=status.HTTP_200_OK,
    summary="Delete a logged food or drink entry",
)
def delete_nutrition_log(
    log_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DeleteNutritionLogResponse:
    """Remove an owned NutritionLog entry."""
    entry = db.execute(
        select(NutritionLog).where(
            NutritionLog.id == log_id,
            NutritionLog.user_id == current_user.id,
        )
    ).scalar_one_or_none()
    if entry is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Nutrition log entry not found.",
        )
    db.delete(entry)
    db.commit()
    return DeleteNutritionLogResponse(deleted_id=log_id)


def _resolve_target_schedule(
    db: Session,
    user_id: int,
    requested_schedule_id: int | None,
) -> WorkoutSchedule | None:
    if requested_schedule_id is not None:
        sched = db.execute(
            select(WorkoutSchedule).where(
                WorkoutSchedule.id == requested_schedule_id,
                WorkoutSchedule.user_id == user_id,
            )
        ).scalar_one_or_none()
        if sched is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Workout plan not found.",
            )
        return sched
    return db.execute(
        select(WorkoutSchedule).where(
            WorkoutSchedule.user_id == user_id,
            WorkoutSchedule.is_active.is_(True),
        )
    ).scalar_one_or_none()


def _serialize_nutrition_plan(
    plan: NutritionPlan,
    schedule: WorkoutSchedule | None,
) -> NutritionPlanResponse:
    title = (
        (schedule.plan_title or f"{schedule.intensity_level} {schedule.time_slot} Plan")
        if schedule is not None
        else None
    )
    return NutritionPlanResponse(
        id=plan.id,
        user_id=plan.user_id,
        workout_schedule_id=plan.workout_schedule_id,
        workout_plan_title=title,
        goal=plan.goal,
        activity_level=plan.activity_level,
        diet_preference=plan.diet_preference,
        age=plan.age,
        sex=plan.sex,
        weight_kg=plan.weight_kg,
        height_cm=plan.height_cm,
        bmr=plan.bmr,
        tdee=plan.tdee,
        calorie_target=plan.calorie_target,
        protein_g=plan.protein_g,
        carbs_g=plan.carbs_g,
        fat_g=plan.fat_g,
        meals=plan.meals,
        created_at=plan.created_at,
    )


@router.post(
    "/nutrition/plan",
    response_model=NutritionPlanResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Calculate daily calorie/macro targets and generate a meal plan paired with the active workout plan",
)
async def create_nutrition_plan(
    body: NutritionPlanRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> NutritionPlanResponse:
    """Create 1 tailored NutritionPlan per WorkoutSchedule (up to 5 workout-linked plans, or 1 standalone)."""
    target_schedule = _resolve_target_schedule(
        db, current_user.id, body.workout_schedule_id
    )
    target_schedule_id = target_schedule.id if target_schedule is not None else None

    if target_schedule_id is not None:
        existing_filter = NutritionPlan.workout_schedule_id == target_schedule_id
        cap_msg = (
            "A nutrition plan already exists for this active workout plan. "
            "Delete or replace it before generating a new one."
        )
    else:
        existing_filter = NutritionPlan.workout_schedule_id.is_(None)
        cap_msg = (
            "You already have a standalone nutrition plan. "
            "Delete it or select a workout plan first."
        )

    existing_count = db.execute(
        select(func.count(NutritionPlan.id)).where(
            NutritionPlan.user_id == current_user.id,
            existing_filter,
        )
    ).scalar_one()
    if existing_count >= 1:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=cap_msg,
        )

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
    active_workout_ctx = (
        {
            "title": target_schedule.plan_title
            or f"{target_schedule.intensity_level} {target_schedule.time_slot} Plan",
            "time_slot": target_schedule.time_slot,
            "intensity_level": target_schedule.intensity_level,
            "equipment_available": target_schedule.equipment_available,
            "exercises": target_schedule.exercises,
        }
        if target_schedule is not None
        else None
    )

    try:
        meals = await asyncio.wait_for(
            generate_nutrition_plan(
                plan_profile_context,
                targets.as_dict(),
                body.goal,
                body.diet_preference,
                active_workout_plan=active_workout_ctx,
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

    # Serialize concurrent creations per user so at most 1 nutrition plan exists per workout plan.
    db.execute(
        select(User.id).where(User.id == current_user.id).with_for_update()
    ).scalar_one()
    current_count = db.execute(
        select(func.count(NutritionPlan.id)).where(
            NutritionPlan.user_id == current_user.id,
            existing_filter,
        )
    ).scalar_one()
    if current_count >= 1:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=cap_msg,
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
        workout_schedule_id=target_schedule_id,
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
    return _serialize_nutrition_plan(plan, target_schedule)


@router.get(
    "/nutrition/plan",
    response_model=NutritionPlanResponse,
    status_code=status.HTTP_200_OK,
    summary="Fetch the nutrition plan linked to the active (or specified) workout plan",
)
def get_latest_nutrition_plan(
    workout_schedule_id: int | None = Query(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> NutritionPlanResponse:
    """Return the nutrition plan paired with the active (or requested) workout plan."""
    target_schedule = _resolve_target_schedule(
        db, current_user.id, workout_schedule_id
    )
    if target_schedule is not None:
        plan = db.execute(
            select(NutritionPlan).where(
                NutritionPlan.user_id == current_user.id,
                NutritionPlan.workout_schedule_id == target_schedule.id,
            )
        ).scalar_one_or_none()
    else:
        plan = db.execute(
            select(NutritionPlan)
            .where(
                NutritionPlan.user_id == current_user.id,
                NutritionPlan.workout_schedule_id.is_(None),
            )
            .order_by(NutritionPlan.created_at.desc(), NutritionPlan.id.desc())
            .limit(1)
        ).scalar_one_or_none()

    if plan is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No nutrition plan found for this workout plan.",
        )
    return _serialize_nutrition_plan(plan, target_schedule)


@router.delete(
    "/nutrition/plan",
    response_model=DeleteNutritionPlanResponse,
    status_code=status.HTTP_200_OK,
    summary="Delete the nutrition plan linked to the active (or specified) workout plan",
)
def delete_nutrition_plan(
    workout_schedule_id: int | None = Query(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DeleteNutritionPlanResponse:
    """Delete the nutrition plan linked to the active (or specified) workout plan."""
    target_schedule = _resolve_target_schedule(
        db, current_user.id, workout_schedule_id
    )
    if target_schedule is not None:
        plan = db.execute(
            select(NutritionPlan).where(
                NutritionPlan.user_id == current_user.id,
                NutritionPlan.workout_schedule_id == target_schedule.id,
            )
        ).scalar_one_or_none()
    else:
        plan = db.execute(
            select(NutritionPlan)
            .where(
                NutritionPlan.user_id == current_user.id,
                NutritionPlan.workout_schedule_id.is_(None),
            )
            .order_by(NutritionPlan.created_at.desc(), NutritionPlan.id.desc())
            .limit(1)
        ).scalar_one_or_none()
    if plan is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No nutrition plan found to delete.",
        )
    deleted_id = plan.id
    db.delete(plan)
    db.commit()
    return DeleteNutritionPlanResponse(deleted_id=deleted_id)


@router.get(
    "/nutrition/plans",
    response_model=list[NutritionPlanResponse],
    status_code=status.HTTP_200_OK,
    summary="List all saved nutrition plans (up to 5 workout-linked + 1 standalone)",
)
def list_nutrition_plans(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> list[NutritionPlanResponse]:
    """List every saved nutrition plan with its paired workout plan title."""
    plans = list(
        db.execute(
            select(NutritionPlan)
            .where(NutritionPlan.user_id == current_user.id)
            .order_by(NutritionPlan.created_at.desc(), NutritionPlan.id.desc())
        )
        .scalars()
        .all()
    )
    sched_ids = [p.workout_schedule_id for p in plans if p.workout_schedule_id is not None]
    sched_map: dict[int, WorkoutSchedule] = {}
    if sched_ids:
        rows = db.execute(
            select(WorkoutSchedule).where(WorkoutSchedule.id.in_(sched_ids))
        ).scalars().all()
        sched_map = {s.id: s for s in rows}
    return [
        _serialize_nutrition_plan(p, sched_map.get(p.workout_schedule_id))
        for p in plans
    ]


@router.get(
    "/chat/history",
    response_model=ChatHistoryResponse,
    status_code=status.HTTP_200_OK,
    summary="Fetch the most recent persisted AI Coach chat messages (max 5)",
)
def get_chat_history(
    limit: int = Query(default=5, ge=1, le=5),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ChatHistoryResponse:
    """Return the last `limit` (capped at 5) chat messages ordered oldest-first."""
    rows = list(
        reversed(
            db.execute(
                select(ChatMessage)
                .where(ChatMessage.user_id == current_user.id)
                .order_by(ChatMessage.timestamp.desc(), ChatMessage.id.desc())
                .limit(limit)
            )
            .scalars()
            .all()
        )
    )
    return ChatHistoryResponse(
        messages=[ChatMessageItem.model_validate(r) for r in rows]
    )


@router.delete(
    "/chat/history",
    response_model=DeleteChatHistoryResponse,
    status_code=status.HTTP_200_OK,
    summary="Clear the user's persisted AI Coach chat history and conversation context",
)
def clear_chat_history(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DeleteChatHistoryResponse:
    """Delete all ChatMessage rows for the signed-in user."""
    result = db.execute(
        delete(ChatMessage).where(ChatMessage.user_id == current_user.id)
    )
    db.commit()
    return DeleteChatHistoryResponse(deleted_count=result.rowcount or 0)


def _build_chat_hot_context(db: Session, user_id: int) -> dict[str, Any]:
    """Fetch compact hot DB summary (active plan + nutrition plan + 7d activity) to skip extra tool hops."""
    since_7d = datetime.now(timezone.utc) - timedelta(days=7)
    today_start = datetime.now(timezone.utc).replace(
        hour=0, minute=0, second=0, microsecond=0
    )

    active = db.execute(
        select(WorkoutSchedule).where(
            WorkoutSchedule.user_id == user_id,
            WorkoutSchedule.is_active.is_(True),
        )
    ).scalar_one_or_none()

    if active is not None:
        nutrition_plan = db.execute(
            select(NutritionPlan).where(
                NutritionPlan.user_id == user_id,
                NutritionPlan.workout_schedule_id == active.id,
            )
        ).scalar_one_or_none()
    else:
        nutrition_plan = db.execute(
            select(NutritionPlan)
            .where(NutritionPlan.user_id == user_id)
            .order_by(NutritionPlan.created_at.desc(), NutritionPlan.id.desc())
            .limit(1)
        ).scalar_one_or_none()

    w_rows = list(
        db.execute(
            select(WorkoutLog).where(
                WorkoutLog.user_id == user_id,
                WorkoutLog.logged_at >= since_7d,
            )
        )
        .scalars()
        .all()
    )
    n_rows = list(
        db.execute(
            select(NutritionLog).where(
                NutritionLog.user_id == user_id,
                NutritionLog.logged_at >= today_start,
            )
        )
        .scalars()
        .all()
    )

    return {
        "active_plan": {
            "title": active.plan_title or f"{active.intensity_level} {active.time_slot} Plan",
            "time_slot": active.time_slot,
            "intensity_level": active.intensity_level,
            "coach_note": active.coach_note,
            "exercises": [
                {
                    "exercise_name": e.get("exercise_name"),
                    "sets": e.get("sets"),
                    "reps": e.get("reps"),
                    "estimated_duration": e.get("estimated_duration"),
                }
                for e in (active.exercises or [])
                if isinstance(e, dict)
            ],
        }
        if active is not None
        else None,
        "last_7d_workouts": {
            "sessions": len(w_rows),
            "total_reps": sum(r.reps or 0 for r in w_rows),
            "total_minutes": round(sum(r.duration_minutes or 0 for r in w_rows), 1),
            "total_calories_burned": sum(r.calories_burned or 0 for r in w_rows),
        },
        "today_nutrition": {
            "entries": len(n_rows),
            "total_calories": sum(r.calories for r in n_rows),
        },
        "nutrition_plan": {
            "goal": nutrition_plan.goal,
            "calorie_target": nutrition_plan.calorie_target,
            "protein_g": nutrition_plan.protein_g,
            "carbs_g": nutrition_plan.carbs_g,
            "fat_g": nutrition_plan.fat_g,
        }
        if nutrition_plan is not None
        else None,
    }


def _load_recent_chat_history(db: Session, user_id: int) -> list[dict[str, str]]:
    recent_rows = list(
        reversed(
            db.execute(
                select(ChatMessage)
                .where(ChatMessage.user_id == user_id)
                .order_by(ChatMessage.timestamp.desc(), ChatMessage.id.desc())
                .limit(10)
            )
            .scalars()
            .all()
        )
    )
    return [{"role": row.role, "content": row.message_text} for row in recent_rows]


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
    hot_context = _build_chat_hot_context(db, current_user.id)
    previous_messages = _load_recent_chat_history(db, current_user.id)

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
                hot_context_summary=hot_context,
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


@router.post(
    "/chat/stream",
    status_code=status.HTTP_200_OK,
    summary="Stream AI Fitness Coach response token-by-token (SSE)",
)
async def coach_chat_stream(
    body: ChatRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> StreamingResponse:
    """Stream AI Coach tokens over Server-Sent Events and commit DB turn upon completion."""
    profile_context = _build_profile_context(db, current_user.id)
    hot_context = _build_chat_hot_context(db, current_user.id)
    previous_messages = _load_recent_chat_history(db, current_user.id)
    tools = CoachToolExecutor(db, current_user.id)

    async def event_stream():
        full_reply = ""
        try:
            async with asyncio.timeout(LLM_DEADLINE_SECONDS):
                async for event in chat_with_coach_stream(
                    profile_context,
                    body.message,
                    previous_messages,
                    tools,
                    hot_context_summary=hot_context,
                ):
                    if event["type"] == "done":
                        full_reply = event.get("reply", "")
                    yield f"data: {json.dumps(event)}\n\n"

            if full_reply.strip():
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
                            message_text=full_reply,
                        ),
                    ]
                )
                db.commit()
            else:
                db.rollback()
        except asyncio.TimeoutError:
            db.rollback()
            yield f"data: {json.dumps({'type': 'error', 'detail': 'The AI Coach took too long to respond. Please try again.'})}\n\n"
        except genai_errors.APIError as exc:
            db.rollback()
            yield f"data: {json.dumps({'type': 'error', 'detail': f'AI Coach temporarily unavailable: {exc.message}'})}\n\n"
        except Exception as exc:
            db.rollback()
            yield f"data: {json.dumps({'type': 'error', 'detail': f'AI Coach stream error: {exc}'})}\n\n"
        except BaseException:
            db.rollback()
            raise

    return StreamingResponse(
        event_stream(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "X-Accel-Buffering": "no",
        },
    )
