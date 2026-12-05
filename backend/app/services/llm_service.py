"""
Decoupled LLM service using the official `google-genai` Python SDK.

Includes:
- Global prompt cache initialization (`coach_cache`) for `gemini-3.8-flash`
- Primary chat call using `cached_content` when available
- Automatic fallback to `gemini-3.5-flash-lite` with raw system instructions & tools
- A manual tool-calling loop: when the model asks for a tool, the call is run
  against the database (see `coach_tools.py`) and the result is sent back to the
  model until it answers in text. This works with the prompt cache, where the
  SDK's automatic function calling cannot.
"""

import json
import logging
import os
from typing import Any

from dotenv import load_dotenv
from google import genai
from google.genai import types

from app.services.coach_tools import COACH_TOOL_DECLARATIONS, CoachToolExecutor
from app.utils.schemas import (
    NutritionValidationResult,
    ScheduleExerciseItem,
    ScheduleRequest,
    UserProfile,
)

load_dotenv()

logger = logging.getLogger(__name__)

NUTRITION_MODEL = "gemini-3.5-flash-lite"
COACH_MODEL = "gemini-3.8-flash"
FALLBACK_CHAT_MODEL = "gemini-3.5-flash-lite"
COACH_CACHE_TTL = "8500s"
MAX_TOOL_ROUNDS = 5  # model -> tools -> model round trips allowed per chat turn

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
    "to execute the action before answering. Do not hallucinate database records. "
    "Tools always act on the signed-in user. If a tool returns an error, explain it "
    "or ask the user for the missing details instead of claiming the action succeeded."
)


def _get_client() -> genai.Client:
    api_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise RuntimeError(
            "GEMINI_API_KEY is not set. Add a valid Gemini API key to backend/.env."
        )
    return genai.Client(api_key=api_key)


_COACH_TOOL = types.Tool(function_declarations=COACH_TOOL_DECLARATIONS)

# Used by the fallback model, and by the primary model when there is no cache.
_UNCACHED_CHAT_CONFIG = types.GenerateContentConfig(
    system_instruction=_CHAT_SYSTEM_INSTRUCTION,
    tools=[_COACH_TOOL],
)


# ── Global Cache Initialization ───────────────────────────────────────────────
coach_cache: types.CachedContent | None = None
try:
    _cache_client = _get_client()
    coach_cache = _cache_client.caches.create(
        model=COACH_MODEL,
        config=types.CreateCachedContentConfig(
            system_instruction=_CHAT_SYSTEM_INSTRUCTION,
            tools=[_COACH_TOOL],
            ttl=COACH_CACHE_TTL,
        ),
    )
    logger.info("Initialized Gemini coach prompt cache: %s", coach_cache.name)
except Exception as exc:
    logger.error("Failed to initialize Gemini coach prompt cache: %s", exc)
    coach_cache = None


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


async def _generate_with_tools(
    client: genai.Client,
    model: str,
    contents: list[types.Content],
    config: types.GenerateContentConfig,
    tools: CoachToolExecutor,
) -> str:
    """Call the model, run any tools it asks for, and send the results back until it replies in text."""
    tools.begin_attempt()
    contents = list(contents)  # don't leak this attempt's tool turns into a fallback attempt

    for _ in range(MAX_TOOL_ROUNDS):
        response = await client.aio.models.generate_content(
            model=model,
            contents=contents,
            config=config,
        )
        function_calls = response.function_calls
        if not function_calls:
            return response.text or ""

        # Send the model's turn back unchanged: it carries the thought signatures
        # Gemini 3 models require alongside their function calls.
        contents.append(response.candidates[0].content)
        contents.append(
            types.Content(
                role="user",
                parts=[
                    types.Part.from_function_response(
                        id=call.id,
                        name=call.name,
                        response=tools.run(call.name, call.args),
                    )
                    for call in function_calls
                ],
            )
        )

    logger.warning("Model %s exceeded %d tool rounds; giving up on this turn.", model, MAX_TOOL_ROUNDS)
    return "Sorry, I couldn't finish that request. Could you try asking in a simpler way?"


async def chat_with_coach(
    profile_context: dict[str, Any],
    user_message: str,
    previous_messages: list[dict[str, str]],
    tools: CoachToolExecutor,
) -> str:
    """Answer a user's fitness question using cached primary model with fallback.

    `tools` is already bound to the signed-in user, so the model never sees or
    chooses a user ID.
    """
    contents: list[types.Content] = [
        types.Content(
            role=msg["role"],
            parts=[types.Part.from_text(text=msg["content"])],
        )
        for msg in previous_messages
    ]

    current_turn_text = (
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
        try:
            primary_config = (
                types.GenerateContentConfig(cached_content=coach_cache.name)
                if coach_cache is not None
                else _UNCACHED_CHAT_CONFIG
            )
            return await _generate_with_tools(
                client, COACH_MODEL, contents, primary_config, tools
            )
        except Exception as exc:
            logger.warning(
                "Primary chat model (%s) failed (%s). Falling back to %s.",
                COACH_MODEL,
                exc,
                FALLBACK_CHAT_MODEL,
            )
            return await _generate_with_tools(
                client, FALLBACK_CHAT_MODEL, contents, _UNCACHED_CHAT_CONFIG, tools
            )
