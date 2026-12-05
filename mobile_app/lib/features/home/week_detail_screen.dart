import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/storage/local_database.dart';
import '../../core/storage/plan_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ui_kit.dart';
import '../../ml/models/exercise_spec.dart';
import '../workout/widgets/start_exercise_sheet.dart';

const _weekdayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];
const _weekdayShort = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const _monthShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _dayMonth(DateTime d) => '${d.day} ${_monthShort[d.month - 1]}';

/// Week view behind the Home "This Week's Progress" card: pick a day to see
/// its workout plan and how much of it was completed.
class WeekDetailScreen extends StatefulWidget {
  final DateTime initialDay;

  /// Opens the Plan tab so the user can generate an AI plan.
  final VoidCallback? onOpenPlanTab;

  WeekDetailScreen({super.key, DateTime? initialDay, this.onOpenPlanTab})
      : initialDay = dateOnly(initialDay ?? DateTime.now());

  @override
  State<WeekDetailScreen> createState() => _WeekDetailScreenState();
}

class _WeekDetailScreenState extends State<WeekDetailScreen> {
  late DateTime _weekStart = mondayOf(widget.initialDay);
  late DateTime _selected = widget.initialDay;
  List<WorkoutSession> _sessions = const [];

  DateTime get _today => dateOnly(DateTime.now());
  bool get _isCurrentWeek => _weekStart == mondayOf(_today);

  /// Allow peeking one week ahead, where upcoming AI plans may land.
  bool get _canGoForward => !_weekStart.isAfter(mondayOf(_today));

  @override
  void initState() {
    super.initState();
    _load();
    LocalDatabase.instance.revision.addListener(_load);
    PlanStore.instance.revision.addListener(_load);
    PlanStore.instance.ensureWeek(_weekStart);
  }

  @override
  void dispose() {
    LocalDatabase.instance.revision.removeListener(_load);
    PlanStore.instance.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final sessions = await LocalDatabase.instance.getSessions();
    if (mounted) setState(() => _sessions = sessions);
  }

  void _shiftWeek(int weeks) {
    HapticFeedback.selectionClick();
    setState(() {
      _weekStart = _weekStart.add(Duration(days: 7 * weeks));
      // Keep the same weekday selected in the new week.
      _selected = _weekStart.add(Duration(days: _selected.weekday - 1));
    });
    PlanStore.instance.ensureWeek(_weekStart);
  }

  void _selectDay(DateTime day) {
    if (day == _selected) return;
    HapticFeedback.selectionClick();
    setState(() => _selected = day);
  }

  void _startExercise(String key, String? target) {
    confirmAndStartExercise(context, exerciseKey: key, target: target);
  }

  @override
  Widget build(BuildContext context) {
    final days = List.generate(7, (i) => _weekStart.add(Duration(days: i)));
    final week = days
        .map((d) => PlanStore.instance.progressFor(d, _sessions))
        .toList();
    final selected = week[_selected.weekday - 1];
    final weekEnd = days.last;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_isCurrentWeek ? 'This Week' : 'Week of ${_dayMonth(_weekStart)}'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          _WeekSwitcher(
            label: '${_dayMonth(_weekStart)} - ${_dayMonth(weekEnd)}',
            onPrevious: () => _shiftWeek(-1),
            onNext: _canGoForward ? () => _shiftWeek(1) : null,
          ),
          ValueListenableBuilder<PlanSyncState>(
            valueListenable: PlanStore.instance.syncState,
            builder: (_, state, __) => _SyncStatus(
              state: state,
              error: PlanStore.instance.lastError,
              onRetry: () => PlanStore.instance.refresh(),
            ),
          ),
          const SizedBox(height: 12),
          _WeekSummary(week: week, today: _today),
          const SizedBox(height: 18),
          _DayStrip(
            week: week,
            selected: _selected,
            today: _today,
            onSelect: _selectDay,
          ),
          const SizedBox(height: 18),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.03),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topCenter,
              children: [...previous, if (current != null) current],
            ),
            child: _DayDetail(
              key: ValueKey(selected.day),
              progress: selected,
              today: _today,
              onStart: _startExercise,
              onOpenPlanTab: widget.onOpenPlanTab,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Week header ─────────────────────────────────────────────────────────────

class _WeekSwitcher extends StatelessWidget {
  final String label;
  final VoidCallback onPrevious;
  final VoidCallback? onNext;

  const _WeekSwitcher({
    required this.label,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: onPrevious,
          tooltip: 'Previous week',
          icon: const Icon(Icons.chevron_left_rounded),
          color: AppColors.textPrimary,
        ),
        Expanded(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        IconButton(
          onPressed: onNext,
          tooltip: 'Next week',
          icon: const Icon(Icons.chevron_right_rounded),
          color: AppColors.textPrimary,
          disabledColor: AppColors.textMuted.withValues(alpha: 0.4),
        ),
      ],
    );
  }
}

class _WeekSummary extends StatelessWidget {
  final List<DayProgress> week;
  final DateTime today;

  const _WeekSummary({required this.week, required this.today});

  @override
  Widget build(BuildContext context) {
    final planned = week.where((d) => !d.plan.isRestDay).toList();
    final completion = planned.isEmpty
        ? 0.0
        : planned.fold<double>(0, (s, d) => s + d.completion) / planned.length;
    final daysDone = planned.where((d) => d.completion >= 1).length;
    final sessions = week.fold<int>(0, (s, d) => s + d.sessions.length);
    final minutes = week.fold<int>(0, (s, d) => s + d.minutes);
    final kcal = week.fold<double>(0, (s, d) => s + d.kcal);

    return AppCard(
      highlight: true,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          ProgressRing(
            value: completion,
            size: 92,
            stroke: 9,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${(completion * 100).round()}%',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const Text(
                  'of plan',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 10.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$daysDone of ${planned.length} workout days complete',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AppPill(
                      icon: Icons.fitness_center_rounded,
                      label: '$sessions set${sessions == 1 ? '' : 's'}',
                    ),
                    AppPill(icon: Icons.timer_outlined, label: '$minutes min'),
                    AppPill(
                      icon: Icons.local_fire_department_rounded,
                      label: '${kcal.toStringAsFixed(0)} kcal',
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

// ── Day picker ──────────────────────────────────────────────────────────────

class _DayStrip extends StatelessWidget {
  final List<DayProgress> week;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;

  const _DayStrip({
    required this.week,
    required this.selected,
    required this.today,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: _DayChip(
              progress: week[i],
              label: _weekdayShort[i],
              isSelected: week[i].day == selected,
              isToday: week[i].day == today,
              onTap: () => onSelect(week[i].day),
            ),
          ),
        ],
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  final DayProgress progress;
  final String label;
  final bool isSelected;
  final bool isToday;
  final VoidCallback onTap;

  const _DayChip({
    required this.progress,
    required this.label,
    required this.isSelected,
    required this.isToday,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rest = progress.plan.isRestDay;
    final value = progress.completion;
    final fg = isSelected ? AppColors.onLime : AppColors.textPrimary;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${_weekdayNames[progress.day.weekday - 1]} '
          '${_dayMonth(progress.day)}, '
          '${rest ? 'rest day' : '${(value * 100).round()} percent complete'}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.lime : AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.tile),
            border: Border.all(
              color: isSelected
                  ? AppColors.lime
                  : isToday
                      ? AppColors.lime.withValues(alpha: 0.6)
                      : AppColors.border,
            ),
          ),
          child: Column(
            children: [
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? AppColors.onLime : AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${progress.day.day}',
                style: TextStyle(
                  color: fg,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: 22,
                height: 22,
                child: rest && progress.sessions.isEmpty
                    ? Icon(
                        Icons.bedtime_rounded,
                        size: 15,
                        color: isSelected
                            ? AppColors.onLime
                            : AppColors.textMuted,
                      )
                    : value >= 1
                        ? Icon(
                            Icons.check_circle_rounded,
                            size: 22,
                            color: isSelected
                                ? AppColors.onLime
                                : AppColors.lime,
                          )
                        : CircularProgressIndicator(
                            value: value,
                            strokeWidth: 3,
                            strokeCap: StrokeCap.round,
                            color: isSelected
                                ? AppColors.onLime
                                : AppColors.lime,
                            backgroundColor: isSelected
                                ? AppColors.onLime.withValues(alpha: 0.18)
                                : AppColors.surfaceHigh,
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Selected day ────────────────────────────────────────────────────────────

class _DayDetail extends StatelessWidget {
  final DayProgress progress;
  final DateTime today;
  final void Function(String key, String? target) onStart;
  final VoidCallback? onOpenPlanTab;

  const _DayDetail({
    super.key,
    required this.progress,
    required this.today,
    required this.onStart,
    required this.onOpenPlanTab,
  });

  bool get _isToday => progress.day == today;
  bool get _isFuture => progress.day.isAfter(today);

  String get _status {
    final pct = (progress.completion * 100).round();
    if (progress.plan.isRestDay) {
      return progress.sessions.isEmpty ? 'Rest day' : 'Rest day, bonus work';
    }
    if (progress.completion >= 1) return 'Completed';
    if (_isFuture) return 'Upcoming';
    if (_isToday) return pct == 0 ? 'Not started' : '$pct% done';
    return pct == 0 ? 'Missed' : '$pct% done';
  }

  @override
  Widget build(BuildContext context) {
    final plan = progress.plan;
    final title = _isToday
        ? 'Today'
        : _weekdayNames[progress.day.weekday - 1];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_dayMonth(progress.day)}  ·  $_status',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            if (!plan.isRestDay)
              AppPill(
                icon: plan.isAiPlan
                    ? Icons.auto_awesome_rounded
                    : Icons.calendar_view_week_rounded,
                label: plan.isAiPlan ? 'AI plan' : 'Starter plan',
              ),
          ],
        ),
        if (plan.isAiPlan && (plan.timeSlot != null || plan.intensity != null))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              [plan.timeSlot, plan.intensity].whereType<String>().join('  ·  '),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
          ),
        const SizedBox(height: 14),
        if (plan.isRestDay)
          _RestDayCard(hasSessions: progress.sessions.isNotEmpty)
        else ...[
          _DayCompletionBar(value: progress.completion),
          const SizedBox(height: 12),
          for (final (i, e) in progress.exercises.indexed)
            FadeSlideIn(
              index: i + 1,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _ExerciseRow(
                  progress: e,
                  isToday: _isToday,
                  onStart: onStart,
                ),
              ),
            ),
        ],
        if (progress.extraSessions.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            plan.isRestDay ? 'Logged' : 'Also logged',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          ...progress.extraSessions.map(
            (s) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _SessionRow(session: s),
            ),
          ),
        ],
        if (!plan.isAiPlan && onOpenPlanTab != null && !plan.isRestDay) ...[
          const SizedBox(height: 8),
          AppCard(
            onTap: onOpenPlanTab,
            padding: const EdgeInsets.all(14),
            child: const Row(
              children: [
                IconBadge(icon: Icons.auto_awesome_rounded, size: 38),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Want a plan built for you? Generate one with the AI coach.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _DayCompletionBar extends StatelessWidget {
  final double value;

  const _DayCompletionBar({required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: value),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => LinearProgressIndicator(
                value: v,
                minHeight: 10,
                color: AppColors.lime,
                backgroundColor: AppColors.surfaceHigh,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          '${(value * 100).round()}%',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _ExerciseRow extends StatelessWidget {
  final ExerciseProgress progress;
  final bool isToday;
  final void Function(String key, String? target) onStart;

  const _ExerciseRow({
    required this.progress,
    required this.isToday,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final p = progress.planned;
    final entry = p.catalogEntry;
    final unit = p.isHold ? 's' : ' reps';
    final done = progress.isComplete;
    final canStart = isToday && !done && entry != null;
    final goal = '${p.sets} x ${p.reps}$unit';
    void start() => onStart(entry!.key, isToday ? goal : null);

    return AppCard(
      padding: const EdgeInsets.all(14),
      // Any trackable exercise can be started (after a confirmation).
      onTap: entry == null ? null : start,
      child: Row(
        children: [
          IconBadge(
            icon: done
                ? Icons.check_rounded
                : entry?.value.category.icon ?? Icons.fitness_center_rounded,
            size: 42,
            filled: done,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${p.sets} x ${p.reps}$unit  ·  '
                  '${progress.done.clamp(0, 9999)}/${p.target}$unit',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
                if (entry == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Text(
                      'Not tracked by the camera yet',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress.fraction,
                    minHeight: 5,
                    color: AppColors.lime,
                    backgroundColor: AppColors.surfaceHigh,
                  ),
                ),
              ],
            ),
          ),
          if (canStart) ...[
            const SizedBox(width: 10),
            IconButton.filled(
              onPressed: start,
              tooltip: 'Start ${p.name}',
              style: IconButton.styleFrom(
                backgroundColor: AppColors.lime,
                foregroundColor: AppColors.onLime,
              ),
              icon: const Icon(Icons.play_arrow_rounded),
            ),
          ],
        ],
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  final WorkoutSession session;

  const _SessionRow({required this.session});

  @override
  Widget build(BuildContext context) {
    final t = session.timestamp;
    final time =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.bolt_rounded, color: AppColors.lime, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${session.exerciseName}  ·  ${session.totalReps} reps',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            time,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

class _RestDayCard extends StatelessWidget {
  final bool hasSessions;

  const _RestDayCard({required this.hasSessions});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          const IconBadge(icon: Icons.bedtime_rounded, size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              hasSessions
                  ? 'Nothing was planned for this day, so everything below is a bonus.'
                  : 'Recovery day. Light stretching and a walk help your '
                      'muscles rebuild.',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncStatus extends StatelessWidget {
  final PlanSyncState state;
  final String? error;
  final VoidCallback onRetry;

  const _SyncStatus({
    required this.state,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (state == PlanSyncState.loading) {
      child = const Padding(
        key: ValueKey('loading'),
        padding: EdgeInsets.only(top: 4),
        child: ClipRRect(
          borderRadius: BorderRadius.all(Radius.circular(2)),
          child: LinearProgressIndicator(
            minHeight: 2,
            color: AppColors.lime,
            backgroundColor: AppColors.surfaceHigh,
          ),
        ),
      );
    } else if (state == PlanSyncState.error) {
      child = Padding(
        key: const ValueKey('error'),
        padding: const EdgeInsets.only(top: 4),
        child: AppCard(
          onTap: onRetry,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.cloud_off_rounded,
                  size: 18, color: AppColors.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "Couldn't load your saved plans. ${error ?? ''}",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'Retry',
                style: TextStyle(
                  color: AppColors.lime,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      child = const SizedBox(key: ValueKey('none'), width: double.infinity);
    }
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: child,
      ),
    );
  }
}
