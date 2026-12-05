import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ui_kit.dart';
import '../../../core/storage/local_database.dart';
import '../../../services/api_service.dart';

/// Modal dialog presented after finishing an exercise set.
/// Displays AI Form Diagnosis, Rep breakdown, and saves to history.
class WorkoutSummaryDialog extends StatelessWidget {
  final String exerciseName;
  final int totalReps;
  final int goodReps;
  final int partialReps;
  final int durationSeconds;
  final double formScore;
  final double caloriesBurned;
  final VoidCallback onSaved;

  const WorkoutSummaryDialog({
    Key? key,
    required this.exerciseName,
    required this.totalReps,
    required this.goodReps,
    required this.partialReps,
    required this.durationSeconds,
    required this.formScore,
    required this.caloriesBurned,
    required this.onSaved,
  }) : super(key: key);

  Color _getScoreColor() {
    if (formScore >= 85) return AppColors.lime;
    if (formScore >= 70) return AppColors.textPrimary;
    return AppColors.warning;
  }

  String _getDiagnosisFeedback() {
    if (totalReps == 0 && durationSeconds < 5) {
      return 'Set was too short to generate a full biomechanical evaluation.';
    }
    if (formScore >= 90) {
      return 'Outstanding form! Clean joint angles and consistent tempo across the entire set.';
    } else if (formScore >= 75) {
      return 'Solid execution! Minor deviations detected near the end of the set due to fatigue. Focus on full lockout.';
    } else {
      return 'Noticeable form breakdowns and partial reps. Reduce tempo or take longer rest periods to prevent injury.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final scoreColor = _getScoreColor();
    final minutes = durationSeconds ~/ 60;
    final seconds = durationSeconds % 60;
    final durationStr = '${minutes}m ${seconds}s';

    return Dialog(
      backgroundColor: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Set Complete',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Flexible(child: AppPill(label: exerciseName)),
                ],
              ),
              const SizedBox(height: 20),

              // Form score ring
              ProgressRing(
                value: (formScore / 100).clamp(0.0, 1.0),
                size: 132,
                stroke: 11,
                color: scoreColor,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${formScore.toInt()}%',
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        color: AppColors.textPrimary,
                        letterSpacing: -1,
                      ),
                    ),
                    const Text(
                      'Form Score',
                      style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Stat Grid
              Row(
                children: [
                  Expanded(
                    child: _statCard('Total Reps', '$totalReps', Icons.fitness_center),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _statCard('Clean Reps', '$goodReps', Icons.check_circle,
                        iconColor: AppColors.lime),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _statCard('Duration', durationStr, Icons.timer),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _statCard(
                      'Calories',
                      '${caloriesBurned.toStringAsFixed(1)} kcal',
                      Icons.local_fire_department,
                      iconColor: AppColors.lime,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // AI Biomechanical Diagnosis
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.limeTint(0.07),
                  borderRadius: BorderRadius.circular(AppRadii.tile),
                  border: Border.all(color: AppColors.limeTint(0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.auto_awesome, color: AppColors.lime, size: 16),
                        SizedBox(width: 6),
                        Text(
                          'AI Biomechanical Diagnosis',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppColors.lime,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _getDiagnosisFeedback(),
                      style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Discard'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () async {
                        final session = WorkoutSession(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          exerciseName: exerciseName,
                          totalReps: totalReps,
                          goodReps: goodReps,
                          partialReps: partialReps,
                          durationSeconds: durationSeconds,
                          formScore: formScore,
                          caloriesBurned: caloriesBurned,
                          timestamp: DateTime.now(),
                          summaryFeedback: _getDiagnosisFeedback(),
                        );
                        await LocalDatabase.instance.saveSession(session);
                        onSaved();
                        if (!context.mounted) return;

                        // The app-level messenger outlives this dialog, so it can
                        // still report the server sync result after we close.
                        final messenger = ScaffoldMessenger.of(context);
                        Navigator.of(context).pop();
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Workout saved to History!'),
                            backgroundColor: AppColors.surface,
                          ),
                        );

                        // Upload in the background so the AI Coach can see
                        // camera workouts too. The local save above already
                        // succeeded, so a failure here only gets a notice.
                        try {
                          await ApiService.instance.logWorkout(
                            exerciseName: exerciseName,
                            totalReps: totalReps,
                            durationSeconds: durationSeconds,
                            caloriesBurned: caloriesBurned,
                          );
                        } on ApiException catch (e) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                'Saved on this phone only. AI Coach sync failed: ${e.message}',
                              ),
                              backgroundColor: AppColors.surface,
                            ),
                          );
                        }
                      },
                      child: const Text(
                        'Save Set',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon, {Color? iconColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppRadii.small),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: iconColor ?? AppColors.lime),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
