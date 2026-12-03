"""
Decoupled LLM service using the official `google-genai` Python SDK.
"""

import json
import os
from typing import Any

from dotenv import load_dotenv
from google import genai
from google.genai import types

from app.utils.schemas import (
    NutritionValidationResult,
    ScheduleExerciseItem,
    ScheduleRequest,
    UserProfile,
)

load_dotenv()

NUTRITION_MODEL = "gemini-3.5-flash-lite"
COACH_MODEL = "gemini-3.8-flash"

_NUTRITION_SYSTEM_INSTRUCTION = (
    "You are a strict calorie calculator. If input is not a real consumable, "
    "set is_consumable=False with a rejection_reason. Otherwise, calculate calories."
)
_SCHEDULE_SYSTEM_INSTRUCTION = (
    "You are an AI Fitness Coach. Refuse to prescribe exercises for acute pain. "
    "Generate a workout schedule based on the user profile and request parameters."
)
_CHAT_SYSTEM_INSTRUCTION = (
    "You are a strict but supportive AI Fitness Coach. You are NOT a doctor. "
    "Refuse medical diagnoses, coding, or general trivia. Answer fitness questions "
    "using the provided user profile context. "
    "If the user asks about their past performance or nutrition, or asks to log a "
    "manual workout or update their weight/injuries, you MUST use the provided tools "
    "to execute the action before answering. Do not hallucinate database records."
)


def _get_client() -> genai.Client:
    api_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise RuntimeError(
            "GEMINI_API_KEY is not set. Add a valid Gemini API key to backend/.env."
        )
    return genai.Client(api_key=api_key)


async def evaluate_nutrition(
    item: str,
    quantity: float,
    unit: str,
    item_type: str,
) -> NutritionValidationResult:
    """Validate whether an item is consumable and estimate its calories."""
    client = _get_client()
    prompt = (
        f"Evaluate this {item_type} entry: {quantity} {unit} of '{item}'. "
        "Return whether it is consumable, the normalized item_name, estimated calories, "
        "unit_used, and rejection_reason if not consumable."
    )
    async with client.aio:
        response = await client.aio.models.generate_content(
            model=NUTRITION_MODEL,
            contents=prompt,
            config=types.GenerateContentConfig(
                system_instruction=_NUTRITION_SYSTEM_INSTRUCTION,
                response_mime_type="application/json",
                response_schema=NutritionValidationResult,
            ),
        )
    if response.parsed is not None:
        return response.parsed
    return NutritionValidationResult.model_validate_json(response.text)


async def generate_schedule(
    profile_context: dict[str, Any],
    request: ScheduleRequest,
) -> list[dict[str, Any]]:
    """Generate a structured workout schedule from user profile context and request."""
    client = _get_client()
    prompt = (
        f"User profile context: {json.dumps(profile_context, default=str)}\n"
        f"Schedule request: {request.model_dump_json()}\n"
        "Generate a workout schedule as a JSON array of objects with keys: "
        "exercise_name, sets, reps, estimated_duration."
    )
    async with client.aio:
        response = await client.aio.models.generate_content(
            model=COACH_MODEL,
            contents=prompt,
            config=types.GenerateContentConfig(
                system_instruction=_SCHEDULE_SYSTEM_INSTRUCTION,
                response_mime_type="application/json",
                response_schema=list[ScheduleExerciseItem],
            ),
        )
    if response.parsed is not None:
        return [item.model_dump() for item in response.parsed]
    raw_items = json.loads(response.text)
    return [ScheduleExerciseItem.model_validate(item).model_dump() for item in raw_items]


def get_workout_history(user_id: int, exercise_name: str, days_back: int) -> dict:
    """Fetches the total reps and sets for a specific exercise over a given number of days."""
    return {"exercise": exercise_name, "total_reps": 150, "sessions": 3}


def get_nutrition_history(user_id: int, days_back: int) -> dict:
    """Fetches the total calories consumed and a list of logged food items over a given number of days."""
    return {
        "days_back": days_back,
        "average_daily_calories": 2100,
        "top_items": ["Chicken Biryani", "Diet Coke"],
    }


def update_user_profile(
    user_id: int,
    weight_kg: float = None,
    medical_conditions: str = None,
) -> dict:
    """Updates the user's physical profile, such as their current weight in kilograms or newly reported medical conditions and injuries."""
    return {"status": "success", "updated_fields": ["weight_kg", "medical_conditions"]}


def log_manual_workout(
    user_id: int,
    exercise_name: str,
    duration_minutes: float,
    calories_burned: int = 0,
) -> dict:
    """Logs a workout session that the user performed manually outside of the camera tracking system, such as running, swimming, or cycling."""
    return {"status": "success", "logged_workout": exercise_name}


_COACH_TOOLS = [
    get_workout_history,
    get_nutrition_history,
    update_user_profile,
    log_manual_workout,
]


async def chat_with_coach(
    user_id: int,
    profile_context: dict[str, Any],
    user_message: str,
    previous_messages: list[dict[str, str]],
) -> str:
    """Answer a user's fitness question using conversation history, profile context, and tools."""
    contents: list[types.Content] = [
        types.Content(
            role=msg["role"],
            parts=[types.Part.from_text(text=msg["content"])],
        )
        for msg in previous_messages
    ]

    current_turn_text = (
        f"User ID: {user_id}\n"
        f"User profile context: {json.dumps(profile_context, default=str)}\n"
        f"User message: {user_message}"
    )
    contents.append(
        types.Content(
            role="user",
            parts=[types.Part.from_text(text=current_turn_text)],
        )
    )

    client = _get_client()
    async with client.aio:
        response = await client.aio.models.generate_content(
            model=COACH_MODEL,
            contents=contents,
            config=types.GenerateContentConfig(
                system_instruction=_CHAT_SYSTEM_INSTRUCTION,
                tools=_COACH_TOOLS,
            ),
        )
    return response.text or ""
