import 'dart:math' as math;

import 'angle_utils.dart';
import 'models/exercise_spec.dart';

/// Minimum visibility threshold: ignore joints ML Kit is not confident about.
const double minVisibility = 0.5;

// ---------------- GEOMETRY HELPERS ----------------

/// Returns the named joints as (x, y) points, or null if any is missing or
/// below [minVisibility].
List<math.Point<double>>? _points(
    Map<String, dynamic> joints, List<String> names) {
  final out = <math.Point<double>>[];
  for (final name in names) {
    final j = joints[name];
    if (j is! Map<String, dynamic>) return null;
    if ((j['visibility'] as num).toDouble() < minVisibility) return null;
    out.add(math.Point((j['x'] as num).toDouble(), (j['y'] as num).toDouble()));
  }
  return out;
}

/// Angle in degrees between the segment a->b and straight up/down
/// (0 = vertical, 90 = horizontal). Image y grows downward.
double _fromVertical(math.Point<double> a, math.Point<double> b) {
  final dx = (b.x - a.x).abs(), dy = (b.y - a.y).abs();
  return math.atan2(dx, dy) * 180 / math.pi;
}

/// Whether the body is roughly horizontal (push-up / plank position), using
/// shoulder->ankle or, if the ankle is hidden, shoulder->hip. Null when the
/// joints aren't visible.
bool? isBodyHorizontal(Map<String, dynamic> joints, String side) {
  final pts = _points(joints, ['${side}_shoulder', '${side}_ankle']) ??
      _points(joints, ['${side}_shoulder', '${side}_hip']);
  if (pts == null) return null;
  return _fromVertical(pts[0], pts[1]) > 55;
}

/// Checks whether the user's legs are visible and spread wide (jumping jacks),
/// using ankle separation relative to hip/shoulder width with a knee fallback.
({bool visible, bool wide}) legSpreadCheck(Map<String, dynamic> joints) {
  final hips = _points(joints, ['left_hip', 'right_hip']);
  final shoulders = _points(joints, ['left_shoulder', 'right_shoulder']);
  final hipW = hips != null ? (hips[0].x - hips[1].x).abs() : 0.0;
  final shoulderW =
      shoulders != null ? (shoulders[0].x - shoulders[1].x).abs() : 0.0;
  final refW = math.max(hipW, shoulderW * 0.65);
  if (refW < 1.0) return (visible: false, wide: false);

  final ankles = _points(joints, ['left_ankle', 'right_ankle']);
  if (ankles != null) {
    final spread = (ankles[0].x - ankles[1].x).abs();
    return (visible: true, wide: spread / refW >= 1.45);
  }

  final knees = _points(joints, ['left_knee', 'right_knee']);
  if (knees != null) {
    final spread = (knees[0].x - knees[1].x).abs();
    return (visible: true, wide: spread / refW >= 1.25);
  }

  return (visible: false, wide: false);
}

/// Checks that shoulder, hip and ankle form a straight line, and says which
/// way the hips are off: sagging below the line or piked above it.
String? _bodyLineCheck(
    Map<String, dynamic> joints, String side, double tolerance) {
  final pts = _points(
      joints, ['${side}_shoulder', '${side}_hip', '${side}_ankle']);
  if (pts == null) return null;
  final s = pts[0], h = pts[1], a = pts[2];
  final bend = 180 - calculateAngle(
    {'x': s.x, 'y': s.y},
    {'x': h.x, 'y': h.y},
    {'x': a.x, 'y': a.y},
  );
  if (bend < tolerance) return null;
  // Height of the hip relative to the shoulder-ankle line (y grows down).
  final dx = a.x - s.x;
  if (dx.abs() < 1) return null;
  final lineY = s.y + (h.x - s.x) * (a.y - s.y) / dx;
  return h.y > lineY
      ? 'Hips sagging! Squeeze your core and glutes'
      : 'Hips too high! Lower them in line with your body';
}

// ---------------- FORM CHECKS ----------------

/// Push-up: shoulder, hip and ankle in one line.
String? pushupFormCheck(Map<String, dynamic> joints, String side) =>
    _bodyLineCheck(joints, side, 25);

/// Plank: a slightly tighter body line than push-ups.
String? plankFormCheck(Map<String, dynamic> joints, String side) =>
    _bodyLineCheck(joints, side, 20);

/// Squat: torso shouldn't fold far forward.
String? squatFormCheck(Map<String, dynamic> joints, String side) {
  final pts = _points(joints, ['${side}_hip', '${side}_shoulder']);
  if (pts == null) return null;
  if (_fromVertical(pts[0], pts[1]) > 55) {
    return 'Chest up! Keep your back neutral';
  }
  return null;
}

/// Lunge: torso stays upright.
String? lungeFormCheck(Map<String, dynamic> joints, String side) {
  final pts = _points(joints, ['${side}_hip', '${side}_shoulder']);
  if (pts == null) return null;
  if (_fromVertical(pts[0], pts[1]) > 35) {
    return 'Keep your torso upright';
  }
  return null;
}

/// Bicep curl: the upper arm stays by the side instead of swinging.
String? curlFormCheck(Map<String, dynamic> joints, String side) {
  final pts = _points(joints, ['${side}_shoulder', '${side}_elbow']);
  if (pts == null) return null;
  if (_fromVertical(pts[0], pts[1]) > 40) {
    return 'Keep your elbows pinned to your sides';
  }
  return null;
}

// ---------------- EXERCISE DEFINITIONS BY CATEGORY ----------------

// --- STRENGTH ---
// Angles are 2D, so thresholds allow for some foreshortening when the
// camera isn't exactly side-on.
final ExerciseSpec bicepCurl = ExerciseSpec(
  name: 'Bicep Curl',
  category: ExerciseCategory.strength,
  targetMuscle: 'Biceps & Forearms',
  joints: const ['shoulder', 'elbow', 'wrist'],
  extended: 150.0, // arm hanging straight
  flexed: 70.0, // weight up at the shoulder
  partial: 115.0,
  partialMsg: 'Curl all the way up',
  depthMsg: 'Squeeze! Now lower it slowly',
  metValue: 4.0,
  setupInstruction:
      'Stand at a slight angle to the camera, arms by your sides with weights',
  visualCue: 'Keep elbows locked against your ribs throughout the curl',
  formCheck: curlFormCheck,
  trackBothSides: true, // alternating curls work too
);

final ExerciseSpec pushUp = ExerciseSpec(
  name: 'Push-Up',
  category: ExerciseCategory.strength,
  targetMuscle: 'Chest, Shoulders & Triceps',
  joints: const ['shoulder', 'elbow', 'wrist'],
  extended: 155.0, // arms locked out
  flexed: 95.0, // chest near the floor
  partial: 125.0,
  partialMsg: 'Lower your chest further',
  depthMsg: 'Good depth! Now push back up',
  metValue: 7.0,
  setupInstruction: 'Position phone on the floor, side view in high plank',
  visualCue: 'Form a straight line from crown of head to heels',
  formCheck: pushupFormCheck,
  horizontalBody: true,
);

final ExerciseSpec shoulderPress = ExerciseSpec(
  name: 'Shoulder Press',
  category: ExerciseCategory.strength,
  targetMuscle: 'Deltoids & Triceps',
  joints: const ['shoulder', 'elbow', 'wrist'],
  // Starts with weights at the shoulders and presses up, so the angle
  // opens during the rep and the first press counts.
  extended: 85.0,
  flexed: 155.0, // arms locked overhead
  partial: 130.0,
  partialMsg: 'Press all the way overhead',
  depthMsg: 'Locked out! Now lower with control',
  metValue: 5.0,
  setupInstruction: 'Stand or sit facing camera, weights at shoulder height',
  visualCue: 'Press weights directly overhead without arching lower back',
  trackBothSides: true,
);

// --- LEGS ---
final ExerciseSpec squat = ExerciseSpec(
  name: 'Squat',
  category: ExerciseCategory.legs,
  targetMuscle: 'Quads, Glutes & Hamstrings',
  joints: const ['hip', 'knee', 'ankle'],
  extended: 160.0,
  flexed: 100.0,
  partial: 130.0,
  partialMsg: 'Go deeper - hips parallel to knees',
  depthMsg: 'Full depth! Now push back up',
  metValue: 6.0,
  setupInstruction: 'Step 6-8 feet back, angled profile so hips and knees are visible',
  visualCue: 'Push knees outward and send hips back like sitting into a chair',
  formCheck: squatFormCheck,
);

final ExerciseSpec lunge = ExerciseSpec(
  name: 'Lunge',
  category: ExerciseCategory.legs,
  targetMuscle: 'Quads, Glutes & Calves',
  joints: const ['hip', 'knee', 'ankle'],
  extended: 155.0,
  flexed: 100.0,
  partial: 130.0,
  partialMsg: 'Drop rear knee closer to the floor',
  depthMsg: 'Good depth! Now drive back up',
  metValue: 5.5,
  setupInstruction: 'Stand in side profile, step forward into a split stance',
  visualCue: 'Both front and back knees should form 90° angles at depth',
  formCheck: lungeFormCheck,
  trackBothSides: true, // the front knee bends most, whichever leg it is
);

// --- CORE ---
final ExerciseSpec plank = ExerciseSpec(
  name: 'Plank',
  category: ExerciseCategory.core,
  targetMuscle: 'Transverse Abdominis & Lower Back',
  joints: const ['shoulder', 'hip', 'ankle'],
  extended: 175.0, // straight body line
  flexed: 175.0,
  partial: 160.0,
  partialMsg: 'Engage core - do not sag',
  isHoldBased: true,
  metValue: 4.0,
  setupInstruction: 'Place phone on floor, hold a solid forearm or push-up plank',
  visualCue: 'Tuck pelvis, brace abdomen tightly as if taking a punch',
  formCheck: plankFormCheck,
  horizontalBody: true,
);

// --- CARDIO ---
final ExerciseSpec jumpingJacks = ExerciseSpec(
  name: 'Jumping Jacks',
  category: ExerciseCategory.cardio,
  targetMuscle: 'Full Body Cardiovascular',
  joints: const ['hip', 'shoulder', 'wrist'],
  extended: 35.0, // arms down by sides
  flexed: 140.0, // hands overhead
  partial: 100.0,
  partialMsg: 'Bring hands all the way overhead',
  depthMsg: 'Hands up! Now back down',
  metValue: 8.5,
  setupInstruction: 'Step 8-10 feet back so your full body from head to feet is in view',
  visualCue: 'Synchronize arm overhead clapping with wide foot jumps',
  requireLegSpread: true,
);

final ExerciseSpec highKnees = ExerciseSpec(
  name: 'High Knees',
  category: ExerciseCategory.cardio,
  targetMuscle: 'Hip Flexors & Core Cardio',
  joints: const ['shoulder', 'hip', 'knee'],
  extended: 160.0, // standing upright
  flexed: 105.0, // knee driven up toward hip height
  partial: 135.0,
  partialMsg: 'Drive your knee higher, up to hip level',
  depthMsg: 'Good height! Switch legs',
  metValue: 9.0,
  setupInstruction: 'Stand at an angle to the camera so your knees are visible from the side',
  visualCue: 'Explosive drive off balls of feet, drive knees up to hip height',
  trackBothSides: true,
  countEachSide: true, // each knee drive is a rep
);

/// Master exercise dictionary mapped by ID
final Map<String, ExerciseSpec> exercises = {
  '1': bicepCurl,
  '2': pushUp,
  '3': shoulderPress,
  '4': squat,
  '5': lunge,
  '6': plank,
  '7': jumpingJacks,
  '8': highKnees,
};

/// Get all exercises belonging to a specific category
List<MapEntry<String, ExerciseSpec>> getExercisesByCategory(ExerciseCategory category) {
  return exercises.entries.where((entry) => entry.value.category == category).toList();
}
