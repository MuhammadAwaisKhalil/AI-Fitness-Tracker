import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Small, reusable building blocks so every screen shares one visual language.

// ── Brand ────────────────────────────────────────────────────────────────────

/// The app's logo mark: a lime rounded square with a bolt.
class BrandMark extends StatelessWidget {
  final double size;
  final bool glow;

  const BrandMark({super.key, this.size = 44, this.glow = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.lime,
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: AppColors.limeTint(0.45),
                  blurRadius: size * 0.6,
                  spreadRadius: size * 0.04,
                ),
              ]
            : null,
      ),
      child: Icon(Icons.bolt_rounded, color: AppColors.onLime, size: size * 0.62),
    );
  }
}

/// Logo mark plus the two-line "AI FITNESS / COACH" word mark.
class BrandLockup extends StatelessWidget {
  final double markSize;

  const BrandLockup({super.key, this.markSize = 40});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Hero(tag: 'app_brand_logo', child: BrandMark(size: markSize)),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RichText(
              text: const TextSpan(
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.3,
                  height: 1.05,
                ),
                children: [
                  TextSpan(
                    text: 'AI',
                    style: TextStyle(color: AppColors.textPrimary),
                  ),
                  TextSpan(
                    text: 'FITNESS',
                    style: TextStyle(color: AppColors.lime),
                  ),
                ],
              ),
            ),
            const Text(
              'COACH',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 3.2,
                height: 1.3,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ── Containers ───────────────────────────────────────────────────────────────

/// Standard rounded card. Pass [highlight] for the lime-tinted hero variant.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlight;
  final double radius;
  final Color? color;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.highlight = false,
    this.radius = AppRadii.card,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: highlight ? null : (color ?? AppColors.surface),
        gradient: highlight
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF283012),
                  AppColors.surface,
                  AppColors.surface,
                ],
                stops: const [0, 0.55, 1],
              )
            : null,
        borderRadius: borderRadius,
        border: Border.all(
          color: highlight ? AppColors.limeTint(0.28) : AppColors.border,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          splashColor: AppColors.limeTint(0.08),
          highlightColor: AppColors.limeTint(0.04),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Section title with an optional lime action link ("View all").
class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
              ),
            ),
          ),
          if (actionLabel != null)
            GestureDetector(
              onTap: onAction,
              child: Text(
                actionLabel!,
                style: const TextStyle(
                  color: AppColors.lime,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Rounded-square icon holder. Filled = solid lime, otherwise lime tint.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final double size;
  final bool filled;
  final Color? color;

  const IconBadge({
    super.key,
    required this.icon,
    this.size = 44,
    this.filled = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppColors.lime;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? accent : accent.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(
        icon,
        size: size * 0.5,
        color: filled ? AppColors.onLime : accent,
      ),
    );
  }
}

/// Small rounded label, e.g. "HOLD TIMER" or "Keep it up!".
class AppPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool filled;
  final Color? color;

  const AppPill({
    super.key,
    required this.label,
    this.icon,
    this.filled = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppColors.lime;
    final fg = filled ? AppColors.onLime : accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: filled ? accent : accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// Metric tile: lime icon, big value with a small unit, muted label.
class StatTile extends StatelessWidget {
  final IconData icon;
  final String value;
  final String? unit;
  final String label;

  const StatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.unit,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: AppRadii.tile,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        children: [
          Icon(icon, color: AppColors.lime, size: 22),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          if (unit != null)
            Text(
              unit!,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }
}

/// Circular lime progress ring with any widget in the middle.
class ProgressRing extends StatelessWidget {
  final double value; // 0..1
  final double size;
  final double stroke;
  final Color color;
  final Widget? child;

  const ProgressRing({
    super.key,
    required this.value,
    this.size = 96,
    this.stroke = 9,
    this.color = AppColors.lime,
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(progress: v, stroke: stroke, color: color),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final double stroke;
  final Color color;

  _RingPainter({
    required this.progress,
    required this.stroke,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    final track = Paint()
      ..color = AppColors.surfaceHigh
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, track);
    if (progress > 0) {
      canvas.drawArc(arcRect, -math.pi / 2, math.pi * 2 * progress, false, arc);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.stroke != stroke || old.color != color;
}

/// Pill-shaped segmented control wrapping a [TabBar] (styled by the theme).
class SegmentedTabs extends StatelessWidget implements PreferredSizeWidget {
  final TabController? controller;
  final List<Widget> tabs;
  final EdgeInsetsGeometry margin;

  const SegmentedTabs({
    super.key,
    required this.tabs,
    this.controller,
    this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 8),
  });

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.border),
      ),
      child: TabBar(controller: controller, tabs: tabs),
    );
  }
}

/// Primary call to action: full-width lime pill with optional trailing icon
/// and a built-in loading state.
class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? trailingIcon;
  final IconData? leadingIcon;
  final bool isLoading;

  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.trailingIcon,
    this.leadingIcon,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        child: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.onLime,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (leadingIcon != null) ...[
                    Icon(leadingIcon, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(label, overflow: TextOverflow.ellipsis),
                  ),
                  if (trailingIcon != null) ...[
                    const SizedBox(width: 8),
                    Icon(trailingIcon, size: 20),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Abstract decorative backdrop (concentric lime rings and a soft glow),
/// used in place of photography so the app never shows images of people.
class LimeGlowBackdrop extends StatelessWidget {
  final Alignment center;
  final double intensity;
  final bool streaks;

  const LimeGlowBackdrop({
    super.key,
    this.center = const Alignment(0.8, -0.6),
    this.intensity = 1,
    this.streaks = true,
  });

  @override
  Widget build(BuildContext context) {
    // Static decoration: its own layer so it isn't repainted with the content.
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
        size: Size.infinite,
        painter: _GlowPainter(
          center: center,
          intensity: intensity,
          streaks: streaks,
        ),
      ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  final Alignment center;
  final double intensity;
  final bool streaks;

  _GlowPainter({
    required this.center,
    required this.intensity,
    required this.streaks,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = center.alongSize(size);
    final maxR = size.longestSide * 0.75;

    final glow = Paint()
      ..shader = RadialGradient(
        colors: [
          AppColors.lime.withValues(alpha: 0.22 * intensity),
          AppColors.lime.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: maxR * 0.6));
    canvas.drawCircle(c, maxR * 0.6, glow);

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 1; i <= 6; i++) {
      ring.color = AppColors.lime.withValues(alpha: (0.16 - i * 0.022) * intensity);
      canvas.drawCircle(c, maxR * 0.11 * i, ring);
    }

    if (!streaks) return;

    // A few diagonal "motion" strokes for energy.
    final streak = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    for (var i = 0; i < 3; i++) {
      streak.color = AppColors.lime.withValues(alpha: (0.35 - i * 0.1) * intensity);
      final start = c + Offset(-maxR * 0.42 + i * 18, maxR * 0.30 + i * 14);
      canvas.drawLine(start, start + Offset(maxR * 0.16, -maxR * 0.16), streak);
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.center != center ||
      old.intensity != intensity ||
      old.streaks != streaks;
}
