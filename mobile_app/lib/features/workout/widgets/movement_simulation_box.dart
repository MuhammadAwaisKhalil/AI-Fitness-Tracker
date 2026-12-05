import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../ml/rep_counter.dart';
import '../pose_view.dart';
import 'range_gauge.dart';

/// Motion-capture panel: the user's detected pose redrawn as a clean
/// skeleton on a dark stage, framed and zoomed smoothly so it stays centred
/// while they move.
///
/// Only joints the camera actually sees are drawn; nothing is invented. The
/// measured limb is highlighted with its live angle, and a gauge shows how
/// far through the movement the user is.
class MocapView extends StatefulWidget {
  final PoseView pose;
  final RepCounter counter;

  /// Draw like a mirror (matches the camera view setting).
  final bool mirror;
  final bool expanded;
  final VoidCallback onToggleExpand;
  final VoidCallback? onHide;

  const MocapView({
    super.key,
    required this.pose,
    required this.counter,
    required this.mirror,
    required this.expanded,
    required this.onToggleExpand,
    this.onHide,
  });

  @override
  State<MocapView> createState() => _MocapViewState();
}

class _MocapViewState extends State<MocapView> {
  // Camera framing in body units (x scaled by aspect, y as is), eased
  // towards the pose each frame so the view never jumps.
  Offset? _center;
  double? _span;

  void _updateFraming() {
    final pose = widget.pose;
    if (pose.isEmpty) return;
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    for (final p in pose.points.values) {
      final x = p.dx * pose.aspect;
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    // Head sits above the nose; feet below the ankles.
    final targetCenter = Offset((minX + maxX) / 2, (minY + maxY) / 2);
    final targetSpan = math.max(
      math.max(maxY - minY, (maxX - minX) * 1.3),
      0.35, // don't zoom right into a partial body
    );
    if (_center == null) {
      _center = targetCenter;
      _span = targetSpan;
    } else {
      _center = Offset.lerp(_center, targetCenter, 0.2);
      _span = _span! + (targetSpan - _span!) * 0.12;
    }
  }

  @override
  Widget build(BuildContext context) {
    _updateFraming();
    final counter = widget.counter;
    final expanded = widget.expanded;
    final hasPose = !widget.pose.isEmpty;
    final chain = counter.trackedChain;
    final jointLabel = counter.side == null
        ? 'Searching...'
        : '${counter.side![0].toUpperCase()}${counter.side!.substring(1)} '
            '${counter.spec.joints[1]}';

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(expanded ? 26 : 20),
        border: Border.all(
          color: AppColors.lime.withValues(alpha: hasPose ? 0.45 : 0.15),
        ),
        gradient: const RadialGradient(
          center: Alignment(0, -0.2),
          radius: 1.1,
          colors: [Color(0xFF1B2210), Color(0xF20A0B0D)],
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(expanded ? 25 : 19),
        child: Column(
          children: [
            _Header(
              expanded: expanded,
              live: hasPose,
              onToggleExpand: widget.onToggleExpand,
              onHide: widget.onHide,
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _MocapPainter(
                          pose: widget.pose,
                          mirror: widget.mirror,
                          chain: chain,
                          angle: counter.angle,
                          center: _center,
                          span: _span,
                          expanded: expanded,
                        ),
                      ),
                    ),
                  ),
                  if (!hasPose)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'Step into view',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                  12, 2, 12, expanded ? 16 : 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          jointLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: expanded ? 13 : 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        counter.angle == null
                            ? '--'
                            : '${counter.angle!.round()}°',
                        style: TextStyle(
                          color: AppColors.lime,
                          fontSize: expanded ? 18 : 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: expanded ? 10 : 6),
                  SizedBox(
                    height: expanded ? 16 : 13,
                    child: RangeGauge(
                      counter: counter,
                      direction: Axis.horizontal,
                      thickness: expanded ? 10 : 6,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final bool expanded;
  final bool live;
  final VoidCallback onToggleExpand;
  final VoidCallback? onHide;

  const _Header({
    required this.expanded,
    required this.live,
    required this.onToggleExpand,
    this.onHide,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(12, expanded ? 10 : 6, 4, 0),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: live ? AppColors.lime : AppColors.danger,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              expanded ? 'MOTION CAPTURE' : 'MOCAP',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: expanded ? 13 : 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.1,
              ),
            ),
          ),
          _HeaderButton(
            icon: expanded
                ? Icons.close_fullscreen_rounded
                : Icons.open_in_full_rounded,
            tooltip: expanded ? 'Shrink motion capture' : 'Expand motion capture',
            onTap: onToggleExpand,
            size: expanded ? 22 : 16,
          ),
          if (onHide != null && !expanded)
            _HeaderButton(
              icon: Icons.close_rounded,
              tooltip: 'Hide motion capture',
              onTap: onHide!,
              size: 16,
            ),
        ],
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  const _HeaderButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 20,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: size, color: Colors.white70),
        ),
      ),
    );
  }
}

class _MocapPainter extends CustomPainter {
  final PoseView pose;
  final bool mirror;
  final List<String>? chain;
  final double? angle;
  final Offset? center;
  final double? span;
  final bool expanded;

  _MocapPainter({
    required this.pose,
    required this.mirror,
    required this.chain,
    required this.angle,
    required this.center,
    required this.span,
    required this.expanded,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _paintGrid(canvas, size);
    final c = center, s = span;
    if (pose.isEmpty || c == null || s == null) return;

    final scale = size.height * 0.8 / s;
    final mid = size.center(Offset.zero);
    Offset map(Offset p) {
      final dx = (p.dx * pose.aspect - c.dx) * scale;
      final dy = (p.dy - c.dy) * scale;
      return mid + Offset(mirror ? -dx : dx, dy);
    }

    final pts = {for (final e in pose.points.entries) e.key: map(e.value)};
    final unit = size.shortestSide / 200;
    final chainSet = chain?.toSet() ?? const <String>{};
    final nearSide = chain?.first.split('_').first;

    // Floor shadow under the feet, when the feet are visible.
    final feet = [
      'left_ankle', 'right_ankle', 'left_foot_index', 'right_foot_index',
    ].map((n) => pts[n]).whereType<Offset>().toList();
    if (feet.isNotEmpty) {
      final floorY = feet.map((p) => p.dy).reduce(math.max) + 4 * unit;
      final xs = feet.map((p) => p.dx);
      final fx = (xs.reduce(math.min) + xs.reduce(math.max)) / 2;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(fx, floorY),
          width: 70 * unit,
          height: 12 * unit,
        ),
        Paint()
          ..shader = RadialGradient(colors: [
            AppColors.lime.withValues(alpha: 0.28),
            AppColors.lime.withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(
              center: Offset(fx, floorY), radius: 35 * unit)),
      );
    }

    double width(double base) => base * unit * (expanded ? 1.15 : 1);

    Paint stroke(Color color, double w) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w;

    // Far-side limbs dimmer than near-side ones for a sense of depth.
    for (final (a, b) in kPoseBones) {
      final p1 = pts[a], p2 = pts[b];
      if (p1 == null || p2 == null) continue;
      final isChain = chainSet.contains(a) && chainSet.contains(b);
      if (isChain) continue; // drawn last, on top
      final far = nearSide != null &&
          !a.startsWith(nearSide) &&
          !b.startsWith(nearSide);
      canvas.drawLine(
        p1,
        p2,
        stroke(Colors.white.withValues(alpha: far ? 0.35 : 0.8), width(4)),
      );
    }

    // Head.
    final nose = pts['nose'];
    final ls = pts['left_shoulder'], rs = pts['right_shoulder'];
    if (nose != null) {
      final r = (ls != null && rs != null)
          ? math.max((ls - rs).distance * 0.34, 7 * unit)
          : 9 * unit;
      canvas.drawCircle(
          nose, r, Paint()..color = Colors.white.withValues(alpha: 0.12));
      canvas.drawCircle(nose, r,
          stroke(Colors.white.withValues(alpha: 0.8), width(2.5)));
    }

    // Measured chain with a soft glow.
    final ch = chain;
    if (ch != null && ch.length == 3) {
      final a = pts[ch[0]], v = pts[ch[1]], e = pts[ch[2]];
      final glow = stroke(AppColors.lime.withValues(alpha: 0.25), width(12));
      final line = stroke(AppColors.lime, width(5));
      for (final (p1, p2) in [(a, v), (v, e)]) {
        if (p1 == null || p2 == null) continue;
        canvas.drawLine(p1, p2, glow);
        canvas.drawLine(p1, p2, line);
      }
      if (a != null && v != null && e != null) {
        final arc = arcBetween(a, v, e);
        if (arc != null) {
          final (start, sweep) = arc;
          final rect = Rect.fromCircle(center: v, radius: 22 * unit);
          canvas.drawArc(rect, start, sweep, true,
              Paint()..color = AppColors.lime.withValues(alpha: 0.18));
          canvas.drawArc(
              rect, start, sweep, false, stroke(AppColors.lime, width(2)));
        }
      }
    }

    // Joints.
    for (final e in pts.entries) {
      if (!_jointNames.contains(e.key)) continue;
      final isVertex = ch != null && ch.length == 3 && e.key == ch[1];
      if (isVertex) {
        canvas.drawCircle(e.value, 7 * unit, Paint()..color = AppColors.lime);
        canvas.drawCircle(
            e.value, 3 * unit, Paint()..color = AppColors.onLime);
      } else {
        canvas.drawCircle(
          e.value,
          (chainSet.contains(e.key) ? 4.5 : 3) * unit,
          Paint()
            ..color = chainSet.contains(e.key)
                ? AppColors.lime
                : Colors.white.withValues(alpha: 0.9),
        );
      }
    }

    // Angle readout outside the joint in the large view.
    if (expanded && angle != null && ch != null && ch.length == 3) {
      final a = pts[ch[0]], v = pts[ch[1]], e = pts[ch[2]];
      if (a != null && v != null && e != null) {
        paintAngleLabel(
          canvas,
          a: a,
          v: v,
          e: e,
          degrees: angle!,
          bounds: Offset.zero & size,
          gap: 26 * unit,
          fontSize: 12 * unit,
          fill: AppColors.lime,
          textColor: AppColors.onLime,
        );
      }
    }
  }

  void _paintGrid(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.lime.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    final step = expanded ? 32.0 : 20.0;
    for (var x = size.width / 2 % step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = step / 2; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  static const _jointNames = {
    'left_shoulder', 'right_shoulder', 'left_elbow', 'right_elbow',
    'left_wrist', 'right_wrist', 'left_hip', 'right_hip', 'left_knee',
    'right_knee', 'left_ankle', 'right_ankle',
  };

  @override
  bool shouldRepaint(covariant _MocapPainter old) =>
      !identical(old.pose, pose) ||
      old.mirror != mirror ||
      old.angle != angle ||
      old.center != center ||
      old.span != span ||
      old.expanded != expanded ||
      old.chain?.join() != chain?.join();
}
