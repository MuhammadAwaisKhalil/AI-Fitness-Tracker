"""
Pydantic schemas for request/response validation.
Uses EmailStr for strict email validation (requires pydantic[email]).
"""

import re
from datetime import date, datetime
from typing import Any, Literal, Optional

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator, model_validator


class UserSignup(BaseModel):
    """Request body for POST /user/signup (local account)."""

    email: EmailStr = Field(
        ...,
        examples=["user@example.com"],
        description="Valid email address.",
    )
    password: str = Field(
        ...,
        min_length=8,
        max_length=128,
        examples=["Str0ng!Pass"],
        description="Password (min 8 chars, must include uppercase, lowercase, digit, and special char).",
    )

    @field_validator("password")
    @classmethod
    def password_complexity(cls, v: str) -> str:
        if not re.search(r"[A-Z]", v):
            raise ValueError("Password must contain at least one uppercase letter.")
        if not re.search(r"[a-z]", v):
            raise ValueError("Password must contain at least one lowercase letter.")
        if not re.search(r"\d", v):
            raise ValueError("Password must contain at least one digit.")
        if not re.search(r"[!@#$%^&*()_+\-=\[\]{};':\"\\|,.<>\/?]", v):
            raise ValueError("Password must contain at least one special character.")
        return v


class UserLogin(BaseModel):
    """Request body for POST /user/login (local account) — used by OAuth2 form."""

    email: EmailStr = Field(..., examples=["user@example.com"])
    password: str = Field(..., examples=["Str0ng!Pass"])


class GoogleLoginRequest(BaseModel):
    """Request body for POST /user/google-login."""

    id_token: str = Field(
        ...,
        description="Google OAuth2 ID token obtained from the client SDK.",
    )


class TokenResponse(BaseModel):
    """Successful auth response containing a JWT bearer token."""

    access_token: str
    token_type: str = "bearer"
    email: str
    auth_provider: str = "local"


class UserProfile(BaseModel):
    """Public user profile (for protected endpoints)."""

    id: int
    email: str
    auth_provider: str

    class Config:
        from_attributes = True


class UserProfileDetailsResponse(BaseModel):
    """Full fitness profile returned by GET/PUT /user/profile."""

    has_profile: bool = False
    weight_kg: Optional[float] = None
    height_cm: Optional[float] = None
    age: Optional[int] = None
    sex: Optional[str] = None
    activity_level: Optional[str] = None
    fitness_goal: Optional[str] = None
    medical_conditions: Optional[str] = None


class UserProfileUpdateRequest(BaseModel):
    """Request body for PUT /user/profile."""

    weight_kg: float = Field(..., ge=20, le=400)
    height_cm: float = Field(..., ge=50, le=260)
    age: Optional[int] = Field(default=None, ge=18, le=100)
    sex: Optional[Literal["male", "female"]] = None
    activity_level: Optional[
        Literal["sedentary", "light", "moderate", "active", "very_active"]
    ] = None
    fitness_goal: str = Field(default="General fitness", min_length=1, max_length=255)
    medical_conditions: Optional[str] = Field(default=None, max_length=2000)


# ── AI Coach: Nutrition & Schedule Schemas ───────────────────────────────────
class NutritionLogRequest(BaseModel):
    """Request body for POST /coach/nutrition/log."""

    item: str = Field(..., min_length=1, max_length=255, examples=["grilled chicken breast"])
    quantity: float = Field(..., gt=0, examples=[150.0])
    unit: str = Field(..., min_length=1, max_length=50, examples=["grams"])
    item_type: Literal["food", "drink"] = Field(..., examples=["food"])


class NutritionValidationResult(BaseModel):
    """Structured output expected from the future LLM nutrition validator."""

    is_consumable: bool
    item_name: str
    calories: int = 0
    unit_used: str
    rejection_reason: Optional[str] = None


class NutritionLogResponse(BaseModel):
    """Response body for POST /coach/nutrition/log."""

    id: int
    user_id: int
    item_name: str
    item_type: str
    quantity: float
    unit: str
    calories: int
    logged_at: datetime

    class Config:
        from_attributes = True


class ScheduleRequest(BaseModel):
    """Request body for POST /coach/schedule/generate."""

    scheduled_date: Optional[date] = Field(
        default=None,
        description="Target date for the workout (defaults to today UTC if omitted).",
    )
    time_slot: str = Field(..., min_length=1, max_length=100, examples=["07:00 AM - 08:00 AM"])
    intensity_level: str = Field(..., min_length=1, max_length=50, examples=["moderate"])
    equipment: bool = Field(..., examples=[True])
    medical_disability: Optional[str] = Field(
        default=None,
        max_length=500,
        examples=["mild lower back pain"],
    )


class WorkoutScheduleResponse(BaseModel):
    """Response body for POST /coach/schedule/generate and schedule endpoints."""

    id: int
    user_id: int
    scheduled_date: date
    time_slot: str
    intensity_level: str
    equipment_available: bool
    exercises: list[dict[str, Any]]
    synced_to_calendar: bool
    is_active: bool = False
    plan_title: Optional[str] = None
    coach_note: Optional[str] = None

    class Config:
        from_attributes = True


class ScheduleExerciseItem(BaseModel):
    """Structured exercise item returned by the Schedule Agent."""

    exercise_name: str
    sets: int
    reps: int
    estimated_duration: str


class SchedulePlanOutput(BaseModel):
    """Structured plan output returned by the Schedule Agent."""

    plan_title: str
    coach_note: str
    exercises: list[ScheduleExerciseItem]


class DeleteScheduleResponse(BaseModel):
    """Response body for DELETE /coach/schedules/{schedule_id}."""

    deleted_id: int
    new_active_id: Optional[int] = None


class DeleteNutritionPlanResponse(BaseModel):
    """Response body for DELETE /coach/nutrition/plan."""

    deleted_id: int


class DeleteNutritionLogResponse(BaseModel):
    """Response body for DELETE /coach/nutrition/logs/{log_id}."""

    deleted_id: int


class ChatMessageItem(BaseModel):
    """Serialized persisted chat message."""

    id: int
    role: str
    message_text: str
    timestamp: datetime

    model_config = ConfigDict(from_attributes=True)


class ChatHistoryResponse(BaseModel):
    """Response body for GET /coach/chat/history."""

    messages: list[ChatMessageItem]


class DeleteChatHistoryResponse(BaseModel):
    """Response body for DELETE /coach/chat/history."""

    deleted_count: int


class WorkoutLogRequest(BaseModel):
    """Request body for POST /coach/workout/log (e.g. a camera-tracked set from the app)."""

    model_config = ConfigDict(str_strip_whitespace=True)

    exercise_name: str = Field(..., min_length=1, max_length=255, examples=["Squat"])
    reps: Optional[int] = Field(default=None, ge=0, le=10000, examples=[15])
    duration_minutes: Optional[float] = Field(default=None, gt=0, le=600, examples=[0.75])
    calories_burned: Optional[int] = Field(default=None, ge=0, le=5000, examples=[18])

    @model_validator(mode="after")
    def reps_or_duration(self) -> "WorkoutLogRequest":
        # Reject empty/0-rep rows (and holds under 5s, allowing tiny float tolerance).
        if self.reps is not None and self.reps <= 0:
            raise ValueError("reps must be greater than 0 when provided.")
        has_reps = self.reps is not None and self.reps > 0
        has_duration = (
            self.duration_minutes is not None
            and self.duration_minutes >= (5.0 / 60.0) - 1e-4
        )
        if not has_reps and not has_duration:
            raise ValueError(
                "Empty workout rejected: provide reps > 0 or duration of at least 5 seconds."
            )
        return self


class WorkoutLogResponse(BaseModel):
    """Response body for POST /coach/workout/log."""

    id: int
    user_id: int
    exercise_name: str
    reps: Optional[int]
    duration_minutes: Optional[float]
    calories_burned: Optional[int]
    logged_at: datetime

    class Config:
        from_attributes = True


class ChatRequest(BaseModel):
    """Request body for POST /coach/chat."""

    message: str = Field(..., min_length=1, max_length=2000, examples=["How much protein should I eat daily?"])


class ChatResponse(BaseModel):
    """Response body for POST /coach/chat."""

    reply: str


class NutritionPlanRequest(BaseModel):
    """Request body for POST /coach/nutrition/plan.

    Plans are for adults only (age 18+). Profile fields are optional because
    previously saved values from UserProfile can supply them.
    """

    age: Optional[int] = Field(default=None, ge=18, le=100, examples=[30])
    sex: Optional[Literal["male", "female"]] = Field(default=None, examples=["male"])
    weight_kg: Optional[float] = Field(default=None, ge=30, le=300, examples=[80.0])
    height_cm: Optional[float] = Field(default=None, ge=120, le=230, examples=[180.0])
    activity_level: Optional[
        Literal["sedentary", "light", "moderate", "active", "very_active"]
    ] = Field(default=None, examples=["moderate"])
    goal: Literal["lose", "maintain", "gain"] = Field(
        default="maintain", examples=["maintain"]
    )
    diet_preference: Optional[str] = Field(
        default=None, max_length=100, examples=["vegetarian"]
    )
    workout_schedule_id: Optional[int] = Field(
        default=None,
        description="Optional WorkoutSchedule ID to pair this nutrition plan with (defaults to active plan).",
    )


class NutritionMealItem(BaseModel):
    """Structured meal suggestion returned by the Nutrition Plan LLM agent."""

    meal_name: str = Field(..., min_length=1, max_length=100)
    description: str = Field(..., min_length=1, max_length=500)
    calories: int = Field(..., ge=0, le=4000)
    protein_g: int = Field(..., ge=0, le=400)
    carbs_g: int = Field(..., ge=0, le=600)
    fat_g: int = Field(..., ge=0, le=300)


class NutritionPlanResponse(BaseModel):
    """Response body for GET and POST /coach/nutrition/plan."""

    model_config = ConfigDict(from_attributes=True)

    id: int
    user_id: int
    workout_schedule_id: Optional[int] = None
    workout_plan_title: Optional[str] = None
    goal: str
    activity_level: str
    diet_preference: Optional[str] = None
    age: int
    sex: str
    weight_kg: float
    height_cm: float
    bmr: int
    tdee: int
    calorie_target: int
    protein_g: int
    carbs_g: int
    fat_g: int
    meals: list[NutritionMealItem]
    created_at: datetime
    disclaimer: str = (
        "General guidance, not medical advice; talk to a doctor or registered dietitian."
    )
