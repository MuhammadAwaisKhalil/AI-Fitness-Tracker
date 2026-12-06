"""
Pure nutrition target calculations and best-effort safety blocker.

No database, network, or LLM calls live here.
"""

from dataclasses import asdict, dataclass
import math
import re
from typing import Optional

ACTIVITY_FACTORS: dict[str, float] = {
    "sedentary": 1.2,
    "light": 1.375,
    "moderate": 1.55,
    "active": 1.725,
    "very_active": 1.9,
}

GOAL_CALORIE_MULTIPLIERS: dict[str, float] = {
    "lose": 0.80,
    "maintain": 1.00,
    "gain": 1.10,
}

PROTEIN_G_PER_KG: dict[str, float] = {
    "lose": 2.0,
    "maintain": 1.6,
    "gain": 1.8,
}

CALORIE_FLOORS: dict[str, int] = {
    "female": 1200,
    "male": 1500,
}

_EATING_DISORDER_PATTERN = re.compile(
    r"\b("
    r"eating disorder|anorexia|anorexic|bulimia|bulimic|"
    r"binge eating|orthorexia|arfid|ednos"
    r")\b",
    re.IGNORECASE,
)

_PREGNANCY_OR_BREASTFEEDING_PATTERN = re.compile(
    r"\b("
    r"pregnant|pregnancy|expecting|breastfeeding|breast feeding|"
    r"lactating|lactation|nursing"
    r")\b",
    re.IGNORECASE,
)


@dataclass(frozen=True)
class NutritionTargets:
    """Calculated daily energy and macronutrient targets (all rounded ints)."""

    bmr: int
    tdee: int
    calorie_target: int
    protein_g: int
    carbs_g: int
    fat_g: int

    def as_dict(self) -> dict[str, int]:
        return asdict(self)


def _validate_inputs(
    age: int,
    sex: str,
    weight_kg: float,
    height_cm: float,
    activity_level: str,
    goal: str,
) -> tuple[int, str, float, float, str, str]:
    if isinstance(age, bool) or not isinstance(age, int):
        raise ValueError("age must be an integer between 18 and 100.")
    if not 18 <= age <= 100:
        raise ValueError("age must be between 18 and 100 (adults only).")

    normalized_sex = (sex or "").strip().lower()
    if normalized_sex not in CALORIE_FLOORS:
        raise ValueError("sex must be 'male' or 'female'.")

    if isinstance(weight_kg, bool) or not isinstance(weight_kg, (int, float)):
        raise ValueError("weight_kg must be a number between 30 and 300.")
    w = float(weight_kg)
    if math.isnan(w) or not 30.0 <= w <= 300.0:
        raise ValueError("weight_kg must be between 30 and 300.")

    if isinstance(height_cm, bool) or not isinstance(height_cm, (int, float)):
        raise ValueError("height_cm must be a number between 120 and 230.")
    h = float(height_cm)
    if math.isnan(h) or not 120.0 <= h <= 230.0:
        raise ValueError("height_cm must be between 120 and 230.")

    normalized_activity = (activity_level or "").strip().lower()
    if normalized_activity not in ACTIVITY_FACTORS:
        raise ValueError(
            "activity_level must be one of: sedentary, light, moderate, active, very_active."
        )

    normalized_goal = (goal or "").strip().lower()
    if normalized_goal not in GOAL_CALORIE_MULTIPLIERS:
        raise ValueError("goal must be one of: lose, maintain, gain.")

    return age, normalized_sex, w, h, normalized_activity, normalized_goal


def calculate_nutrition_targets(
    *,
    age: int,
    sex: str,
    weight_kg: float,
    height_cm: float,
    activity_level: str,
    goal: str = "maintain",
) -> NutritionTargets:
    """Calculate Mifflin-St Jeor BMR, TDEE, calorie target, and macros."""
    age_v, sex_v, weight_v, height_v, activity_v, goal_v = _validate_inputs(
        age, sex, weight_kg, height_cm, activity_level, goal
    )

    sex_offset = 5.0 if sex_v == "male" else -161.0
    raw_bmr = 10.0 * weight_v + 6.25 * height_v - 5.0 * age_v + sex_offset
    raw_tdee = raw_bmr * ACTIVITY_FACTORS[activity_v]
    raw_target = raw_tdee * GOAL_CALORIE_MULTIPLIERS[goal_v]

    bmr = int(round(raw_bmr))
    tdee = int(round(raw_tdee))
    calorie_target = max(CALORIE_FLOORS[sex_v], int(round(raw_target)))

    desired_protein_g = weight_v * PROTEIN_G_PER_KG[goal_v]
    max_protein_g = (calorie_target * 0.35) / 4.0
    protein_g = int(round(min(desired_protein_g, max_protein_g)))

    fat_g = int(round((calorie_target * 0.25) / 9.0))

    remaining_calories = max(0, calorie_target - (protein_g * 4) - (fat_g * 9))
    carbs_g = int(round(remaining_calories / 4.0))

    return NutritionTargets(
        bmr=bmr,
        tdee=tdee,
        calorie_target=calorie_target,
        protein_g=protein_g,
        carbs_g=carbs_g,
        fat_g=fat_g,
    )


def plan_blocker(medical_conditions: Optional[str], goal: str) -> Optional[str]:
    """Return a safety notice when generating a plan is unsafe without clinical oversight.

    Note: This is a best-effort keyword match and will miss some phrasings,
    abbreviations, or unstated conditions. It is not a medical guarantee.
    """
    if not medical_conditions or not medical_conditions.strip():
        return None

    text = medical_conditions.strip()
    normalized_goal = (goal or "").strip().lower()

    if _EATING_DISORDER_PATTERN.search(text):
        return (
            "Because your profile mentions an eating disorder, we cannot generate an "
            "automated calorie or macro plan. Please see a doctor or registered dietitian "
            "for individualized support."
        )

    if normalized_goal == "lose" and _PREGNANCY_OR_BREASTFEEDING_PATTERN.search(text):
        return (
            "We cannot generate a weight-loss calorie deficit plan during pregnancy or "
            "breastfeeding. Please see a doctor or registered dietitian for safe guidance."
        )

    return None
