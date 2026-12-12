import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Small, reusable building blocks so every screen shares one visual language.

// ── Brand ────────────────────────────────────────────────────────────────────

/// The app's logo: a lime tile holding a check-mark "form line" whose ends
/// and corner are tracked joints, with an AI spark. Pure vector, no people.
///
/// With [animate] the line draws itself in, the joints pop and the spark
/// appears, for splash and loading moments.
class BrandMark extends StatelessWidget {
  final double size;
  final bool glow;
  final bool animate;

  const BrandMark({
    super.key,
    this.size = 44,
    this.glow = false,
    this.animate = false,
  });

  @override
  Widget build(BuildContext context) {
    Widget tile(double t) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFD7FF52), AppColors.lime, AppColors.limeDeep],
              stops: [0, 0.55, 1],
            ),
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
          child: CustomPaint(painter: BrandMarkPainter(progress: t)),
        );

    final mark = animate
        ? TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1100),
            curve: Curves.easeInOutCubic,
            builder: (_, t, __) => tile(t),
          )
        : tile(1);
    return Semantics(label: 'AI Fitness Coach logo', image: true, child: mark);
  }
}

/// Paints the logo glyph (without the tile) into any square. [progress]
/// 0..1 animates the drawing; 1 is the finished mark.
class BrandMarkPainter extends CustomPainter {
  final double progress;
  final Color color;

  const BrandMarkPainter({this.progress = 1, this.color = AppColors.onLime});

  static const _a = Offset(0.25, 0.50);
  static const _v = Offset(0.44, 0.69);
  static const _b = Offset(0.77, 0.33);
  static const _spark = Offset(0.30, 0.27);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    Offset at(Offset p) => Offset(p.dx * s, p.dy * s);
    double seg(double from, double to) =>
        ((progress - from) / (to - from)).clamp(0.0, 1.0);

    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.105
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Form line: a -> v, then v -> b.
    final t1 = Curves.easeOut.transform(seg(0.0, 0.35));
    final t2 = Curves.easeOut.transform(seg(0.3, 0.75));
    if (t1 > 0) {
      canvas.drawLine(at(_a), Offset.lerp(at(_a), at(_v), t1)!, line);
    }
    if (t2 > 0) {
      canvas.drawLine(at(_v), Offset.lerp(at(_v), at(_b), t2)!, line);
    }

    // Angle arc at the vertex (only where it stays legible).
    if (s >= 40 && t2 > 0) {
      final arc = Paint()
        ..color = color.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.03
        ..strokeCap = StrokeCap.round;
      final dirA = math.atan2(_a.dy - _v.dy, _a.dx - _v.dx);
      final dirB = math.atan2(_b.dy - _v.dy, _b.dx - _v.dx);
      // Inner angle between the two arms, whichever way round it runs.
      var sweep = dirA - dirB;
      if (sweep > math.pi) sweep -= math.pi * 2;
      if (sweep < -math.pi) sweep += math.pi * 2;
      canvas.drawArc(
        Rect.fromCircle(center: at(_v), radius: s * 0.2),
        dirB,
        sweep * t2,
        false,
        arc,
      );
    }

    // Joints: dark dot with a lime core, popping in as the line reaches them.
    void joint(Offset p, double t) {
      if (t <= 0) return;
      final k = Curves.easeOutBack.transform(t);
      canvas.drawCircle(at(p), s * 0.085 * k, Paint()..color = color);
      canvas.drawCircle(
        at(p),
        s * 0.034 * k,
        Paint()..color = const Color(0xFFD7FF52),
      );
    }

    joint(_a, seg(0.0, 0.2));
    joint(_v, seg(0.3, 0.5));
    joint(_b, seg(0.7, 0.9));

    // AI spark: four-point star.
    final ts = Curves.easeOutBack.transform(seg(0.75, 1.0));
    if (ts > 0) {
      final c = at(_spark);
      final r = s * 0.11 * ts;
      final w = r * 0.32;
      final star = Path()
        ..moveTo(c.dx, c.dy - r)
        ..quadraticBezierTo(c.dx + w * 0.35, c.dy - w * 0.35, c.dx + r, c.dy)
        ..quadraticBezierTo(c.dx + w * 0.35, c.dy + w * 0.35, c.dx, c.dy + r)
        ..quadraticBezierTo(c.dx - w * 0.35, c.dy + w * 0.35, c.dx - r, c.dy)
        ..quadraticBezierTo(c.dx - w * 0.35, c.dy - w * 0.35, c.dx, c.dy - r)
        ..close();
      canvas.drawPath(star, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(BrandMarkPainter old) =>
      old.progress != progress || old.color != color;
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
    final card = DecoratedBox(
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
    return onTap == null ? card : PressScale(child: card);
  }
}

/// Shrinks its child slightly while a pointer is down, for tactile taps.
/// Listens to raw pointers, so it never steals the gesture from the child.
class PressScale extends StatefulWidget {
  final Widget child;
  final double scale;

  const PressScale({super.key, required this.child, this.scale = 0.97});

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Fades and slides its child up into place once, after [delay]. Use an
/// increasing [index] on list items for a staggered entrance.
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration step;
  final Duration duration;
  final double offset;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.step = const Duration(milliseconds: 60),
    this.duration = const Duration(milliseconds: 420),
    this.offset = 18,
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _t =
      CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final delay = widget.step * widget.index.clamp(0, 12);
    if (delay == Duration.zero) {
      _c.forward();
    } else {
      _timer = Timer(delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Respect the system "remove animations" setting.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _t,
      child: AnimatedBuilder(
        animation: _t,
        builder: (_, child) => Transform.translate(
          offset: Offset(0, widget.offset * (1 - _t.value)),
          child: child,
        ),
        child: widget.child,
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
