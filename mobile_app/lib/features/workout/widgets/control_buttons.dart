import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ui_kit.dart';
import '../../../ml/models/exercise_spec.dart';
import '../../../ml/rep_counter.dart';
import '../workout_state_machine.dart';
import 'hud_overlay.dart';

/// Bottom controls: play/pause, reset, Finish set, and motion capture toggle.
/// Sized for thumbs (min 56 px) and synced with [WorkoutStateMachine].
class WorkoutBottomBar extends StatelessWidget {
  final RepCounter counter;
  final WorkoutStateMachine stateMachine;
  final ValueListenable<int> repsListenable;
  final VoidCallback onReset;
  final VoidCallback onFinishSet;
  final bool mocapVisible;
  final VoidCallback onToggleMocap;

  const WorkoutBottomBar({
    super.key,
    required this.counter,
    required this.stateMachine,
    required this.repsListenable,
    required this.onReset,
    required this.onFinishSet,
    required this.mocapVisible,
    required this.onToggleMocap,
  });

  @override
  Widget build(BuildContext context) {
    final unit = counter.spec.isHoldBased ? 's' : '';
    return Row(
      children: [
        ValueListenableBuilder<WorkoutState>(
          valueListenable: stateMachine.stateNotifier,
          builder: (context, state, _) {
            final isPlaying = state == WorkoutState.playing;
            return GlassIconButton(
              icon: isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              tooltip: isPlaying ? 'Pause workout' : 'Resume workout',
              active: state == WorkoutState.paused,
              onPressed: state == WorkoutState.completed
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      stateMachine.togglePlayPause();
                    },
            );
          },
        ),
        const SizedBox(width: 8),
        ValueListenableBuilder<int>(
          valueListenable: repsListenable,
          builder: (context, reps, _) => GlassIconButton(
            icon: Icons.restart_alt_rounded,
            tooltip: 'Reset set',
            onPressed: reps > 0 ? onReset : null,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 56,
            child: ElevatedButton(
              onPressed: () {
                HapticFeedback.mediumImpact();
                onFinishSet();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.lime,
                foregroundColor: AppColors.onLime,
                shape: const StadiumBorder(),
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.flag_rounded, size: 20),
                    const SizedBox(width: 8),
                    const Text(
                      'Finish set',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    ValueListenableBuilder<int>(
                      valueListenable: repsListenable,
                      builder: (context, reps, _) {
                        if (reps <= 0) return const SizedBox.shrink();
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.onLime.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$reps$unit',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        GlassIconButton(
          icon: Icons.view_in_ar_rounded,
          tooltip: mocapVisible ? 'Hide motion capture' : 'Show motion capture',
          active: mocapVisible,
          onPressed: onToggleMocap,
        ),
      ],
    );
  }
}

/// Bottom sheet to switch exercise, grouped by category.
Future<void> showExercisePicker(
  BuildContext context, {
  required Map<String, ExerciseSpec> exercises,
  required String selectedKey,
  required bool hasProgress,
  required ValueChanged<String> onSelected,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      final byCategory = <ExerciseCategory, List<MapEntry<String, ExerciseSpec>>>{};
      for (final e in exercises.entries) {
        byCategory.putIfAbsent(e.value.category, () => []).add(e);
      }
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        maxChildSize: 0.9,
        builder: (ctx, scroll) => Container(
          decoration: const BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Switch exercise',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (hasProgress)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'Your current progress will be saved automatically before switching.',
                    style: TextStyle(
                      color: AppColors.warning,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              for (final cat in byCategory.keys) ...[
                const SizedBox(height: 16),
                Text(
                  cat.label.toUpperCase(),
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                for (final e in byCategory[cat]!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      radius: AppRadii.tile,
                      color: e.key == selectedKey
                          ? AppColors.limeTint(0.12)
                          : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        if (e.key != selectedKey) onSelected(e.key);
                      },
                      child: Row(
                        children: [
                          IconBadge(
                            icon: e.value.category.icon,
                            size: 40,
                            filled: e.key == selectedKey,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.value.name,
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  e.value.targetMuscle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (e.key == selectedKey)
                            const Icon(Icons.check_circle_rounded,
                                color: AppColors.lime),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
