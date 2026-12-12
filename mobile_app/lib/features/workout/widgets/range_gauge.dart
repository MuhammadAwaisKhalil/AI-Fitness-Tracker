import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../ml/rep_counter.dart';

/// How far through the movement the user is, derived from the measured
/// joint angle and the exercise's thresholds.
class MotionRange {
  /// 0 = start position, 1 = full depth (or perfect alignment for holds).
  final double progress;

  /// Where a partial rep starts counting (0..1).
  final double partialAt;
  final bool isHold;

  const MotionRange(this.progress, this.partialAt, this.isHold);

  static MotionRange? of(RepCounter c) {
    final a = c.angle;
    if (a == null) return null;
    final s = c.spec;
    if (s.isHoldBased) {
      // 1 when the body line matches the target, 0 when 30 degrees off.
      const tolerance = 30.0;
      final p = 1 - ((s.extended - a).abs() / tolerance);
      final partial = 1 - ((s.extended - s.partial).abs() / tolerance);
      return MotionRange(p.clamp(0.0, 1.0), partial.clamp(0.0, 1.0), true);
    }
    final span = s.extended - s.flexed;
    if (span.abs() < 1) return null;
    return MotionRange(
      ((s.extended - a) / span).clamp(0.0, 1.0),
      ((s.extended - s.partial) / span).clamp(0.0, 1.0),
      false,
    );
  }

  Color get color {
    if (progress >= 0.97) return AppColors.lime;
    if (progress >= partialAt) return AppColors.warning;
    return Colors.white;
  }
}

/// Bar showing the current range of motion with the partial and full-depth
/// zones marked. Vertical fills bottom-up; horizontal fills left to right.
class RangeGauge extends StatelessWidget {
  final RepCounter counter;
  final Axis direction;
  final double thickness;

  const RangeGauge({
    super.key,
    required this.counter,
    this.direction = Axis.vertical,
    this.thickness = 12,
  });

  @override
  Widget build(BuildContext context) {
    final range = MotionRange.of(counter);
    final vertical = direction == Axis.vertical;
    final label = counter.spec.isHoldBased ? 'ALIGN' : 'DEPTH';

    final bar = LayoutBuilder(builder: (context, box) {
      final length = vertical ? box.maxHeight : box.maxWidth;
      final p = range?.progress ?? 0;
      final partialAt = range?.partialAt ?? 0.7;
      Widget zone(double from, double to, Color color) {
        final start = length * from, size = length * (to - from);
        return Positioned(
          left: vertical ? 0 : start,
          right: vertical ? 0 : null,
          bottom: vertical ? start : 0,
          top: vertical ? null : 0,
          width: vertical ? null : size,
          height: vertical ? size : null,
          child: ColoredBox(color: color),
        );
      }

      return ClipRRect(
        borderRadius: BorderRadius.circular(thickness / 2),
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(color: Colors.white.withValues(alpha: 0.12)),
            ),
            zone(partialAt, 0.97, AppColors.warning.withValues(alpha: 0.18)),
            zone(0.97, 1, AppColors.lime.withValues(alpha: 0.35)),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 90),
              left: 0,
              bottom: 0,
              right: vertical ? 0 : null,
              top: vertical ? null : 0,
              width: vertical ? null : length * p,
              height: vertical ? length * p : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                decoration: BoxDecoration(
                  color: range?.color ?? Colors.white24,
                  borderRadius: BorderRadius.circular(thickness / 2),
                ),
              ),
            ),
          ],
        ),
      );
    });

    final labelText = Text(
      label,
      style: const TextStyle(
        color: Colors.white60,
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1,
      ),
    );

    return Semantics(
      label: '${counter.spec.isHoldBased ? 'Alignment' : 'Range of motion'} '
          '${((range?.progress ?? 0) * 100).round()} percent',
      excludeSemantics: true,
      child: vertical
          ? Column(
              children: [
                Expanded(child: SizedBox(width: thickness, child: bar)),
                const SizedBox(height: 6),
                labelText,
              ],
            )
          : Row(
              children: [
                labelText,
                const SizedBox(width: 8),
                Expanded(child: SizedBox(height: thickness, child: bar)),
              ],
            ),
    );
  }
}
