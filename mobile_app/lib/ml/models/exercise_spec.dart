import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Form check callback signature: takes all detected joints and the active body side,
/// and returns a warning message string or null if the form is correct.
typedef FormCheckFn = String? Function(Map<String, dynamic> joints, String side);

/// Categories for exercises to group them cleanly in the UI
enum ExerciseCategory {
  strength,
  legs,
  cardio,
  core,
}

extension ExerciseCategoryExtension on ExerciseCategory {
  String get label {
    switch (this) {
      case ExerciseCategory.strength:
        return 'Strength';
      case ExerciseCategory.legs:
        return 'Legs';
      case ExerciseCategory.cardio:
        return 'Cardio';
      case ExerciseCategory.core:
        return 'Core';
    }
  }

  // Abstract icons only (no human figures), matching the app's style guide.
  IconData get icon {
    switch (this) {
      case ExerciseCategory.strength:
        return Icons.fitness_center_rounded;
      case ExerciseCategory.legs:
        return Icons.stairs_rounded;
      case ExerciseCategory.cardio:
        return Icons.monitor_heart_rounded;
      case ExerciseCategory.core:
        return Icons.adjust_rounded;
    }
  }

  /// Every category uses the single brand accent so the UI stays consistent.
  Color get color => AppColors.lime;
}

/// Dataclass defining the constraints, angles, rules, and UI metadata for an exercise.
class ExerciseSpec {
  /// Name of the exercise (e.g. "Bicep Curl", "Squat", "Jumping Jacks")
  final String name;

  /// Category: strength, legs, cardio, core
  final ExerciseCategory category;

  /// Target muscle group for badges and summary (e.g. "Biceps", "Quads & Glutes")
  final String targetMuscle;

  /// (first, middle, last) joint suffixes; the middle one is the angle vertex.
  /// For instance: ["shoulder", "elbow", "wrist"] for curls.
  final List<String> joints;

  /// Joint angle in the start position (arm straight, standing, plank).
  final double extended;

  /// Joint angle at full range. May be above or below [extended]: for a
  /// squat it is lower, for a shoulder press or jumping jack it is higher.
  final double flexed;

  /// Reaching past this but not [flexed] is a partial rep (not counted).
  final double partial;

  /// Feedback string for a partial rep
  final String partialMsg;

  /// Whether this is a static hold exercise (like Plank) measured in seconds rather than reps
  final bool isHoldBased;

  /// MET (Metabolic Equivalent of Task) value for estimating calories burned
  final double metValue;

  /// Visual instruction shown to the user when switching to this exercise
  final String setupInstruction;

  /// Visual cue for optimal biomechanical alignment
  final String visualCue;

  /// Optional custom form check callback: (joints, side) -> warning string or null
  final FormCheckFn? formCheck;

  /// Track whichever side is moving more (for alternating curls or high
  /// knees) instead of the side the camera sees best.
  final bool trackBothSides;

  /// With [trackBothSides]: every side's movement is its own rep (high
  /// knees). Otherwise both sides finishing together count as one rep
  /// (curling or pressing with both arms at once).
  final bool countEachSide;

  /// Exercise is done lying face-down (push-up, plank): reps and hold time
  /// only count while the body is roughly horizontal.
  final bool horizontalBody;

  /// Exercise requires legs to spread wide during the rep (jumping jacks).
  final bool requireLegSpread;

  /// Feedback shown when arms reach full range without spreading legs.
  final String legSpreadMsg;

  /// Spoken/shown when full range is reached, before returning.
  final String depthMsg;

  const ExerciseSpec({
    required this.name,
    this.category = ExerciseCategory.strength,
    this.targetMuscle = 'Full Body',
    required this.joints,
    required this.extended,
    required this.flexed,
    required this.partial,
    required this.partialMsg,
    this.isHoldBased = false,
    this.metValue = 5.0,
    this.setupInstruction = 'Get into starting position facing the camera',
    this.visualCue = 'Maintain controlled tempo and full range of motion',
    this.formCheck,
    this.trackBothSides = false,
    this.countEachSide = false,
    this.horizontalBody = false,
    this.requireLegSpread = false,
    this.legSpreadMsg = 'Jump your feet wide as you raise your arms',
    this.depthMsg = 'Full range! Now back to start',
  });

  /// +1 when the angle closes during the rep (curl, squat), -1 when it opens
  /// (shoulder press, jumping jacks).
  double get direction => flexed < extended ? 1.0 : -1.0;
}
