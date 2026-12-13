import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/storage/plan_store.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/ui_kit.dart';
import '../features/auth/services/auth_service.dart';
import '../features/workout/widgets/start_exercise_sheet.dart';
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
  int? _busyPlanId;
  final Set<int> _expandedPlanIds = {};
  final Set<int> _collapsedPlanIds = {};
  final _scrollCtrl = ScrollController();
  final _savedPlansKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isLoggedIn && !PlanStore.instance.hasLoadedAllPlans) {
      PlanStore.instance.refreshAllPlans();
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _medicalCtrl.dispose();
    super.dispose();
  }

  Future<void> _generateSchedule() async {
    FocusScope.of(context).unfocus();

    if (PlanStore.instance.savedPlans.length >= PlanStore.maxSavedPlans) {
      HapticFeedback.heavyImpact();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Plan limit reached (5/5)'),
          content: const Text(
            'You already have 5 saved workout plans. Please delete one of '
            'your previous plans below before generating a new one.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final result = await ApiService.instance.generateSchedule(
        timeSlot: _selectedTimeSlot,
        intensityLevel: _selectedIntensity,
        equipment: _equipmentAvailable,
        medicalDisability: _medicalCtrl.text,
      );

      PlanStore.instance.saveGenerated(result);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _expandedPlanIds.add(result.id);
        _collapsedPlanIds.remove(result.id);
      });
      // Bring Saved Plans into view once laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _savedPlansKey.currentContext;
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

  Future<void> _activatePlan(WorkoutScheduleResult plan) async {
    if (plan.isActive || _busyPlanId != null) return;
    HapticFeedback.selectionClick();
    setState(() => _busyPlanId = plan.id);
    try {
      await PlanStore.instance.activatePlan(plan.id);
      if (!mounted) return;
      setState(() {
        _expandedPlanIds.add(plan.id);
        _collapsedPlanIds.remove(plan.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Following "${plan.displayTitle}"')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _busyPlanId = null);
    }
  }

  Future<void> _deletePlan(WorkoutScheduleResult plan) async {
    if (_busyPlanId != null) return;
    HapticFeedback.selectionClick();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete plan?'),
        content: Text(
          'Remove "${plan.displayTitle}" from your saved plans?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _busyPlanId = plan.id);
    try {
      await PlanStore.instance.deletePlan(plan.id);
      if (!mounted) return;
      _expandedPlanIds.remove(plan.id);
      _collapsedPlanIds.remove(plan.id);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Plan deleted')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _busyPlanId = null);
    }
  }

  bool _isPlanExpanded(WorkoutScheduleResult plan) {
    if (_collapsedPlanIds.contains(plan.id)) return false;
    if (_expandedPlanIds.contains(plan.id)) return true;
    return plan.isActive;
  }

  void _toggleExpanded(WorkoutScheduleResult plan) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_isPlanExpanded(plan)) {
        _expandedPlanIds.remove(plan.id);
        _collapsedPlanIds.add(plan.id);
      } else {
        _collapsedPlanIds.remove(plan.id);
        _expandedPlanIds.add(plan.id);
      }
    });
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
          const SizedBox(height: 26),
          ListenableBuilder(
            listenable: Listenable.merge([
              PlanStore.instance.revision,
              PlanStore.instance.syncState,
            ]),
            builder: (context, _) {
              final plans = PlanStore.instance.savedPlans;
              final sync = PlanStore.instance.syncState.value;
              return Column(
                key: _savedPlansKey,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Saved Plans (${plans.length})',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      AppPill(
                        label: '${plans.length}/${PlanStore.maxSavedPlans} used',
                        color: plans.length >= PlanStore.maxSavedPlans
                            ? AppColors.warning
                            : AppColors.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (sync == PlanSyncState.loading && plans.isEmpty)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (plans.isEmpty)
                    const AppCard(
                      padding: EdgeInsets.all(18),
                      child: Text(
                        'No saved workout plans yet. Generate your first plan above!',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    )
                  else
                    for (final plan in plans) ...[
                      _SavedPlanCard(
                        plan: plan,
                        expanded: _isPlanExpanded(plan),
                        isBusy: _busyPlanId == plan.id,
                        onToggleExpand: () => _toggleExpanded(plan),
                        onActivate: () => _activatePlan(plan),
                        onDelete: () => _deletePlan(plan),
                        onStartExercise: (key, target) =>
                            confirmAndStartExercise(
                          context,
                          exerciseKey: key,
                          target: target,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                ],
              );
            },
          ),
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

class _SavedPlanCard extends StatelessWidget {
  final WorkoutScheduleResult plan;
  final bool expanded;
  final bool isBusy;
  final VoidCallback onToggleExpand;
  final VoidCallback onActivate;
  final VoidCallback onDelete;
  final void Function(String exerciseKey, String target) onStartExercise;

  const _SavedPlanCard({
    required this.plan,
    required this.expanded,
    required this.isBusy,
    required this.onToggleExpand,
    required this.onActivate,
    required this.onDelete,
    required this.onStartExercise,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      highlight: plan.isActive,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (plan.isActive)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.lime,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    'ACTIVE',
                    style: TextStyle(
                      color: AppColors.onLime,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.4,
                    ),
                  ),
                )
              else
                InkWell(
                  onTap: isBusy ? null : onActivate,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: AppColors.lime.withValues(alpha: 0.55),
                      ),
                    ),
                    child: const Text(
                      'Follow Plan',
                      style: TextStyle(
                        color: AppColors.lime,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${plan.timeSlot}  ·  ${plan.intensityLevel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: isBusy ? null : onDelete,
                tooltip: 'Delete plan',
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                color: AppColors.danger,
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                onPressed: onToggleExpand,
                tooltip: expanded ? 'Collapse plan' : 'Expand plan',
                icon: Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                ),
                color: AppColors.textSecondary,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: onToggleExpand,
            borderRadius: BorderRadius.circular(AppRadii.small),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan.displayTitle,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${plan.scheduledDate}  ·  ${plan.equipmentAvailable ? 'Equipment' : 'Bodyweight'}  ·  ${plan.exercises.length} exercise${plan.exercises.length == 1 ? '' : 's'}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (expanded) ...[
            if (plan.coachNote != null && plan.coachNote!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E252E),
                  borderRadius: BorderRadius.circular(AppRadii.tile),
                  border: Border.all(
                    color: const Color(0xFF234D5E),
                  ),
                ),
                child: Text(
                  'Coach Note: ${plan.coachNote!.trim()}',
                  style: const TextStyle(
                    color: Color(0xFFB3DFEC),
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (plan.exercises.isEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(AppRadii.tile),
                ),
                child: const Text(
                  'Rest or physician review advised due to reported acute pain.',
                  style: TextStyle(color: AppColors.textSecondary, height: 1.35),
                ),
              )
            else
              for (final ex in plan.exercises) ...[
                _SavedExerciseRow(
                  exercise: ex,
                  onStart: onStartExercise,
                ),
                const SizedBox(height: 8),
              ],
          ],
        ],
      ),
    );
  }
}

class _SavedExerciseRow extends StatelessWidget {
  final ScheduledExercise exercise;
  final void Function(String exerciseKey, String target) onStart;

  const _SavedExerciseRow({
    required this.exercise,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final catalog = findCatalogExercise(exercise.exerciseName);
    final isHold = catalog?.value.isHoldBased ?? false;
    final unit = isHold ? 'sec' : 'reps';
    final goal = '${exercise.sets} x ${exercise.reps}${isHold ? 's' : ' reps'}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppRadii.tile),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exercise.exerciseName,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${exercise.sets} sets  ×  ${exercise.reps} $unit  ·  ${exercise.estimatedDuration}',
                  style: const TextStyle(
                    color: Color(0xFF7EC6E6),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (catalog != null)
            Material(
              color: AppColors.lime,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => onStart(catalog.key, goal),
                child: const SizedBox(
                  width: 36,
                  height: 36,
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: AppColors.onLime,
                    size: 22,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
