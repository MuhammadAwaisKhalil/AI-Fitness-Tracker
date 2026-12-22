import 'dart:math' as math;
import 'package:flutter/painting.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../../ml/pose_service.dart';

/// A smoothed pose in normalised coordinates: (0,0) is the top-left of the
/// upright, un-mirrored camera frame and (1,1) the bottom-right. Painters map
/// it onto their own canvas and decide on mirroring themselves.
class PoseView {
  final Map<String, Offset> points;

  /// Upright frame width / height (e.g. 0.75 for a 3:4 portrait frame).
  final double aspect;

  const PoseView(this.points, this.aspect);

  static const empty = PoseView({}, 0.75);

  bool get isEmpty => points.isEmpty;
  Offset? operator [](String name) => points[name];
  bool has(String name) => points.containsKey(name);
}

/// Turns noisy per-frame ML Kit joints into a steady [PoseView].
///
/// - Ignores low-confidence joints.
/// - Smooths each joint with an adaptive moving average: heavy smoothing
///   when still (kills jitter), light when moving fast (no lag).
/// - Keeps a joint for a short [hold] after it drops out, so limbs don't
///   flicker on and off between frames.
class PoseSmoother {
  final double minVisibility;
  final Duration hold;

  static const double _stationaryDeadband = 0.0025;
  static const double _stationaryAlpha = 0.35;
  static const double _leadFactor = 0.35;
  static const double _maxLead = 0.025;

  PoseSmoother({
    this.minVisibility = 0.5,
    this.hold = const Duration(milliseconds: 350),
  });

  final Map<String, _Track> _tracks = {};
  double _aspect = 0.75;

  void reset() => _tracks.clear();

  /// Sub-pixel visual smoothing directly from ML Kit's [Pose], avoiding the
  /// integer pixel truncation used in `PoseResult.joints`.
  PoseView updateFromPose(Pose pose, Size uprightSize) {
    if (uprightSize.width <= 0 || uprightSize.height <= 0) {
      return PoseView.empty;
    }
    _aspect = uprightSize.width / uprightSize.height;
    final now = DateTime.now();

    for (final entry in pose.landmarks.entries) {
      final name = PoseService.landmarkMapping[entry.key];
      if (name == null) continue;
      final lm = entry.value;
      _updatePoint(
        name,
        lm.likelihood,
        Offset(lm.x / uprightSize.width, lm.y / uprightSize.height),
        now,
      );
    }

    _tracks.removeWhere((_, t) => now.difference(t.seen) > hold);
    return PoseView(
      {for (final e in _tracks.entries) e.key: e.value.pos},
      _aspect,
    );
  }

  /// [joints] are ML Kit joints in pixels of the upright frame of size
  /// [uprightSize] (see `uprightImageSize`).
  PoseView update(Map<String, dynamic> joints, Size uprightSize) {
    if (uprightSize.width <= 0 || uprightSize.height <= 0) {
      return PoseView.empty;
    }
    _aspect = uprightSize.width / uprightSize.height;
    final now = DateTime.now();

    joints.forEach((name, raw) {
      if (raw is! Map) return;
      final vis = (raw['visibility'] as num?)?.toDouble() ?? 0;
      _updatePoint(
        name,
        vis,
        Offset(
          (raw['x'] as num).toDouble() / uprightSize.width,
          (raw['y'] as num).toDouble() / uprightSize.height,
        ),
        now,
      );
    });

    _tracks.removeWhere((_, t) => now.difference(t.seen) > hold);
    return PoseView(
      {for (final e in _tracks.entries) e.key: e.value.pos},
      _aspect,
    );
  }

  void _updatePoint(String name, double vis, Offset p, DateTime now) {
    if (vis < minVisibility) return;
    final t = _tracks[name];
    if (t == null || now.difference(t.seen) > hold) {
      _tracks[name] = _Track(p, p, now);
      return;
    }

    final delta = p - t.rawPos;
    final dist = delta.distance;
    if (dist < _stationaryDeadband) {
      t.pos = Offset.lerp(t.pos, p, _stationaryAlpha)!;
    } else {
      final a = (0.88 + dist * 6.0).clamp(0.88, 1.0);
      final base = Offset.lerp(t.pos, p, a)!;
      final leadLen = math.min(dist * _leadFactor, _maxLead);
      final lead = delta * (leadLen / dist);
      t.pos = Offset(
        (base.dx + lead.dx).clamp(0.0, 1.0),
        (base.dy + lead.dy).clamp(0.0, 1.0),
      );
    }
    t.rawPos = p;
    t.seen = now;
  }
}

class _Track {
  Offset rawPos;
  Offset pos;
  DateTime seen;
  _Track(this.rawPos, this.pos, this.seen);
}

/// Size of the frame in the orientation ML Kit reports joints in. On Android
/// the sensor delivers landscape frames that ML Kit rotates upright, so width
/// and height swap when the sensor is mounted at 90/270 degrees.
Size uprightImageSize({
  required Size rawSize,
  required int sensorOrientation,
  required bool isAndroid,
}) {
  if (isAndroid && sensorOrientation % 180 != 0) {
    return Size(rawSize.height, rawSize.width);
  }
  return rawSize;
}

/// Bones drawn by both the camera overlay and the mocap view.
const List<(String, String)> kPoseBones = [
  ('left_shoulder', 'right_shoulder'),
  ('left_hip', 'right_hip'),
  ('left_shoulder', 'left_hip'),
  ('right_shoulder', 'right_hip'),
  ('left_shoulder', 'left_elbow'),
  ('left_elbow', 'left_wrist'),
  ('right_shoulder', 'right_elbow'),
  ('right_elbow', 'right_wrist'),
  ('left_hip', 'left_knee'),
  ('left_knee', 'left_ankle'),
  ('right_hip', 'right_knee'),
  ('right_knee', 'right_ankle'),
  ('left_ankle', 'left_foot_index'),
  ('right_ankle', 'right_foot_index'),
];

/// Interior angle at [v] between [a] and [c], as start angle + sweep for
/// Canvas.drawArc (radians). Null when points coincide.
(double start, double sweep)? arcBetween(Offset a, Offset v, Offset c) {
  final d1 = a - v, d2 = c - v;
  if (d1.distance < 1e-6 || d2.distance < 1e-6) return null;
  final s = math.atan2(d1.dy, d1.dx);
  var sweep = math.atan2(d2.dy, d2.dx) - s;
  while (sweep > math.pi) {
    sweep -= 2 * math.pi;
  }
  while (sweep < -math.pi) {
    sweep += 2 * math.pi;
  }
  return (s, sweep);
}

final Map<(int, int, int), TextPainter> _angleLabelCache = {};
final Paint _angleLabelFillPaint = Paint();

/// Paints an angle readout pill outside the joint angle at [v] (away from
/// both limbs), kept fully inside [bounds].
void paintAngleLabel(
  Canvas canvas, {
  required Offset a,
  required Offset v,
  required Offset e,
  required double degrees,
  required Rect bounds,
  required double gap,
  required double fontSize,
  required Color fill,
  required Color textColor,
}) {
  final bis = (a - v) / math.max((a - v).distance, 1) +
      (e - v) / math.max((e - v).distance, 1);
  final dir =
      bis.distance < 1e-3 ? const Offset(1, 0) : -bis / bis.distance;
  final degInt = degrees.round();
  final key = (degInt, (fontSize * 10).round(), textColor.toARGB32());
  final tp = _angleLabelCache.putIfAbsent(key, () {
    if (_angleLabelCache.length > 400) _angleLabelCache.clear();
    return TextPainter(
      text: TextSpan(
        text: '$degInt°',
        style: TextStyle(
          color: textColor,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  });
  final w = tp.width + fontSize, h = tp.height + fontSize * 0.45;
  Offset fit(Offset c) => Offset(
        c.dx.clamp(bounds.left + w / 2 + 4, bounds.right - w / 2 - 4),
        c.dy.clamp(bounds.top + h / 2 + 4, bounds.bottom - h / 2 - 4),
      );
  // Preferred spot: outside the angle. If the screen edge would push it
  // back over the joint, use the inside of the angle beyond the arc.
  final reach = gap + math.max(w, h) / 2;
  final outside = v + dir * (gap + w / 2);
  final inside = v - dir * reach;
  final outFit = fit(outside), inFit = fit(inside);
  final c = (outFit - outside).distance <= (inFit - inside).distance
      ? outFit
      : inFit;
  final box = Rect.fromCenter(center: c, width: w, height: h);
  canvas.drawRRect(
    RRect.fromRectAndRadius(box, Radius.circular(h / 2)),
    _angleLabelFillPaint..color = fill,
  );
  tp.paint(canvas, box.center - Offset(tp.width / 2, tp.height / 2));
}
