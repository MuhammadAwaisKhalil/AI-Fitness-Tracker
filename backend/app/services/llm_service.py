"""
Decoupled LLM service using the official `google-genai` Python SDK.

Includes:
- A prompt cache for `gemini-3.8-flash`, created at startup and replaced shortly
  before it expires, so the primary model keeps using it while the server runs
- Primary chat call using `cached_content` when available
- Automatic fallback to `gemini-3.5-flash-lite` with raw system instructions & tools
- A manual tool-calling loop: when the model asks for a tool, the call is run
  against the database (see `coach_tools.py`) and the result is sent back to the
  model until it answers in text. This works with the prompt cache, where the
  SDK's automatic function calling cannot.
"""

import asyncio
import json
import logging
import os
import time
from typing import Any

from dotenv import load_dotenv
from google import genai
from google.genai import errors as genai_errors
from google.genai import types

from app.services.coach_tools import COACH_TOOL_DECLARATIONS, CoachToolExecutor
from app.utils.schemas import (
    NutritionMealItem,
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
COACH_CACHE_TTL_SECONDS = 8500
COACH_CACHE_REFRESH_MARGIN_SECONDS = 300  # replace the cache 5 min before it expires
COACH_CACHE_RETRY_SECONDS = 600  # after a failed create, wait 10 min before retrying
MAX_TOOL_ROUNDS = 5  # model -> tools -> model round trips allowed per chat turn

# Total time the routes give an AI call before answering 504 and saving nothing.
# Must stay below the app's AI timeout (_aiTimeout = 60 s in api_service.dart) so
# the app always receives the server's real answer instead of timing out first.
LLM_DEADLINE_SECONDS = 45

# Inside that deadline, the primary chat model gets this long (all tool rounds
# included). If it is still working, the chat switches to the fallback model,
# which then has the rest of the deadline (about 25 s). Without this, a slow but
# not failing primary used the whole deadline and the fallback never ran.
PRIMARY_CHAT_TIMEOUT_SECONDS = 20

# Creating the prompt cache also counts against the deadline, so cap it. If it
# is slower than this, the request goes ahead without the cache.
CACHE_CREATE_TIMEOUT_SECONDS = 5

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
    "If the user asks about their past performance, nutrition logs, daily nutrition plan "
    "(calorie or macro targets and planned meals), or workout schedule, "
    "or asks to log a "
    "manual workout or update their weight/injuries, you MUST use the provided tools "
    "to execute the action before answering. Never invent calorie or macro targets; "
    "call get_nutrition_plan to check their saved plan or direct them to create one in "
    "the Nutrition tab. Do not hallucinate database records. "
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


# ── Prompt cache (system prompt + tool declarations) ─────────────────────────
# Times use time.monotonic(), so they are unaffected by system clock changes.
_coach_cache_name: str | None = None
_coach_cache_refresh_at = 0.0  # replace the cache after this time
_next_cache_attempt = 0.0  # don't retry a failed create before this time
_coach_cache_lock = asyncio.Lock()


async def _get_coach_cache_name(client: genai.Client) -> str | None:
    """Return a live prompt-cache name, creating a new cache when needed.

    A new cache is created on first use and again shortly before the current
    one expires. Returns None when caching is unavailable (for example, the
    prompt is below Gemini's minimum cache size); the caller then sends the
    full system prompt and tools instead.
    """
    global _coach_cache_name, _coach_cache_refresh_at, _next_cache_attempt

    if _coach_cache_name and time.monotonic() < _coach_cache_refresh_at:
        return _coach_cache_name

    async with _coach_cache_lock:  # one request creates it; the rest wait for it
        now = time.monotonic()
        if _coach_cache_name and now < _coach_cache_refresh_at:
            return _coach_cache_name
        _coach_cache_name = None  # the old cache is about to expire; stop using it
        if now < _next_cache_attempt:
            return None
        try:
            cache = await asyncio.wait_for(
                client.aio.caches.create(
                    model=COACH_MODEL,
                    config=types.CreateCachedContentConfig(
                        system_instruction=_CHAT_SYSTEM_INSTRUCTION,
                        tools=[_COACH_TOOL],
                        ttl=f"{COACH_CACHE_TTL_SECONDS}s",
                    ),
                ),
                timeout=CACHE_CREATE_TIMEOUT_SECONDS,
            )
        except asyncio.TimeoutError:
            _next_cache_attempt = now + COACH_CACHE_RETRY_SECONDS
            logger.error(
                "Creating the Gemini coach prompt cache took over %ds; continuing "
                "without it (next try in %ds).",
                CACHE_CREATE_TIMEOUT_SECONDS,
                COACH_CACHE_RETRY_SECONDS,
            )
            return None
        except Exception as exc:
            _next_cache_attempt = now + COACH_CACHE_RETRY_SECONDS
            logger.error(
                "Could not create Gemini coach prompt cache (next try in %ds): %s",
                COACH_CACHE_RETRY_SECONDS,
                exc,
            )
            return None
        _coach_cache_name = cache.name
        _coach_cache_refresh_at = now + COACH_CACHE_TTL_SECONDS - COACH_CACHE_REFRESH_MARGIN_SECONDS
        logger.info("Created Gemini coach prompt cache: %s", cache.name)
        return _coach_cache_name


def _forget_coach_cache(name: str) -> None:
    """Stop using a cache Gemini rejected (e.g. deleted), so the next request makes a new one."""
    global _coach_cache_name
    if _coach_cache_name == name:
        _coach_cache_name = None


async def warm_coach_cache() -> None:
    """Create the prompt cache at server startup so the first chat doesn't wait for it."""
    try:
        client = _get_client()
    except RuntimeError as exc:
        logger.error("Skipping coach prompt cache: %s", exc)
        return
    async with client.aio:
        await _get_coach_cache_name(client)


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


_NUTRITION_PLAN_SYSTEM_INSTRUCTION = (
    "You are a nutrition coach, NOT a doctor. You suggest daily meal plans to hit exact "
    "pre-calculated nutrition targets. The given calorie and macro targets are fixed and "
    "must NEVER be changed or recalculated. Your ONLY job is to suggest realistic meals. "
    "Return a JSON array of meals whose combined totals are within 5% of the calorie_target, "
    "with protein_g, carbs_g, and fat_g as close as possible to the given targets. "
    "Use common, affordable foods with realistic household portions. "
    "Strictly respect the diet_preference, allergies, injuries, and medical_conditions "
    "provided in the JSON context. For any medical condition, keep meals simple and general, "
    "and make NO medical claims."
)


async def generate_nutrition_plan(
    profile_context: dict[str, Any],
    targets: dict[str, int],
    goal: str,
    diet_preference: str | None,
    meals_per_day: int = 4,
) -> list[dict[str, Any]]:
    """Suggest daily meals matching pre-calculated calorie and macro targets."""
    client = _get_client()
    payload = {
        "profile_context": profile_context,
        "targets": targets,
        "goal": goal,
        "diet_preference": diet_preference,
        "meals_per_day": meals_per_day,
    }
    prompt = (
        f"Nutrition plan context (JSON): {json.dumps(payload, default=str)}\n"
        f"Suggest exactly {meals_per_day} meals for one day as a JSON array of objects "
        "with keys: meal_name, description, calories, protein_g, carbs_g, fat_g."
    )
    async with client.aio:
        response = await client.aio.models.generate_content(
            model=COACH_MODEL,
            contents=prompt,
            config=types.GenerateContentConfig(
                system_instruction=_NUTRITION_PLAN_SYSTEM_INSTRUCTION,
                response_mime_type="application/json",
                response_schema=list[NutritionMealItem],
            ),
        )
    if response.parsed is not None:
        return [item.model_dump() for item in response.parsed]
    raw_items = json.loads(response.text)
    return [NutritionMealItem.model_validate(item).model_dump() for item in raw_items]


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
                # Built directly rather than with Part.from_function_response,
                # whose `id` argument only exists in newer google-genai releases.
                parts=[
                    types.Part(
                        function_response=types.FunctionResponse(
                            id=call.id,
                            name=call.name,
                            response=tools.run(call.name, call.args),
                        )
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
        cache_name = await _get_coach_cache_name(client)
        try:
            primary_config = (
                types.GenerateContentConfig(cached_content=cache_name)
                if cache_name is not None
                else _UNCACHED_CHAT_CONFIG
            )
            return await asyncio.wait_for(
                _generate_with_tools(
                    client, COACH_MODEL, contents, primary_config, tools
                ),
                timeout=PRIMARY_CHAT_TIMEOUT_SECONDS,
            )
        except asyncio.TimeoutError:
            logger.warning(
                "Primary chat model (%s) was too slow (over %ds). Falling back to %s.",
                COACH_MODEL,
                PRIMARY_CHAT_TIMEOUT_SECONDS,
                FALLBACK_CHAT_MODEL,
            )
            return await _generate_with_tools(
                client, FALLBACK_CHAT_MODEL, contents, _UNCACHED_CHAT_CONFIG, tools
            )
        except Exception as exc:
            # A 4xx (other than rate limiting) can mean Gemini no longer has the
            # cache, so make a new one next time. 5xx means the model is down.
            if (
                cache_name is not None
                and isinstance(exc, genai_errors.ClientError)
                and exc.code != 429
            ):
                _forget_coach_cache(cache_name)
            logger.warning(
                "Primary chat model (%s) failed (%s). Falling back to %s.",
                COACH_MODEL,
                exc,
                FALLBACK_CHAT_MODEL,
            )
            return await _generate_with_tools(
                client, FALLBACK_CHAT_MODEL, contents, _UNCACHED_CHAT_CONFIG, tools
            )
