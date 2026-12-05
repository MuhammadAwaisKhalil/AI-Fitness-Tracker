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
    """Response body for POST /coach/schedule/generate."""

    id: int
    user_id: int
    scheduled_date: date
    time_slot: str
    intensity_level: str
    equipment_available: bool
    exercises: list[dict[str, Any]]
    synced_to_calendar: bool

    class Config:
        from_attributes = True


class ScheduleExerciseItem(BaseModel):
    """Structured exercise item returned by the Schedule Agent."""

    exercise_name: str
    sets: int
    reps: int
    estimated_duration: str


class WorkoutLogRequest(BaseModel):
    """Request body for POST /coach/workout/log (e.g. a camera-tracked set from the app)."""

    model_config = ConfigDict(str_strip_whitespace=True)

    exercise_name: str = Field(..., min_length=1, max_length=255, examples=["Squat"])
    reps: Optional[int] = Field(default=None, ge=1, le=10000, examples=[15])
    duration_minutes: Optional[float] = Field(default=None, gt=0, le=600, examples=[0.75])
    calories_burned: Optional[int] = Field(default=None, ge=0, le=5000, examples=[18])

    @model_validator(mode="after")
    def reps_or_duration(self) -> "WorkoutLogRequest":
        # Mirrors the ck_workout_logs_reps_or_duration check constraint in the database.
        if self.reps is None and self.duration_minutes is None:
            raise ValueError("Provide reps, duration_minutes, or both.")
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
