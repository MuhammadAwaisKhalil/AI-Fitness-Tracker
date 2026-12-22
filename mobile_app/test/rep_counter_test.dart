import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/ml/form_rules.dart';
import 'package:mobile_app/ml/models/exercise_spec.dart';
import 'package:mobile_app/ml/rep_counter.dart';

/// Builds a pose where each side's tracked joint chain forms the given angle.
/// The vertex sits at a fixed point; the first segment points up and the
/// second is rotated by the angle, so calculateAngle() returns it exactly.
Map<String, dynamic> pose(
  ExerciseSpec spec, {
  double? left,
  double? right,
  bool horizontal = false,
}) {
  final joints = <String, dynamic>{};
  void chain(String side, double deg, double ox) {
    final b = math.Point<double>(ox, 400);
    final up = horizontal ? const math.Point(-1.0, 0.0) : const math.Point(0.0, -1.0);
    final r = deg * math.pi / 180;
    final c = math.Point(
      up.x * math.cos(r) - up.y * math.sin(r),
      up.x * math.sin(r) + up.y * math.cos(r),
    );
    Map<String, dynamic> j(double x, double y) =>
        {'x': x, 'y': y, 'visibility': 0.95};
    joints['${side}_${spec.joints[0]}'] = j(b.x + up.x * 120, b.y + up.y * 120);
    joints['${side}_${spec.joints[1]}'] = j(b.x, b.y);
    joints['${side}_${spec.joints[2]}'] = j(b.x + c.x * 120, b.y + c.y * 120);
  }

  if (left != null) chain('left', left, 300);
  if (right != null) chain('right', right, 500);
  return joints;
}

class FakeClock {
  DateTime now = DateTime(2026, 1, 1);
  DateTime call() => now;
  void tick([int ms = 50]) => now = now.add(Duration(milliseconds: ms));
}

/// Moves one side from [from] to [to] and back over [ms] milliseconds.
void sweep(RepCounter c, FakeClock clock, double from, double to,
    {int ms = 1000, bool both = false, bool horizontal = false}) {
  const steps = 20;
  for (var i = 0; i <= steps * 2; i++) {
    final t = i <= steps ? i / steps : (steps * 2 - i) / steps;
    final a = from + (to - from) * t;
    c.update(pose(c.spec,
        left: a, right: both ? a : null, horizontal: horizontal));
    clock.tick(ms ~/ (steps * 2));
  }
}

RepCounter start(ExerciseSpec spec, FakeClock clock,
    {bool both = false, bool horizontal = false}) {
  final c = RepCounter(spec, clock: clock.call);
  for (var i = 0; i < 5; i++) {
    c.update(pose(spec,
        left: spec.extended + 5 * spec.direction,
        right: both ? spec.extended + 5 * spec.direction : null,
        horizontal: horizontal));
    clock.tick();
  }
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('full curls count, partial curls do not', () {
    final clock = FakeClock();
    final c = start(bicepCurl, clock);
    expect(c.stage, 'top');
    sweep(c, clock, 160, 45);
    sweep(c, clock, 160, 45);
    expect(c.reps, 2);
    expect(c.goodReps, 2);

    sweep(c, clock, 160, 100); // only part way up
    expect(c.reps, 2, reason: 'a partial curl must not be counted');
    expect(c.partialReps, 1);
    expect(c.feedback, contains("didn't count"));
  });

  test('jitter near the start position is not a rep', () {
    final clock = FakeClock();
    final c = start(squat, clock);
    for (var i = 0; i < 40; i++) {
      c.update(pose(squat, left: i.isEven ? 170 : 125));
      clock.tick(30);
    }
    expect(c.reps, 0);
  });

  test('a single noisy frame does not complete a rep', () {
    final clock = FakeClock();
    final c = start(squat, clock);
    for (final a in <double>[150, 130, 110, 95, 170, 95, 100, 120, 150, 170]) {
      c.update(pose(squat, left: a));
      clock.tick(120);
    }
    expect(c.reps, 1);
  });

  test('shoulder press counts the first press from the shoulders', () {
    final clock = FakeClock();
    final c = start(shoulderPress, clock);
    sweep(c, clock, 80, 165);
    expect(c.reps, 1);
    sweep(c, clock, 80, 145); // not locked out
    expect(c.reps, 1);
    expect(c.partialReps, 1);
  });

  test('jumping jacks: arms overhead + wide legs count, arm-only or closed-feet do not', () {
    Map<String, dynamic> jackPose(double armDeg, {double? ankleSpread}) {
      final joints = pose(jumpingJacks, left: armDeg);
      // Keep left_hip at pose()'s exact angle position; place right_hip 60 px away
      // so hipWidth = 60 px and ankleSpread >= 87 px (1.45x) counts as wide.
      final lh = joints['left_hip'] as Map<String, dynamic>;
      final lhx = (lh['x'] as num).toDouble();
      final lhy = (lh['y'] as num).toDouble();
      joints['right_hip'] = {'x': lhx + 60.0, 'y': lhy, 'visibility': 0.95};
      if (ankleSpread != null) {
        final half = ankleSpread / 2.0;
        final cx = lhx + 30.0;
        joints['left_ankle'] = {'x': cx - half, 'y': 700.0, 'visibility': 0.95};
        joints['right_ankle'] = {'x': cx + half, 'y': 700.0, 'visibility': 0.95};
      }
      return joints;
    }

    void sweepJack(
      RepCounter c,
      FakeClock clock,
      double fromDeg,
      double toDeg, {
      double? peakSpread,
      int ms = 700,
    }) {
      const steps = 20;
      for (var i = 0; i <= steps * 2; i++) {
        final t = i <= steps ? i / steps : (steps * 2 - i) / steps;
        final a = fromDeg + (toDeg - fromDeg) * t;
        final spread = peakSpread == null ? null : 36.0 + (peakSpread - 36.0) * t;
        c.update(jackPose(a, ankleSpread: spread));
        clock.tick(ms ~/ (steps * 2));
      }
    }

    final clock = FakeClock();
    final c = RepCounter(jumpingJacks, clock: clock.call);
    for (var i = 0; i < 5; i++) {
      c.update(jackPose(30, ankleSpread: 36));
      clock.tick();
    }

    // 2 valid full-body jumping jacks (arms overhead + wide stance 110px > 87px).
    sweepJack(c, clock, 20, 165, peakSpread: 110);
    sweepJack(c, clock, 20, 165, peakSpread: 110);
    expect(c.reps, 2);

    // Small arm raise does not count.
    sweepJack(c, clock, 20, 60, peakSpread: 110);
    expect(c.reps, 2);

    // Full arm raise with feet kept together (42px < 87px) must NOT count.
    sweepJack(c, clock, 20, 165, peakSpread: 42);
    expect(c.reps, 2);
    expect(c.feedback, contains('Jump your feet wide'));

    // Upper body only (no ankles/knees visible) must NOT count.
    sweepJack(c, clock, 20, 165, peakSpread: null);
    expect(c.reps, 2);
    expect(c.feedback, contains('legs and feet'));
  });

  test('both arms curling together count once', () {
    final clock = FakeClock();
    final c = start(bicepCurl, clock, both: true);
    sweep(c, clock, 160, 45, both: true);
    sweep(c, clock, 160, 45, both: true);
    expect(c.reps, 2);
  });

  test('alternating high knees count each leg', () {
    final clock = FakeClock();
    final c = start(highKnees, clock, both: true);
    for (var rep = 0; rep < 6; rep++) {
      final leftMoves = rep.isEven;
      for (var i = 0; i <= 10; i++) {
        final t = i <= 5 ? i / 5 : (10 - i) / 5;
        final a = 170 - 80 * t;
        c.update(pose(highKnees,
            left: leftMoves ? a : 170, right: leftMoves ? 170 : a));
        clock.tick(50);
      }
    }
    expect(c.reps, 6);
  });

  test('push-ups only count with the body horizontal', () {
    final clock = FakeClock();
    final standing = start(pushUp, clock);
    // Standing up: the shoulder->hip line is vertical in this synthetic
    // pose, so bending the elbows must not count.
    for (var i = 0; i < 3; i++) {
      for (final a in <double>[160, 130, 100, 80, 100, 130, 160]) {
        standing.update({
          ...pose(pushUp, left: a),
          'left_hip': {'x': 300.0, 'y': 700.0, 'visibility': 0.95},
        });
        clock.tick(120);
      }
    }
    expect(standing.reps, 0);
    expect(standing.feedback, 'Get into push-up position');

    // Same movement lying down counts (no hip/ankle visible = no gate).
    final floor = start(pushUp, clock, horizontal: true);
    sweep(floor, clock, 165, 85, horizontal: true);
    expect(floor.reps, 1);
  });

  test('plank hold time only runs while aligned', () {
    final clock = FakeClock();
    final c = RepCounter(plank, clock: clock.call);
    for (var i = 0; i < 60; i++) {
      c.update(pose(plank, left: 176, horizontal: true));
      clock.tick(100);
    }
    expect(c.holdSeconds, inInclusiveRange(5, 6));
    for (var i = 0; i < 30; i++) {
      c.update(pose(plank, left: 130, horizontal: true)); // hips off line
      clock.tick(100);
    }
    expect(c.stage, 'break');
    expect(c.holdSeconds, inInclusiveRange(5, 7));
  });
}
