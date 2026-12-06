"""Unit tests for app.services.nutrition_service."""

import pytest

from app.services.nutrition_service import (
    NutritionTargets,
    calculate_nutrition_targets,
    plan_blocker,
)


def test_reference_mifflin_st_jeor_male():
    targets = calculate_nutrition_targets(
        age=30,
        sex="male",
        weight_kg=80,
        height_cm=180,
        activity_level="moderate",
        goal="maintain",
    )
    assert isinstance(targets, NutritionTargets)
    assert targets.bmr == 1780
    assert targets.tdee == round(1780 * 1.55)
    assert targets.calorie_target == targets.tdee
    assert targets.as_dict()["bmr"] == 1780


def test_calorie_floors_enforced():
    female = calculate_nutrition_targets(
        age=65,
        sex="female",
        weight_kg=42,
        height_cm=150,
        activity_level="sedentary",
        goal="lose",
    )
    assert female.calorie_target == 1200

    male = calculate_nutrition_targets(
        age=65,
        sex="male",
        weight_kg=45,
        height_cm=155,
        activity_level="sedentary",
        goal="lose",
    )
    assert male.calorie_target == 1500


def test_goal_ordering_lose_maintain_gain():
    kwargs = dict(
        age=28,
        sex="female",
        weight_kg=65,
        height_cm=168,
        activity_level="moderate",
    )
    lose = calculate_nutrition_targets(goal="lose", **kwargs)
    maintain = calculate_nutrition_targets(goal="maintain", **kwargs)
    gain = calculate_nutrition_targets(goal="gain", **kwargs)
    assert lose.calorie_target < maintain.calorie_target < gain.calorie_target


def test_macros_sum_near_calorie_target():
    for sex in ("male", "female"):
        for goal in ("lose", "maintain", "gain"):
            t = calculate_nutrition_targets(
                age=32,
                sex=sex,
                weight_kg=75,
                height_cm=175,
                activity_level="active",
                goal=goal,
            )
            macro_kcal = t.protein_g * 4 + t.carbs_g * 4 + t.fat_g * 9
            assert abs(macro_kcal - t.calorie_target) <= 15
            assert t.carbs_g >= 0


def test_protein_capped_at_35_percent_for_heavy_user():
    t = calculate_nutrition_targets(
        age=40,
        sex="male",
        weight_kg=250,
        height_cm=180,
        activity_level="sedentary",
        goal="lose",
    )
    # 250 * 2.0 = 500g would exceed 35% of calorie_target; verify cap applies
    max_protein = round((t.calorie_target * 0.35) / 4.0)
    assert t.protein_g == max_protein
    assert t.carbs_g >= 0


@pytest.mark.parametrize(
    "bad_kwargs",
    [
        dict(age=17, sex="male", weight_kg=70, height_cm=175, activity_level="moderate"),
        dict(age=101, sex="male", weight_kg=70, height_cm=175, activity_level="moderate"),
        dict(age=25, sex="other", weight_kg=70, height_cm=175, activity_level="moderate"),
        dict(age=25, sex="male", weight_kg=29, height_cm=175, activity_level="moderate"),
        dict(age=25, sex="male", weight_kg=301, height_cm=175, activity_level="moderate"),
        dict(age=25, sex="male", weight_kg=70, height_cm=119, activity_level="moderate"),
        dict(age=25, sex="male", weight_kg=70, height_cm=231, activity_level="moderate"),
        dict(age=25, sex="male", weight_kg=70, height_cm=175, activity_level="extreme"),
        dict(age=25, sex="male", weight_kg=70, height_cm=175, activity_level="moderate", goal="bulk"),
    ],
)
def test_invalid_inputs_raise_value_error(bad_kwargs):
    with pytest.raises(ValueError):
        calculate_nutrition_targets(**bad_kwargs)


def test_plan_blocker_cases():
    assert plan_blocker(None, "lose") is None
    assert plan_blocker("mild knee pain", "lose") is None

    for goal in ("lose", "maintain", "gain"):
        msg = plan_blocker("history of anorexia", goal)
        assert msg is not None
        assert "doctor" in msg.lower() or "dietitian" in msg.lower()

    assert plan_blocker("pregnant, second trimester", "lose") is not None
    assert plan_blocker("currently breastfeeding", "lose") is not None
    assert plan_blocker("pregnant, second trimester", "maintain") is None
    assert plan_blocker("currently breastfeeding", "gain") is None
