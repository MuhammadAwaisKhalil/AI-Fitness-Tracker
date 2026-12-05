import 'package:flutter/material.dart';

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

  @override
  void dispose() {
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

      if (!mounted) return;
      setState(() {
        _scheduleResult = result;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        title: Text(
          'AI Schedule Generator',
          style: textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: theme.dividerColor),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    value: _selectedTimeSlot,
                    decoration: const InputDecoration(
                      labelText: 'Time Slot',
                      prefixIcon: Icon(Icons.schedule_rounded),
                      border: OutlineInputBorder(),
                    ),
                    items: _timeSlots
                        .map(
                          (slot) => DropdownMenuItem(
                            value: slot,
                            child: Text(slot),
                          ),
                        )
                        .toList(),
                    onChanged: _isLoading
                        ? null
                        : (val) {
                            if (val != null) {
                              setState(() => _selectedTimeSlot = val);
                            }
                          },
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: _selectedIntensity,
                    decoration: const InputDecoration(
                      labelText: 'Intensity Level',
                      prefixIcon: Icon(Icons.speed_rounded),
                      border: OutlineInputBorder(),
                    ),
                    items: _intensityLevels
                        .map(
                          (level) => DropdownMenuItem(
                            value: level,
                            child: Text(level),
                          ),
                        )
                        .toList(),
                    onChanged: _isLoading
                        ? null
                        : (val) {
                            if (val != null) {
                              setState(() => _selectedIntensity = val);
                            }
                          },
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Equipment Available',
                      style: textTheme.bodyLarge?.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                    subtitle: Text(
                      _equipmentAvailable
                          ? 'Yes — include dumbbell/gym movements'
                          : 'No — bodyweight only',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurface.withOpacity(0.65),
                      ),
                    ),
                    activeColor: colorScheme.primary,
                    value: _equipmentAvailable,
                    onChanged: _isLoading
                        ? null
                        : (val) => setState(() => _equipmentAvailable = val),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _medicalCtrl,
                    enabled: !_isLoading,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Medical Disabilities / Acute Pain (Optional)',
                      hintText: 'e.g. mild knee soreness',
                      prefixIcon: Icon(Icons.health_and_safety_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _isLoading ? null : _generateSchedule,
                    icon: _isLoading
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded),
                    label: Text(
                      _isLoading
                          ? 'Generating Workout Plan...'
                          : 'Generate Workout Schedule',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (_scheduleResult != null) ...[
            Text(
              'Generated Plan (${_scheduleResult!.timeSlot} • ${_scheduleResult!.intensityLevel})',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 10),
            if (_scheduleResult!.exercises.isEmpty)
              Card(
                color: colorScheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colorScheme.error.withOpacity(0.5)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(Icons.health_and_safety, color: colorScheme.error),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'No exercises prescribed due to reported acute pain or medical restrictions. Please rest or consult a physician.',
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              ..._scheduleResult!.exercises.map(
                (exercise) => _ExerciseScheduleCard(exercise: exercise),
              ),
          ],
        ],
      ),
    );
  }
}

class _ExerciseScheduleCard extends StatelessWidget {
  final ScheduledExercise exercise;

  const _ExerciseScheduleCard({required this.exercise});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Card(
      color: colorScheme.surface,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: colorScheme.primary.withOpacity(0.15),
              child: Icon(
                Icons.fitness_center_rounded,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exercise.exerciseName,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Sets: ${exercise.sets}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Reps: ${exercise.reps}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Duration: ${exercise.estimatedDuration}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurface.withOpacity(0.75),
                        ),
                      ),
                    ],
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

