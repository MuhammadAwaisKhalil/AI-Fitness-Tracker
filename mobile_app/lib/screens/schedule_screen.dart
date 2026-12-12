import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/storage/plan_store.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/ui_kit.dart';
import '../services/api_service.dart';

/// Structured workout schedule generator screen wired to `POST /coach/schedule/generate`.
class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  static const List<String> _timeSlots = ['Morning', 'Afternoon', 'Evening'];
  static const List<String> _intensityLevels = [
    'Beginner',
    'Intermediate',
    'Advanced',
  ];

  String _selectedTimeSlot = _timeSlots.first;
  String _selectedIntensity = _intensityLevels[1];
  bool _equipmentAvailable = true;
  final _medicalCtrl = TextEditingController();

  bool _isLoading = false;
  WorkoutScheduleResult? _scheduleResult;
  final _scrollCtrl = ScrollController();
  final _resultKey = GlobalKey();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _medicalCtrl.dispose();
    super.dispose();
  }

  Future<void> _generateSchedule() async {
    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);

    try {
      final result = await ApiService.instance.generateSchedule(
        timeSlot: _selectedTimeSlot,
        intensityLevel: _selectedIntensity,
        equipment: _equipmentAvailable,
        medicalDisability: _medicalCtrl.text,
      );

      // Save even if the screen closed, so the week view shows the plan.
      PlanStore.instance.saveGenerated(result);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _scheduleResult = result;
      });
      // Bring the new plan into view once it has been laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _resultKey.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
          );
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  static const Map<String, IconData> _slotIcons = {
    'Morning': Icons.wb_twilight_rounded,
    'Afternoon': Icons.wb_sunny_rounded,
    'Evening': Icons.nightlight_round,
  };

  static const Map<String, IconData> _intensityIcons = {
    'Beginner': Icons.signal_cellular_alt_1_bar_rounded,
    'Intermediate': Icons.signal_cellular_alt_2_bar_rounded,
    'Advanced': Icons.signal_cellular_alt_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Workout Plan')),
      body: ListView(
        controller: _scrollCtrl,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 80),
        children: [
          const Text(
            'Tell the coach how you want to train and get a plan built '
            'around you.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _FieldLabel('Time slot'),
                _OptionRow(
                  options: _timeSlots,
                  icons: _slotIcons,
                  selected: _selectedTimeSlot,
                  enabled: !_isLoading,
                  onSelected: (v) => setState(() => _selectedTimeSlot = v),
                ),
                const SizedBox(height: 18),
                const _FieldLabel('Intensity'),
                _OptionRow(
                  options: _intensityLevels,
                  icons: _intensityIcons,
                  selected: _selectedIntensity,
                  enabled: !_isLoading,
                  onSelected: (v) => setState(() => _selectedIntensity = v),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(AppRadii.tile),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.fitness_center_rounded,
                          color: AppColors.lime, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Equipment available',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              _equipmentAvailable
                                  ? 'Include dumbbell / gym movements'
                                  : 'Bodyweight only',
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _equipmentAvailable,
                        onChanged: _isLoading
                            ? null
                            : (val) =>
                                setState(() => _equipmentAvailable = val),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _medicalCtrl,
                  enabled: !_isLoading,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Injuries or pain (optional)',
                    hintText: 'e.g. mild knee soreness',
                    prefixIcon: Icon(Icons.health_and_safety_outlined),
                  ),
                ),
                const SizedBox(height: 18),
                PrimaryButton(
                  label: _isLoading ? 'Building your plan...' : 'Generate Plan',
                  leadingIcon: Icons.auto_awesome_rounded,
                  isLoading: _isLoading,
                  onPressed: _generateSchedule,
                ),
              ],
            ),
          ),
          if (_scheduleResult != null) ...[
            const SizedBox(height: 26),
            _PlanHeader(key: _resultKey, result: _scheduleResult!),
            const SizedBox(height: 14),
            if (_scheduleResult!.exercises.isEmpty)
              AppCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const IconBadge(
                      icon: Icons.health_and_safety_rounded,
                      color: AppColors.warning,
                      size: 40,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'No exercises prescribed due to reported acute pain or '
                        'medical restrictions. Please rest or consult a physician.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              ...List.generate(
                _scheduleResult!.exercises.length,
                (i) => _ExerciseScheduleCard(
                  index: i + 1,
                  exercise: _scheduleResult!.exercises[i],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Row of equal-width selectable pills (single choice).
class _OptionRow extends StatelessWidget {
  final List<String> options;
  final Map<String, IconData> icons;
  final String selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  const _OptionRow({
    required this.options,
    required this.icons,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: enabled ? () => onSelected(options[i]) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: options[i] == selected
                      ? AppColors.lime
                      : AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(AppRadii.tile),
                  border: Border.all(
                    color: options[i] == selected
                        ? AppColors.lime
                        : AppColors.border,
                  ),
                ),
                child: Column(
                  children: [
                    Icon(
                      icons[options[i]],
                      size: 20,
                      color: options[i] == selected
                          ? AppColors.onLime
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      child: Text(
                        options[i],
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: options[i] == selected
                              ? AppColors.onLime
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PlanHeader extends StatelessWidget {
  final WorkoutScheduleResult result;
  const _PlanHeader({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      highlight: true,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          const IconBadge(icon: Icons.event_available_rounded, filled: true),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Your Plan',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${result.scheduledDate}  •  ${result.timeSlot}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AppPill(label: result.intensityLevel),
                    AppPill(
                      label: result.equipmentAvailable
                          ? 'Equipment'
                          : 'Bodyweight',
                    ),
                    AppPill(
                      label: '${result.exercises.length} exercises',
                    ),
                    if (result.syncedToCalendar)
                      const AppPill(
                        icon: Icons.check_rounded,
                        label: 'Synced',
                        filled: true,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExerciseScheduleCard extends StatelessWidget {
  final int index;
  final ScheduledExercise exercise;

  const _ExerciseScheduleCard({required this.index, required this.exercise});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        radius: AppRadii.tile + 2,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.limeTint(),
                shape: BoxShape.circle,
              ),
              child: Text(
                '$index',
                style: const TextStyle(
                  color: AppColors.lime,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exercise.exerciseName,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${exercise.sets} sets  ×  ${exercise.reps} reps',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            AppPill(
              icon: Icons.timer_outlined,
              label: exercise.estimatedDuration,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
