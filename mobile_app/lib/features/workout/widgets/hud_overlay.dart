import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ui_kit.dart';
import '../../../core/utils/voice_coach.dart';
import '../../../ml/gesture_service.dart';
import '../../../ml/models/exercise_spec.dart';
import '../../../ml/rep_counter.dart';
import '../workout_state_machine.dart';

/// Pieces of the in-workout heads-up display. They sit over the live camera,
/// so every panel uses a dark translucent "glass" fill (no blur: blurring a
/// live camera feed every frame is expensive) and large, high-contrast type
/// that reads from a couple of metres away.

const _glass = Color(0xB30A0B0D);

class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? borderColor;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.radius = 20,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: _glass,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? Colors.white12),
      ),
      child: child,
    );
  }
}

/// Round 46 px translucent button used across the workout screen.
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? AppColors.lime : _glass,
        shape: CircleBorder(
          side: BorderSide(color: active ? AppColors.lime : Colors.white12),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Icon(
              icon,
              size: 22,
              color: active ? AppColors.onLime : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Top bar ─────────────────────────────────────────────────────────────────

class WorkoutTopBar extends StatelessWidget {
  final ExerciseSpec spec;
  final VoidCallback onClose;
  final VoidCallback onPickExercise;
  final VoidCallback onFocus;
  final Widget menu;

  const WorkoutTopBar({
    super.key,
    required this.spec,
    required this.onClose,
    required this.onPickExercise,
    required this.onFocus,
    required this.menu,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        GlassIconButton(
          icon: Icons.close_rounded,
          tooltip: 'End workout',
          onPressed: onClose,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Semantics(
            button: true,
            label: 'Exercise: ${spec.name}. Tap to change',
            excludeSemantics: true,
            child: Material(
              color: _glass,
              shape: const StadiumBorder(side: BorderSide(color: Colors.white12)),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onPickExercise,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                  child: Row(
                    children: [
                      IconBadge(icon: spec.category.icon, size: 34, filled: true),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              spec.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              spec.targetMuscle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.expand_more_rounded,
                          color: Colors.white70, size: 20),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ValueListenableBuilder<bool>(
          valueListenable: VoiceCoach.instance.voiceEnabled,
          builder: (context, on, _) => GlassIconButton(
            icon: on
                ? Icons.record_voice_over_rounded
                : Icons.voice_over_off_rounded,
            tooltip: on ? 'Voice feedback on' : 'Voice feedback off',
            active: on,
            onPressed: () {
              VoiceCoach.instance.setVoiceEnabled(!on);
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(
                  duration: const Duration(milliseconds: 1300),
                  content:
                      Text(on ? 'Voice feedback off' : 'Voice feedback on'),
                ));
            },
          ),
        ),
        const SizedBox(width: 8),
        menu,
      ],
    );
  }
}

// ── Rep counter & form ──────────────────────────────────────────────────────

String formatClock(int seconds) {
  final m = seconds ~/ 60, s = seconds % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

class RepPanel extends StatelessWidget {
  final RepCounter counter;

  const RepPanel({super.key, required this.counter});

  @override
  Widget build(BuildContext context) {
    final hold = counter.spec.isHoldBased;
    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Semantics(
        liveRegion: true,
        label: hold
            ? '${counter.reps} seconds held'
            : '${counter.reps} reps, ${counter.goodReps} clean',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  transitionBuilder: (child, anim) => ScaleTransition(
                    scale: Tween(begin: 1.35, end: 1.0).animate(
                      CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
                    ),
                    child: FadeTransition(opacity: anim, child: child),
                  ),
                  child: Text(
                    '${counter.reps}',
                    key: ValueKey(counter.reps),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 60,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -2,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  hold ? 'SEC' : 'REPS',
                  style: const TextStyle(
                    color: AppColors.lime,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!hold) ...[
                  _Mini(icon: Icons.check_circle_rounded,
                      text: '${counter.goodReps}', color: AppColors.lime),
                  const SizedBox(width: 10),
                  _Mini(icon: Icons.timelapse_rounded,
                      text: '${counter.partialReps}', color: AppColors.warning),
                  const SizedBox(width: 10),
                ],
                _Mini(icon: Icons.timer_outlined,
                    text: formatClock(counter.durationSeconds),
                    color: Colors.white70),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;

  const _Mini({required this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class FormRing extends StatelessWidget {
  final RepCounter counter;

  const FormRing({super.key, required this.counter});

  @override
  Widget build(BuildContext context) {
    final score = counter.formScore;
    final color = score >= 85
        ? AppColors.lime
        : score >= 70
            ? Colors.white
            : AppColors.warning;
    return GlassPanel(
      padding: const EdgeInsets.all(8),
      radius: 20,
      child: Semantics(
        label: 'Form score ${score.round()} percent',
        excludeSemantics: true,
        child: ProgressRing(
          value: score / 100,
          size: 64,
          stroke: 6,
          color: color,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${score.round()}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              const Text(
                'FORM',
                style: TextStyle(
                  color: Colors.white60,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Feedback ────────────────────────────────────────────────────────────────

enum FeedbackTone { good, info, warn, bad }

FeedbackTone feedbackTone(RepCounter c) {
  final f = c.feedback.toLowerCase();
  if (f.contains('step back') || f.contains('lost') || f.contains('sag')) {
    return FeedbackTone.bad;
  }
  if (f.contains('clean') || f.contains('solid') || f.contains('full depth') ||
      f.contains('perfect') || f.contains('great')) {
    return FeedbackTone.good;
  }
  if (f.contains('ready') || f.contains('begin') || f.contains('starting')) {
    return FeedbackTone.info;
  }
  return FeedbackTone.warn; // form tips and partial-rep cues
}

class FeedbackBanner extends StatelessWidget {
  final RepCounter counter;

  const FeedbackBanner({super.key, required this.counter});

  @override
  Widget build(BuildContext context) {
    final tone = feedbackTone(counter);
    final (Color bg, Color fg, IconData icon) = switch (tone) {
      FeedbackTone.good => (AppColors.lime, AppColors.onLime, Icons.check_circle_rounded),
      FeedbackTone.info => (const Color(0xE6FFFFFF), AppColors.onLime, Icons.flag_rounded),
      FeedbackTone.warn => (AppColors.warning, AppColors.onLime, Icons.tips_and_updates_rounded),
      FeedbackTone.bad => (AppColors.danger, Colors.white, Icons.error_rounded),
    };
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.14),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: fg, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [...previous, if (current != null) current],
                ),
                child: Text(
                  counter.feedback,
                  key: ValueKey(counter.feedback),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Setup tips shown until the user gets into the start position.
class SetupCard extends StatelessWidget {
  final ExerciseSpec spec;
  final VoidCallback onDismiss;

  const SetupCard({super.key, required this.spec, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      borderColor: AppColors.lime.withValues(alpha: 0.4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.photo_camera_front_rounded,
              color: AppColors.lime, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Get set',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  spec.setupInstruction,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  spec.visualCue,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            tooltip: 'Hide tips',
            icon: const Icon(Icons.close_rounded, color: Colors.white54),
          ),
        ],
      ),
    );
  }
}

/// Compact capsule shown in focus mode: reps and form only.
class FocusPill extends StatelessWidget {
  final RepCounter counter;
  final VoidCallback onExit;

  const FocusPill({super.key, required this.counter, required this.onExit});

  @override
  Widget build(BuildContext context) {
    final hold = counter.spec.isHoldBased;
    return Semantics(
      button: true,
      label: 'Show controls',
      child: GestureDetector(
        onTap: onExit,
        child: GlassPanel(
          radius: 999,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${counter.reps}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                hold ? 'SEC' : 'REPS',
                style: const TextStyle(
                  color: AppColors.lime,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Container(
                width: 1,
                height: 22,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: Colors.white24,
              ),
              Text(
                '${counter.formScore.round()}%',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
              const Icon(Icons.unfold_more_rounded,
                  color: Colors.white60, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Workout FSM & Gesture Hold HUD ──────────────────────────────────────────

/// High-contrast state pill (`READY` / `ACTIVE` / `PAUSED` / `COMPLETE`)
/// driven solely by [ValueListenableBuilder] so the parent never rebuilds.
class WorkoutStateBadge extends StatelessWidget {
  final ValueListenable<WorkoutState> stateListenable;

  const WorkoutStateBadge({
    super.key,
    required this.stateListenable,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WorkoutState>(
      valueListenable: stateListenable,
      builder: (context, state, _) {
        final (String label, Color color, IconData icon) = switch (state) {
          WorkoutState.ready => ('READY', AppColors.info, Icons.hourglass_top_rounded),
          WorkoutState.playing => ('ACTIVE', AppColors.lime, Icons.play_arrow_rounded),
          WorkoutState.paused => ('PAUSED', AppColors.warning, Icons.pause_rounded),
          WorkoutState.completed => ('COMPLETE', AppColors.lime, Icons.flag_rounded),
        };
        return GlassPanel(
          radius: 999,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          borderColor: color.withValues(alpha: 0.55),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Subtle border + pause notice shown when rep counting is paused.
class PausedOverlayIndicator extends StatelessWidget {
  final ValueListenable<WorkoutState> stateListenable;

  const PausedOverlayIndicator({
    super.key,
    required this.stateListenable,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WorkoutState>(
      valueListenable: stateListenable,
      builder: (context, state, _) {
        if (state != WorkoutState.paused) {
          return const SizedBox.shrink();
        }
        return IgnorePointer(
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.45),
                    width: 3,
                  ),
                ),
              ),
              Center(
                child: GlassPanel(
                  radius: 20,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  borderColor: AppColors.warning.withValues(alpha: 0.65),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.pause_circle_filled_rounded,
                          color: AppColors.warning, size: 28),
                      SizedBox(width: 12),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'WORKOUT PAUSED',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.0,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Rep counting paused • Hold 👍 to resume',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Visible only while a valid gesture is held; fills 0–100% over 2.5 seconds.
class GestureHoldProgressPill extends StatelessWidget {
  final ValueListenable<GestureHoldState> holdListenable;

  const GestureHoldProgressPill({
    super.key,
    required this.holdListenable,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GestureHoldState>(
      valueListenable: holdListenable,
      builder: (context, hold, _) {
        if (!hold.isHolding || hold.targetActionLabel == null) {
          return const SizedBox.shrink();
        }
        return IgnorePointer(
          child: GlassPanel(
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            borderColor: AppColors.lime.withValues(alpha: 0.6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.pan_tool_alt_rounded,
                            size: 16, color: AppColors.lime),
                        const SizedBox(width: 8),
                        Text(
                          hold.targetActionLabel!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${(hold.progress * 100).round()}%',
                      style: const TextStyle(
                        color: AppColors.lime,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: hold.progress.clamp(0.0, 1.0),
                    minHeight: 7,
                    color: AppColors.lime,
                    backgroundColor: Colors.white12,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Brief 1.5s confirmation pill shown when a gesture command fires.
class GestureConfirmationToast extends StatelessWidget {
  final ValueListenable<GestureHoldState> holdListenable;

  const GestureConfirmationToast({
    super.key,
    required this.holdListenable,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GestureHoldState>(
      valueListenable: holdListenable,
      builder: (context, hold, _) {
        final label = hold.lastTriggeredLabel;
        return IgnorePointer(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: label == null
                ? const SizedBox.shrink()
                : GlassPanel(
                    key: ValueKey(label),
                    radius: 999,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 10),
                    borderColor: AppColors.lime,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.check_circle_rounded,
                            size: 16, color: AppColors.lime),
                        const SizedBox(width: 8),
                        Text(
                          label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }
}
