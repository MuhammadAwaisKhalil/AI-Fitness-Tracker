import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ui_kit.dart';
import '../../../ml/form_rules.dart';
import '../../../ml/models/exercise_spec.dart';
import '../screens/workout_screen.dart';

/// Asks "Start <exercise>?" in a bottom sheet with the setup tips, and opens
/// the camera tracker only if the user confirms. Returns true when started.
///
/// [target] is an optional plan goal such as "3 x 12 reps", shown in the sheet.
Future<bool> confirmAndStartExercise(
  BuildContext context, {
  required String exerciseKey,
  String? target,
}) async {
  final spec = exercises[exerciseKey];
  if (spec == null) return false;
  HapticFeedback.selectionClick();

  final ok = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _StartExerciseSheet(spec: spec, target: target),
  );
  if (ok != true || !context.mounted) return false;

  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => WorkoutScreen(initialExerciseKey: exerciseKey),
    ),
  );
  return true;
}

class _StartExerciseSheet extends StatelessWidget {
  final ExerciseSpec spec;
  final String? target;

  const _StartExerciseSheet({required this.spec, this.target});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        20 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
          const SizedBox(height: 20),
          Row(
            children: [
              IconBadge(icon: spec.category.icon, size: 56, filled: true),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Start ${spec.name}?',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      spec.targetMuscle,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppPill(icon: spec.category.icon, label: spec.category.label),
              if (target != null)
                AppPill(icon: Icons.flag_rounded, label: 'Goal: $target'),
              if (spec.isHoldBased)
                const AppPill(icon: Icons.timer_outlined, label: 'Hold timer'),
            ],
          ),
          const SizedBox(height: 16),
          _Tip(icon: Icons.photo_camera_front_rounded, text: spec.setupInstruction),
          const SizedBox(height: 10),
          _Tip(icon: Icons.tips_and_updates_rounded, text: spec.visualCue),
          const SizedBox(height: 22),
          PrimaryButton(
            label: 'Start workout',
            leadingIcon: Icons.play_arrow_rounded,
            onPressed: () => Navigator.pop(context, true),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
              minimumSize: const Size.fromHeight(46),
            ),
            child: const Text('Not now'),
          ),
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Tip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.lime),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
