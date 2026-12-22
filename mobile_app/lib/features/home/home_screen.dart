import 'package:flutter/material.dart';

import '../../core/storage/local_database.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ui_kit.dart';
import '../../ml/form_rules.dart';
import '../../ml/models/exercise_spec.dart';
import '../auth/services/auth_service.dart';
import '../profile/profile_sheet.dart';
import 'week_detail_screen.dart';
import '../../core/storage/plan_store.dart';
import '../workout/widgets/start_exercise_sheet.dart';
import 'today_schedule_card.dart';

/// Home dashboard and workout hub.
///
/// Shows weekly progress, quick actions into the other tabs, lifetime stats
/// and the exercise catalog that launches the AI camera tracker.
class HomeScreen extends StatefulWidget {
  /// Switches the main shell to another tab (1 Progress, 2 Nutrition,
  /// 3 Plan, 4 Coach). Optional so the screen still works on its own.
  final ValueChanged<int>? onNavigate;

  const HomeScreen({Key? key, this.onNavigate}) : super(key: key);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  ExerciseCategory? _filterCategory; // null = All
  int _totalReps = 0;
  double _totalCalories = 0.0;
  double _avgForm = 0.0;
  List<WorkoutSession> _sessions = const [];
  WeeklyGoalSummary _weeklySummary = const WeeklyGoalSummary.empty();

  @override
  void initState() {
    super.initState();
    _loadStats();
    LocalDatabase.instance.revision.addListener(_loadStats);
    PlanStore.instance.revision.addListener(_recomputeWeeklySummary);
    // Home is rebuilt after every sign-in, so this loads the signed-in
    // user's saved plans from the server.
    // It also pulls saved workouts so today's progress survives restarts.
    if (AuthService.instance.isLoggedIn) {
      PlanStore.instance.refresh();
      LocalDatabase.instance.sync();
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      LocalDatabase.instance.sync(),
      PlanStore.instance.refresh(),
    ]);
    await _loadStats();
  }

  @override
  void dispose() {
    LocalDatabase.instance.revision.removeListener(_loadStats);
    PlanStore.instance.revision.removeListener(_recomputeWeeklySummary);
    super.dispose();
  }

  void _recomputeWeeklySummary() {
    final summary = PlanStore.instance.weeklyGoalFor(_weekStart, _sessions);
    if (mounted) {
      setState(() => _weeklySummary = summary);
    } else {
      _weeklySummary = summary;
    }
  }

  Future<void> _loadStats() async {
    final reps = await LocalDatabase.instance.getTotalReps();
    final cals = await LocalDatabase.instance.getTotalCaloriesBurned();
    final form = await LocalDatabase.instance.getAverageFormScore();
    final sessions = await LocalDatabase.instance.getSessions();
    final summary = PlanStore.instance.weeklyGoalFor(_weekStart, sessions);

    if (mounted) {
      setState(() {
        _totalReps = reps;
        _totalCalories = cals;
        _avgForm = form;
        _sessions = sessions;
        _weeklySummary = summary;
      });
    }
  }

  /// Every way into the camera asks first (with setup tips), then starts.
  Future<void> _startWorkout({String exerciseKey = '1', String? target}) async {
    final started = await confirmAndStartExercise(
      context,
      exerciseKey: exerciseKey,
      target: target,
    );
    if (started) _loadStats(); // Refresh after the camera screen closes
  }

  void _openWeek([DateTime? day]) {
    final navigate = widget.onNavigate;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => WeekDetailScreen(
          initialDay: day,
          onOpenPlanTab: navigate == null
              ? null
              : () {
                  Navigator.of(ctx).pop();
                  navigate(3);
                },
        ),
      ),
    );
  }

  // ── Derived values (UI only) ──────────────────────────────────────────────

  String get _firstName {
    final email = AuthService.instance.currentEmail;
    if (email == null || email.isEmpty) return 'Athlete';
    final raw = email.split('@').first.split(RegExp(r'[._\-+0-9]')).first;
    if (raw.isEmpty) return 'Athlete';
    return raw[0].toUpperCase() + raw.substring(1).toLowerCase();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  DateTime get _weekStart {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return today.subtract(Duration(days: today.weekday - 1));
  }

  List<WorkoutSession> get _thisWeek =>
      _sessions.where((s) => !s.timestamp.isBefore(_weekStart)).toList();

  /// Which weekdays (Mon = 0) had at least one session this week.
  Set<int> get _activeDays =>
      _thisWeek.map((s) => s.timestamp.weekday - 1).toSet();

  int get _streak {
    final days = _sessions
        .map((s) =>
            DateTime(s.timestamp.year, s.timestamp.month, s.timestamp.day))
        .toSet();
    final now = DateTime.now();
    var day = DateTime(now.year, now.month, now.day);
    if (!days.contains(day)) day = day.subtract(const Duration(days: 1));
    var count = 0;
    while (days.contains(day)) {
      count++;
      day = day.subtract(const Duration(days: 1));
    }
    return count;
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final filteredExercises = _filterCategory == null
        ? exercises.entries.toList()
        : exercises.entries
            .where((e) => e.value.category == _filterCategory)
            .toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshAll,
          color: AppColors.onLime,
          backgroundColor: AppColors.lime,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            children: [
              FadeSlideIn(child: _buildHeader()),
              const SizedBox(height: 22),
              FadeSlideIn(
                index: 1,
                child: SectionHeader(
                  title: "Today's Schedule",
                  actionLabel: 'Week view',
                  onAction: () => _openWeek(),
                ),
              ),
              FadeSlideIn(
                index: 2,
                child: TodayScheduleCard(
                  sessions: _sessions,
                  onOpen: () => _openWeek(),
                  onStartExercise: (key, target) =>
                      _startWorkout(exerciseKey: key, target: target),
                  onCreatePlan: widget.onNavigate == null
                      ? null
                      : () => widget.onNavigate!(3),
                ),
              ),
              const SizedBox(height: 18),
              FadeSlideIn(index: 3, child: _buildWeeklyProgress()),
              const SizedBox(height: 26),
              FadeSlideIn(
                index: 4,
                child: const SectionHeader(title: 'Quick Actions'),
              ),
              FadeSlideIn(index: 5, child: _buildQuickActions()),
              const SizedBox(height: 26),
              FadeSlideIn(
                index: 6,
                child: const SectionHeader(title: 'Activity Summary'),
              ),
              FadeSlideIn(index: 7, child: _buildStats()),
              const SizedBox(height: 26),
              FadeSlideIn(index: 8, child: _buildTrackerHero()),
              const SizedBox(height: 28),
              SectionHeader(
                title: 'Exercise Library',
                actionLabel: _filterCategory != null ? 'Show all' : null,
                onAction: () => setState(() => _filterCategory = null),
              ),
              _buildCategoryChips(),
              const SizedBox(height: 14),
              ...filteredExercises.map((e) => _exerciseCard(e.key, e.value)),
              // Leave room so the floating coach button never covers a card.
              const SizedBox(height: 56),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    // Name gets the full row width; the streak sits under it, so long names
    // aren't cut off on narrow phones.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _greeting,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Hello, $_firstName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 10),
              Semantics(
                label: '$_streak day streak',
                excludeSemantics: true,
                child: AppPill(
                  icon: Icons.local_fire_department_rounded,
                  label: _streak == 0
                      ? 'Start a streak today'
                      : '$_streak day streak',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ProfileAvatarButton(
          onTap: () => showProfileSheet(context, sessions: _sessions),
        ),
      ],
    );
  }

  Widget _buildWeeklyProgress() {
    final summary = _weeklySummary;
    final progress = summary.progress;
    final minutes = summary.totalMinutes;
    final kcal = summary.totalKcal;
    final extraPct = (summary.extraBonus * 100).round();
    final active = _activeDays;
    final todayIndex = DateTime.now().weekday - 1;
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    final String statusText;
    if (progress >= 1.0 && summary.plannedDaysCount > 0) {
      statusText = 'Weekly goal smashed. Keep the momentum!';
    } else if (summary.plannedDaysCount > 0) {
      statusText =
          '${summary.completedDaysCount} of ${summary.plannedDaysCount} plan days complete'
          '${extraPct > 0 ? ' (+$extraPct% extra)' : ''}';
    } else if (summary.totalSessionsCount > 0) {
      statusText =
          '${summary.totalSessionsCount} workout${summary.totalSessionsCount == 1 ? '' : 's'} logged this week. Add a plan for daily targets!';
    } else {
      statusText = 'Get started with your fitness journey!';
    }

    return AppCard(
      highlight: true,
      padding: const EdgeInsets.all(20),
      onTap: _openWeek,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text.rich(
                      TextSpan(
                        text: "This Week's Progress ",
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: AppColors.lime,
                            ),
                          ),
                        ],
                      ),
                      semanticsLabel: "This Week's Progress, open week details",
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      statusText,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AppPill(
                            icon: Icons.timer_outlined, label: '$minutes min'),
                        AppPill(
                          icon: Icons.local_fire_department_rounded,
                          label: '${kcal.toStringAsFixed(0)} kcal',
                        ),
                        if (extraPct > 0)
                          AppPill(
                            icon: Icons.add_circle_outline_rounded,
                            label: '+$extraPct% extra',
                            color: AppColors.lime,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              ProgressRing(
                value: progress,
                size: 104,
                stroke: 10,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(progress * 100).round()}%',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.6,
                      ),
                    ),
                    Text(
                      '${summary.completedDaysCount}/${summary.plannedDaysCount} days',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: List.generate(7, (i) {
              final isActive = active.contains(i);
              final isToday = i == todayIndex;
              final day = _weekStart.add(Duration(days: i));
              return Expanded(
                child: InkWell(
                  onTap: () => _openWeek(day),
                  borderRadius: BorderRadius.circular(AppRadii.small),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                    child: Column(
                      children: [
                        Text(
                          labels[i],
                          style: TextStyle(
                            color: isToday
                                ? AppColors.textPrimary
                                : AppColors.textMuted,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isActive
                                  ? AppColors.lime
                                  : AppColors.surfaceHigh,
                              border: isToday && !isActive
                                  ? Border.all(color: AppColors.lime, width: 1.5)
                                  : null,
                            ),
                            child: isActive
                                ? const Icon(Icons.check_rounded,
                                    size: 18, color: AppColors.onLime)
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    final actions = <_QuickAction>[
      _QuickAction(Icons.photo_camera_rounded, 'Start Workout',
          'AI form tracking', () => _startWorkout()),
      _QuickAction(Icons.restaurant_rounded, 'Log Meal', 'Track calories',
          () => widget.onNavigate?.call(2)),
      _QuickAction(Icons.calendar_month_rounded, 'Plan Workout', 'AI schedule',
          () => widget.onNavigate?.call(3)),
      _QuickAction(Icons.auto_awesome_rounded, 'Ask Coach', 'Chat with AI',
          () => widget.onNavigate?.call(4)),
    ];

    Widget tile(int i) => AppCard(
          radius: AppRadii.tile + 4,
          padding: const EdgeInsets.all(14),
          onTap: actions[i].onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              IconBadge(icon: actions[i].icon, size: 40, filled: i == 0),
              const SizedBox(height: 12),
              Text(
                actions[i].title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                actions[i].subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        );

    // Rows size to their content, so tiles never clip on small phones or
    // with larger accessibility text.
    Widget row(int a, int b) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tile(a)),
              const SizedBox(width: 12),
              Expanded(child: tile(b)),
            ],
          ),
        );

    return Column(
      children: [
        row(0, 1),
        const SizedBox(height: 12),
        row(2, 3),
      ],
    );
  }

  Widget _buildStats() {
    return Row(
      children: [
        Expanded(
          child: StatTile(
            icon: Icons.local_fire_department_rounded,
            value: _totalCalories.toStringAsFixed(0),
            unit: 'kcal',
            label: 'Calories',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: StatTile(
            icon: Icons.repeat_rounded,
            value: '$_totalReps',
            unit: 'total',
            label: 'Reps',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: StatTile(
            icon: Icons.verified_rounded,
            value: '${_avgForm.toInt()}%',
            unit: 'average',
            label: 'Form Score',
          ),
        ),
      ],
    );
  }

  Widget _buildTrackerHero() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: Stack(
        children: [
          const Positioned.fill(
            child: ColoredBox(color: AppColors.surface),
          ),
          const Positioned.fill(
            child:
                LimeGlowBackdrop(center: Alignment(1.1, -0.2), intensity: 0.8),
          ),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.card),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AppPill(
                  icon: Icons.visibility_rounded,
                  label: 'ON-DEVICE VISION',
                ),
                const SizedBox(height: 14),
                const Text(
                  'Real-time Form\nTracking',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.6,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your camera counts clean reps, measures joint angles and '
                  'coaches your form as you move.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ElevatedButton(
                    onPressed: () => _startWorkout(),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      padding: const EdgeInsets.fromLTRB(22, 0, 8, 0),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Start Workout'),
                        const SizedBox(width: 12),
                        Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(
                            color: AppColors.onLime,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.play_arrow_rounded,
                              color: AppColors.lime, size: 22),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _categoryChip(
            label: 'All',
            icon: Icons.grid_view_rounded,
            isSelected: _filterCategory == null,
            onTap: () => setState(() => _filterCategory = null),
          ),
          ...ExerciseCategory.values.map(
            (cat) => _categoryChip(
              label: cat.label,
              icon: cat.icon,
              isSelected: _filterCategory == cat,
              onTap: () => setState(() => _filterCategory = cat),
            ),
          ),
        ],
      ),
    );
  }

  Widget _categoryChip({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.lime : AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: isSelected ? AppColors.lime : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: isSelected ? AppColors.onLime : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? AppColors.onLime : AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _exerciseCard(String key, ExerciseSpec spec) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        radius: AppRadii.tile + 4,
        onTap: () => _startWorkout(exerciseKey: key),
        child: Row(
          children: [
            IconBadge(icon: spec.category.icon, size: 50),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          spec.name,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                      if (spec.isHoldBased) ...[
                        const SizedBox(width: 8),
                        const AppPill(label: 'HOLD'),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${spec.targetMuscle}  •  ${spec.category.label}  •  ${spec.metValue} MET',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    spec.setupInstruction,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                color: AppColors.lime,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.play_arrow_rounded,
                  color: AppColors.onLime, size: 22),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickAction(this.icon, this.title, this.subtitle, this.onTap);
}
