import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../pose_view.dart';

/// Draws the detected skeleton over the live camera image.
///
/// The painter must be laid out over exactly the same box as the camera
/// preview (the workout screen stacks both inside one sized box), so a
/// normalised joint maps straight onto the image. [mirror] must match how
/// the preview is shown: true when the user sees a mirror-like view.
class SkeletonPainter extends CustomPainter {
  final PoseView pose;
  final bool mirror;

  /// Start, vertex and end joint of the measured angle, highlighted in lime.
  final List<String>? chain;
  final double? angle;

  /// Region of the canvas actually on screen (the preview is cover-cropped);
  /// the angle label is kept inside it. Defaults to the whole canvas.
  final Rect? visible;

  SkeletonPainter({
    required this.pose,
    required this.mirror,
    this.chain,
    this.angle,
    this.visible,
  });

  Offset _map(Offset p, Size size) =>
      Offset((mirror ? 1 - p.dx : p.dx) * size.width, p.dy * size.height);

  Size _size = Size.zero;

  static final Paint _shadowPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.35)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  static final Paint _bonePaint = Paint()
    ..color = Colors.white.withValues(alpha: 0.85)
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  static final Paint _activePaint = Paint()
    ..color = AppColors.lime
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  static final Paint _dotFillPaint = Paint()..color = Colors.white;
  static final Paint _dotRingPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.45)
    ..style = PaintingStyle.stroke;

  static final Paint _limeFillPaint = Paint()..color = AppColors.lime;
  static final Paint _limeArcFillPaint = Paint()
    ..color = AppColors.lime.withValues(alpha: 0.22);
  static final Paint _limeArcStrokePaint = Paint()
    ..color = AppColors.lime
    ..style = PaintingStyle.stroke;
  static final Paint _onLimeFillPaint = Paint()..color = AppColors.onLime;

  @override
  void paint(Canvas canvas, Size size) {
    _size = size;
    if (pose.isEmpty) return;
    final pts = <String, Offset>{
      for (final e in pose.points.entries) e.key: _map(e.value, size),
    };
    final scale = size.shortestSide / 360;
    final c = chain;
    final String? c0 = c != null && c.isNotEmpty ? c[0] : null;
    final String? c1 = c != null && c.length > 1 ? c[1] : null;
    final String? c2 = c != null && c.length > 2 ? c[2] : null;

    bool inChainList(String n) => n == c0 || n == c1 || n == c2;
    bool inChain(String a, String b) => inChainList(a) && inChainList(b);

    final shadow = _shadowPaint..strokeWidth = 7 * scale;
    final bone = _bonePaint..strokeWidth = 3.5 * scale;
    final active = _activePaint..strokeWidth = 6 * scale;

    // Bones: dark halo first so they read on any background.
    for (final (a, b) in kPoseBones) {
      final p1 = pts[a], p2 = pts[b];
      if (p1 == null || p2 == null) continue;
      canvas.drawLine(p1, p2, shadow);
    }
    for (final (a, b) in kPoseBones) {
      final p1 = pts[a], p2 = pts[b];
      if (p1 == null || p2 == null) continue;
      canvas.drawLine(p1, p2, inChain(a, b) ? active : bone);
    }

    // Head ring sized from the shoulders.
    final nose = pts['nose'];
    final ls = pts['left_shoulder'], rs = pts['right_shoulder'];
    if (nose != null && ls != null && rs != null) {
      final r = math.max(10 * scale, (ls - rs).distance * 0.32);
      canvas.drawCircle(nose, r, shadow..strokeWidth = 6 * scale);
      canvas.drawCircle(nose, r, bone..strokeWidth = 3 * scale);
    }

    // Joints.
    final dotFill = _dotFillPaint;
    final dotRing = _dotRingPaint..strokeWidth = 2 * scale;
    for (final name in _jointNames) {
      final p = pts[name];
      if (p == null || inChainList(name)) continue;
      canvas.drawCircle(p, 4 * scale, dotFill);
      canvas.drawCircle(p, 4 * scale, dotRing);
    }

    // Measured joint chain: lime joints, angle arc and readout.
    if (c0 != null && c1 != null && c2 != null) {
      final a = pts[c0], v = pts[c1], e = pts[c2];
      if (a != null) canvas.drawCircle(a, 6 * scale, _limeFillPaint);
      if (e != null) canvas.drawCircle(e, 6 * scale, _limeFillPaint);
      if (a != null && v != null && e != null) {
        _drawAngle(canvas, a, v, e, scale);
      }
    }
  }

  void _drawAngle(Canvas canvas, Offset a, Offset v, Offset e, double scale) {
    final arc = arcBetween(a, v, e);
    final r = 30 * scale;
    if (arc != null) {
      final (start, sweep) = arc;
      final rect = Rect.fromCircle(center: v, radius: r);
      canvas.drawArc(rect, start, sweep, true, _limeArcFillPaint);
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        _limeArcStrokePaint..strokeWidth = 2.5 * scale,
      );
    }
    canvas.drawCircle(v, 9 * scale, _limeFillPaint);
    canvas.drawCircle(v, 4 * scale, _onLimeFillPaint);

    final deg = angle;
    if (deg == null) return;
    paintAngleLabel(
      canvas,
      a: a,
      v: v,
      e: e,
      degrees: deg,
      bounds: visible ?? Offset.zero & _size,
      gap: r + 6 * scale,
      fontSize: 14 * scale,
      fill: AppColors.lime,
      textColor: AppColors.onLime,
    );
  }

  static const _jointNames = [
    'left_shoulder', 'right_shoulder', 'left_elbow', 'right_elbow',
    'left_wrist', 'right_wrist', 'left_hip', 'right_hip', 'left_knee',
    'right_knee', 'left_ankle', 'right_ankle',
  ];

  static bool _sameChain(List<String>? a, List<String>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool shouldRepaint(covariant SkeletonPainter old) =>
      !identical(old.pose, pose) ||
      old.mirror != mirror ||
      old.angle != angle ||
      old.visible != visible ||
      !_sameChain(old.chain, chain);
}
