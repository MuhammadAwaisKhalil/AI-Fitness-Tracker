"""
Database-backed tools the AI Coach can call during a chat turn.

Two halves:
- COACH_TOOL_DECLARATIONS: the schemas Gemini sees. They deliberately have no
  user_id parameter, so the model can never choose whose data it reads or writes.
- CoachToolExecutor: runs tool calls for ONE authenticated user, bound by the
  router from the JWT. Writes are flushed but not committed; the router commits
  once the whole chat turn succeeds, so a failed turn leaves no half-saved data.

Bad arguments from the model never raise. They come back as {"error": ...} so the
model can correct itself or ask the user for the missing details.
"""

import logging
from collections import Counter
from datetime import date, datetime, timedelta, timezone
from typing import Any

from google.genai import types
from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.db.models import (
    NutritionLog,
    NutritionPlan,
    UserProfile,
    WorkoutLog,
    WorkoutSchedule,
)

logger = logging.getLogger(__name__)

MAX_DAYS_BACK = 365
MAX_DAYS_AHEAD = 60
MAX_LISTED_ROWS = 25  # keeps tool results small enough for the model's context
_CLEAR_WORDS = {"none", "no", "n/a", "na", "nothing", "clear"}


# ── Declarations (what the model sees) ───────────────────────────────────────
_S = types.Schema
_T = types.Type

COACH_TOOL_DECLARATIONS = [
    types.FunctionDeclaration(
        name="get_workout_history",
        description=(
            "Purpose: Fetch detailed WorkoutLog records from the database over the last N days.\n"
            "When to call: Call ONLY when the user asks about a specific exercise filter "
            "(e.g. 'squats'), a timeframe other than 7 days, calories burned, or individual "
            "logged session dates. DO NOT call if Hot DB context.last_7d_workouts already "
            "contains the summary total the user asked for.\n"
            "Args: days_back (integer 1-365, required), exercise_name (optional string filter).\n"
            "Response: {days_back, exercise_filter, session_count, total_reps, total_minutes, "
            "total_calories_burned, recent_sessions[], more_sessions_not_listed}."
        ),
        parameters=_S(
            type=_T.OBJECT,
            properties={
                "days_back": _S(
                    type=_T.INTEGER,
                    description=f"How many days to look back (1-{MAX_DAYS_BACK}).",
                ),
                "exercise_name": _S(
                    type=_T.STRING,
                    description="Optional exercise filter, e.g. 'squat'. Case-insensitive partial match.",
                ),
            },
            required=["days_back"],
        ),
    ),
    types.FunctionDeclaration(
        name="get_nutrition_history",
        description=(
            "Purpose: Fetch logged NutritionLog food and drink entries over the last N days.\n"
            "When to call: Call ONLY when the user asks what specific foods/drinks they ate, "
            "most frequent items, or nutrition totals across multiple days (days_back > 1). "
            "DO NOT call if the user only asks how many calories or entries they logged today "
            "and Hot DB context.today_nutrition already answers it.\n"
            "Args: days_back (integer 1-365, required).\n"
            "Response: {days_back, entry_count, days_with_entries, total_calories, "
            "average_calories_per_logged_day, most_frequent_items[], recent_entries[], "
            "more_entries_not_listed}."
        ),
        parameters=_S(
            type=_T.OBJECT,
            properties={
                "days_back": _S(
                    type=_T.INTEGER,
                    description=f"How many days to look back (1-{MAX_DAYS_BACK}).",
                ),
            },
            required=["days_back"],
        ),
    ),
    types.FunctionDeclaration(
        name="get_workout_schedule",
        description=(
            "Purpose: Fetch the user's active WorkoutSchedule plan, all saved plans (up to 5), "
            "and date-ranged schedules from the database.\n"
            "When to call: Call ONLY when the user asks about ALL of their saved plans, "
            "how many plans they have saved, or schedules on other dates. DO NOT call when the "
            "user only asks what their active workout plan, exercises, sets/reps, or coach_note "
            "are, if Hot DB context.active_plan is already present in the prompt.\n"
            "Args: days_back (integer 0-365, default 0), days_ahead (integer 0-60, default 7).\n"
            "Response: {today, from_date, to_date, total_saved_plans, active_plan, saved_plans[], "
            "scheduled_day_count, schedules[]}."
        ),
        parameters=_S(
            type=_T.OBJECT,
            properties={
                "days_back": _S(
                    type=_T.INTEGER,
                    description=f"Past days to include (0-{MAX_DAYS_BACK}). Default 0.",
                ),
                "days_ahead": _S(
                    type=_T.INTEGER,
                    description=f"Future days to include (0-{MAX_DAYS_AHEAD}). Default 7.",
                ),
            },
        ),
    ),
    types.FunctionDeclaration(
        name="update_user_profile",
        description=(
            "Purpose: Create or update the user's UserProfile row (weight, height, goal, medical_conditions).\n"
            "When to call: Call ONLY when the user explicitly requests saving or changing a "
            "profile field. Never call to read profile data (read User profile context in the "
            "prompt instead), and never call speculatively from casual conversation.\n"
            "Args: weight_kg (number 20-400), height_cm (number 50-260), fitness_goal (string), "
            "medical_conditions (string; 'none' clears).\n"
            "Response: {status: 'created'|'updated'|'not_saved', profile: {weight_kg, height_cm, "
            "fitness_goal, medical_conditions}} or {error}."
        ),
        parameters=_S(
            type=_T.OBJECT,
            properties={
                "weight_kg": _S(type=_T.NUMBER, description="Body weight in kilograms (20-400)."),
                "height_cm": _S(type=_T.NUMBER, description="Height in centimetres (50-260)."),
                "fitness_goal": _S(
                    type=_T.STRING,
                    description="Main goal, e.g. 'lose 5 kg' or 'build muscle'.",
                ),
                "medical_conditions": _S(
                    type=_T.STRING,
                    description=(
                        "Full, updated list of injuries or conditions. Replaces the stored "
                        "value, so include existing ones that still apply. Use 'none' to clear."
                    ),
                ),
            },
        ),
    ),
    types.FunctionDeclaration(
        name="log_manual_workout",
        description=(
            "Purpose: Insert a manual off-camera WorkoutLog row (running, swimming, cycling, gym).\n"
            "When to call: Call ONLY when the user explicitly asks to log a completed off-camera "
            "workout. Needs duration_minutes (>= 0.084 min / 5s), reps, or both.\n"
            "Args: exercise_name (string, required), duration_minutes (number 0.01-600), "
            "reps (integer 1-10000), calories_burned (integer 0-5000).\n"
            "Response: {status: 'logged', workout_id, exercise_name, duration_minutes, reps, calories_burned}."
        ),
        parameters=_S(
            type=_T.OBJECT,
            properties={
                "exercise_name": _S(type=_T.STRING, description="e.g. 'Running' or 'Push-Up'."),
                "duration_minutes": _S(type=_T.NUMBER, description="Duration in minutes (0.01-600; >= 0.084 if no reps)."),
                "reps": _S(type=_T.INTEGER, description="Total repetitions (1-10000)."),
                "calories_burned": _S(type=_T.INTEGER, description="Calories burned (0-5000)."),
            },
            required=["exercise_name"],
        ),
    ),
    types.FunctionDeclaration(
        name="get_nutrition_plan",
        description=(
            "Purpose: Fetch the user's saved daily NutritionPlan (BMR, TDEE, fixed calorie/macro "
            "targets, and full suggested meals list).\n"
            "When to call: Call ONLY when the user asks about their suggested meals, meal breakdown, "
            "BMR/TDEE, or full nutrition plan details. DO NOT call when they only ask for their "
            "calorie or macro targets if Hot DB context.nutrition_plan is already present.\n"
            "Args: none.\n"
            "Response: {has_plan, goal, activity_level, diet_preference, bmr, tdee, calorie_target, "
            "protein_g, carbs_g, fat_g, meals[], created_at}."
        ),
    ),
]


# ── Argument validation ──────────────────────────────────────────────────────
class ToolInputError(ValueError):
    """Invalid arguments from the model; reported back to it, never raised to the API."""


def _number(value: Any, name: str, low: float, high: float, *, integer: bool = False):
    if value is None:
        return None
    if isinstance(value, bool):
        raise ToolInputError(f"{name} must be a number.")
    try:
        num = float(value)
    except (TypeError, ValueError):
        raise ToolInputError(f"{name} must be a number.") from None
    if not low <= num <= high:  # also rejects NaN
        raise ToolInputError(f"{name} must be between {low:g} and {high:g}.")
    return int(round(num)) if integer else num


def _text(value: Any, name: str, max_len: int) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    if len(text) > max_len:
        raise ToolInputError(f"{name} must be at most {max_len} characters.")
    return text or None


def _escape_like(text: str) -> str:
    return text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def _since(days_back: Any) -> tuple[int, datetime]:
    days = _number(days_back, "days_back", 1, MAX_DAYS_BACK, integer=True)
    if days is None:
        raise ToolInputError("days_back is required.")
    return days, datetime.now(timezone.utc) - timedelta(days=days)


def _iso(value: datetime | None) -> str | None:
    return value.isoformat() if value is not None else None


def _profile_dict(profile: UserProfile) -> dict[str, Any]:
    return {
        "age": profile.age,
        "sex": profile.sex,
        "weight_kg": profile.weight_kg,
        "height_cm": profile.height_cm,
        "activity_level": profile.activity_level,
        "fitness_goal": profile.fitness_goal,
        "medical_conditions": profile.medical_conditions,
    }


# ── Executor (runs the calls for one user) ───────────────────────────────────
class CoachToolExecutor:
    """Runs coach tool calls against the database for a single, already-authenticated user."""

    def __init__(self, db: Session, user_id: int):
        self._db = db
        self._user_id = user_id
        self._handlers = {
            "get_workout_history": self.get_workout_history,
            "get_nutrition_history": self.get_nutrition_history,
            "get_workout_schedule": self.get_workout_schedule,
            "get_nutrition_plan": self.get_nutrition_plan,
            "update_user_profile": self.update_user_profile,
            "log_manual_workout": self.log_manual_workout,
        }
        # Workouts logged by an earlier model attempt in this same request. If the
        # primary model fails mid-turn and the fallback model asks to log the same
        # workout again, the earlier row is reused instead of inserting a duplicate.
        self._earlier_logs: list[tuple[tuple, dict]] = []
        self._current_logs: list[tuple[tuple, dict]] = []

    def begin_attempt(self) -> None:
        """Call before each model attempt (primary, then fallback)."""
        self._earlier_logs.extend(self._current_logs)
        self._current_logs = []

    def run(self, name: str, args: dict[str, Any] | None) -> dict[str, Any]:
        handler = self._handlers.get(name)
        if handler is None:
            return {"error": f"Unknown tool '{name}'."}
        try:
            return handler(**(args or {}))
        except ToolInputError as exc:
            return {"error": str(exc)}
        except TypeError as exc:  # unexpected or missing argument names
            logger.warning("Coach tool %s called with bad arguments %r: %s", name, args, exc)
            return {"error": f"Invalid arguments for {name}."}
        except SQLAlchemyError:
            logger.exception("Coach tool %s failed with a database error", name)
            return {"error": "Database error. The action was not completed."}

    # -- reads ---------------------------------------------------------------
    def get_workout_history(self, days_back: Any, exercise_name: Any = None) -> dict[str, Any]:
        """
        Purpose: Query logged WorkoutLog rows for the user over the last N days.
        Args:
            days_back: Integer days (1-365) to look back.
            exercise_name: Optional partial exercise filter (case-insensitive).
        Response:
            Dict with days_back, exercise_filter, session_count, total_reps,
            total_minutes, total_calories_burned, recent_sessions, more_sessions_not_listed.
        """
        days, since = _since(days_back)
        name_filter = _text(exercise_name, "exercise_name", 255)

        query = select(WorkoutLog).where(
            WorkoutLog.user_id == self._user_id,
            WorkoutLog.logged_at >= since,
        )
        if name_filter:
            query = query.where(
                WorkoutLog.exercise_name.ilike(f"%{_escape_like(name_filter)}%", escape="\\")
            )
        rows = self._db.execute(query.order_by(WorkoutLog.logged_at.desc())).scalars().all()

        return {
            "days_back": days,
            "exercise_filter": name_filter or "all",
            "session_count": len(rows),
            "total_reps": sum(r.reps or 0 for r in rows),
            "total_minutes": round(sum(r.duration_minutes or 0 for r in rows), 1),
            "total_calories_burned": sum(r.calories_burned or 0 for r in rows),
            "recent_sessions": [
                {
                    "exercise_name": r.exercise_name,
                    "reps": r.reps,
                    "duration_minutes": r.duration_minutes,
                    "calories_burned": r.calories_burned,
                    "logged_at": _iso(r.logged_at),
                }
                for r in rows[:MAX_LISTED_ROWS]
            ],
            "more_sessions_not_listed": max(0, len(rows) - MAX_LISTED_ROWS),
        }

    def get_nutrition_history(self, days_back: Any) -> dict[str, Any]:
        """
        Purpose: Query logged NutritionLog food/drink entries over the last N days.
        Args:
            days_back: Integer days (1-365) to look back.
        Response:
            Dict with days_back, entry_count, days_with_entries, total_calories,
            average_calories_per_logged_day, most_frequent_items, recent_entries,
            more_entries_not_listed.
        """
        days, since = _since(days_back)
        rows = self._db.execute(
            select(NutritionLog)
            .where(NutritionLog.user_id == self._user_id, NutritionLog.logged_at >= since)
            .order_by(NutritionLog.logged_at.desc())
        ).scalars().all()

        total = sum(r.calories for r in rows)
        logged_days = {r.logged_at.date() for r in rows if r.logged_at is not None}
        return {
            "days_back": days,
            "entry_count": len(rows),
            "days_with_entries": len(logged_days),
            "total_calories": total,
            "average_calories_per_logged_day": round(total / len(logged_days)) if logged_days else 0,
            "most_frequent_items": [
                {"item_name": item, "times_logged": count}
                for item, count in Counter(r.item_name for r in rows).most_common(5)
            ],
            "recent_entries": [
                {
                    "item_name": r.item_name,
                    "item_type": r.item_type,
                    "quantity": r.quantity,
                    "unit": r.unit,
                    "calories": r.calories,
                    "logged_at": _iso(r.logged_at),
                }
                for r in rows[:MAX_LISTED_ROWS]
            ],
            "more_entries_not_listed": max(0, len(rows) - MAX_LISTED_ROWS),
        }

    def get_workout_schedule(self, days_back: Any = 0, days_ahead: Any = 7) -> dict[str, Any]:
        """
        Purpose: Fetch active workout plan, all saved plans (up to 5), and date-ranged schedules.
        Args:
            days_back: Past days (0-365, default 0) for date-window schedules.
            days_ahead: Future days (0-60, default 7) for date-window schedules.
        Response:
            Dict with today, from_date, to_date, total_saved_plans, active_plan,
            saved_plans, scheduled_day_count, schedules.
        """
        back = _number(0 if days_back is None else days_back, "days_back", 0, MAX_DAYS_BACK, integer=True)
        ahead = _number(7 if days_ahead is None else days_ahead, "days_ahead", 0, MAX_DAYS_AHEAD, integer=True)
        today = datetime.now(timezone.utc).date()
        start, end = today - timedelta(days=back), today + timedelta(days=ahead)

        all_rows = self._db.execute(
            select(WorkoutSchedule)
            .where(WorkoutSchedule.user_id == self._user_id)
            .order_by(WorkoutSchedule.is_active.desc(), WorkoutSchedule.id.desc())
        ).scalars().all()

        def _serialize_plan(s: WorkoutSchedule) -> dict[str, Any]:
            return {
                "id": s.id,
                "is_active": bool(s.is_active),
                "plan_title": s.plan_title or f"{s.intensity_level} {s.time_slot} Plan",
                "coach_note": s.coach_note,
                "date": s.scheduled_date.isoformat(),
                "time_slot": s.time_slot,
                "intensity_level": s.intensity_level,
                "equipment_available": s.equipment_available,
                "exercises": s.exercises,
            }

        active_row = next((r for r in all_rows if r.is_active), all_rows[0] if all_rows else None)

        range_rows = [
            r for r in all_rows if start <= r.scheduled_date <= end
        ]
        latest: dict[date, WorkoutSchedule] = {}
        for row in sorted(range_rows, key=lambda r: (r.scheduled_date, r.id)):
            latest[row.scheduled_date] = row

        return {
            "today": today.isoformat(),
            "from_date": start.isoformat(),
            "to_date": end.isoformat(),
            "total_saved_plans": len(all_rows),
            "active_plan": _serialize_plan(active_row) if active_row is not None else None,
            "saved_plans": [_serialize_plan(r) for r in all_rows[:MAX_LISTED_ROWS]],
            "scheduled_day_count": len(latest),
            "schedules": [_serialize_plan(s) for _, s in sorted(latest.items())][:MAX_LISTED_ROWS],
        }

    def get_nutrition_plan(self) -> dict[str, Any]:
        """
        Purpose: Fetch the signed-in user's saved daily NutritionPlan (if any).
        Args:
            None.
        Response:
            Dict with has_plan, BMR/TDEE/calorie/macro targets, and suggested meals.
        """
        plan = (
            self._db.execute(
                select(NutritionPlan)
                .where(NutritionPlan.user_id == self._user_id)
                .order_by(NutritionPlan.created_at.desc(), NutritionPlan.id.desc())
                .limit(1)
            )
            .scalar_one_or_none()
        )
        if plan is None:
            return {
                "has_plan": False,
                "message": (
                    "No daily nutrition plan found. Tell the user they can generate "
                    "one in the app's Nutrition tab."
                ),
            }
        return {
            "has_plan": True,
            "id": plan.id,
            "goal": plan.goal,
            "activity_level": plan.activity_level,
            "diet_preference": plan.diet_preference,
            "bmr": plan.bmr,
            "tdee": plan.tdee,
            "calorie_target": plan.calorie_target,
            "protein_g": plan.protein_g,
            "carbs_g": plan.carbs_g,
            "fat_g": plan.fat_g,
            "meals": plan.meals,
            "created_at": plan.created_at.isoformat() if plan.created_at else None,
        }

    # -- writes --------------------------------------------------------------
    def update_user_profile(
        self,
        weight_kg: Any = None,
        height_cm: Any = None,
        fitness_goal: Any = None,
        medical_conditions: Any = None,
    ) -> dict[str, Any]:
        """
        Purpose: Create or update the signed-in user's UserProfile record.
        Args:
            weight_kg: Body weight in kg (20-400).
            height_cm: Height in cm (50-260).
            fitness_goal: Goal text (max 255 chars).
            medical_conditions: Updated injury/medical list ('none' clears).
        Response:
            Dict with status ('created' | 'updated' | 'not_saved') and profile fields.
        """
        weight = _number(weight_kg, "weight_kg", 20, 400)
        height = _number(height_cm, "height_cm", 50, 260)
        goal = _text(fitness_goal, "fitness_goal", 255)
        conditions = _text(medical_conditions, "medical_conditions", 2000)
        clear_conditions = conditions is not None and conditions.lower() in _CLEAR_WORDS
        if clear_conditions:
            conditions = None

        if weight is None and height is None and goal is None and conditions is None and not clear_conditions:
            raise ToolInputError("Provide at least one field to update.")

        profile = self._db.execute(
            select(UserProfile).where(UserProfile.user_id == self._user_id)
        ).scalar_one_or_none()

        if profile is None:
            missing = [
                field
                for field, value in (("weight_kg", weight), ("height_cm", height), ("fitness_goal", goal))
                if value is None
            ]
            if missing:
                return {
                    "status": "not_saved",
                    "error": (
                        "The user has no profile yet. Ask them for "
                        + ", ".join(missing)
                        + ", then call this tool again with all of the profile fields."
                    ),
                }
            profile = UserProfile(
                user_id=self._user_id,
                weight_kg=weight,
                height_cm=height,
                fitness_goal=goal,
                medical_conditions=conditions,
            )
            with self._db.begin_nested():
                self._db.add(profile)
            return {"status": "created", "profile": _profile_dict(profile)}

        with self._db.begin_nested():
            if weight is not None:
                profile.weight_kg = weight
            if height is not None:
                profile.height_cm = height
            if goal is not None:
                profile.fitness_goal = goal
            if conditions is not None or clear_conditions:
                profile.medical_conditions = conditions
        return {"status": "updated", "profile": _profile_dict(profile)}

    def log_manual_workout(
        self,
        exercise_name: Any,
        duration_minutes: Any = None,
        reps: Any = None,
        calories_burned: Any = None,
    ) -> dict[str, Any]:
        """
        Purpose: Persist an off-camera manual workout into WorkoutLog.
        Args:
            exercise_name: Exercise name (required).
            duration_minutes: Duration in minutes (0.01-600; >= 5s when reps omitted).
            reps: Rep count (1-10000).
            calories_burned: Estimated calories burned (0-5000).
        Response:
            Dict with status='logged', workout_id, exercise_name, duration_minutes, reps, calories_burned.
        """
        name = _text(exercise_name, "exercise_name", 255)
        if name is None:
            raise ToolInputError("exercise_name is required.")
        duration = _number(duration_minutes, "duration_minutes", 0.01, 600)
        rep_count = _number(reps, "reps", 1, 10000, integer=True)
        calories = _number(calories_burned, "calories_burned", 0, 5000, integer=True)
        if duration is None and rep_count is None:
            raise ToolInputError("Provide duration_minutes, reps, or both.")
        if rep_count is None and duration is not None and duration < (5.0 / 60.0) - 1e-4:
            raise ToolInputError("Timed workouts must be at least 5 seconds.")

        key = (name.lower(), duration, rep_count)
        for i, (earlier_key, earlier_result) in enumerate(self._earlier_logs):
            if earlier_key == key:
                del self._earlier_logs[i]
                self._current_logs.append((key, earlier_result))
                return earlier_result

        entry = WorkoutLog(
            user_id=self._user_id,
            exercise_name=name,
            reps=rep_count,
            duration_minutes=duration,
            calories_burned=calories,
        )
        with self._db.begin_nested():
            self._db.add(entry)
            self._db.flush()

        result = {
            "status": "logged",
            "workout_id": entry.id,
            "exercise_name": name,
            "duration_minutes": duration,
            "reps": rep_count,
            "calories_burned": calories,
        }
        self._current_logs.append((key, result))
        return result
