import 'package:flutter/material.dart';

import '../../core/storage/local_database.dart';
import '../../core/storage/plan_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ui_kit.dart';
import '../../ml/models/exercise_spec.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Home card with today's workout plan (loaded from the server after sign-in)
/// and live completion. Tapping the card opens the week view; tapping an
/// exercise asks to start it.
class TodayScheduleCard extends StatelessWidget {
  final List<WorkoutSession> sessions;
  final VoidCallback onOpen;
  final void Function(String exerciseKey, String target) onStartExercise;

  /// Shown when there is no AI plan: opens the Plan tab.
  final VoidCallback? onCreatePlan;

  const TodayScheduleCard({
    super.key,
    required this.sessions,
    required this.onOpen,
    required this.onStartExercise,
    this.onCreatePlan,
  });

  static const int _maxRows = 4;

  @override
  Widget build(BuildContext context) {
    final store = PlanStore.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([store.revision, store.syncState]),
      builder: (context, _) {
        final now = DateTime.now();
        final progress = store.progressFor(now, sessions);
        final plan = progress.plan;
        final state = store.syncState.value;
        final waiting = !plan.isAiPlan &&
            (state == PlanSyncState.loading || state == PlanSyncState.idle);

        return AppCard(
          onTap: onOpen,
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  title:
                      '${_weekdays[now.weekday - 1]}, ${now.day} ${_months[now.month - 1]}',
                  subtitle: waiting
                      ? 'Loading your plan...'
                      : plan.isRestDay
                          ? (!plan.isAiPlan && progress.sessions.isEmpty
                              ? 'Get started with your fitness journey!'
                              : 'Rest day')
                          : [
                              '${plan.exercises.length} exercise${plan.exercises.length == 1 ? '' : 's'}',
                              if (plan.timeSlot != null) plan.timeSlot!,
                              if (plan.intensity != null) plan.intensity!,
                            ].join('  ·  '),
                  completion: plan.isRestDay ? null : progress.completion,
                ),
                const SizedBox(height: 12),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  child: waiting
                      ? const _LoadingRows(key: ValueKey('loading'))
                      : plan.isRestDay
                          ? _RestDay(
                              key: const ValueKey('rest'),
                              isAiPlan: plan.isAiPlan,
                              extra: progress.sessions.length,
                            )
                          : Column(
                              key: ValueKey(
                                  '${progress.day}-${plan.isAiPlan}-${plan.exercises.length}'),
                              children: [
                                for (final (i, e) in progress.exercises
                                    .take(_maxRows)
                                    .indexed)
                                  FadeSlideIn(
                                    index: i,
                                    offset: 10,
                                    child: _ExerciseLine(
                                      progress: e,
                                      onStart: onStartExercise,
                                    ),
                                  ),
                                if (progress.exercises.length > _maxRows)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '+${progress.exercises.length - _maxRows} more in the week view',
                                      style: const TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                ),
                const SizedBox(height: 6),
                _Footer(
                  isAiPlan: plan.isAiPlan,
                  state: state,
                  onRetry: store.refresh,
                  onCreatePlan: onCreatePlan,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final String subtitle;
  final double? completion;

  const _Header({
    required this.title,
    required this.subtitle,
    required this.completion,
  });

  @override
  Widget build(BuildContext context) {
    final value = completion;
    return Row(
      children: [
        const IconBadge(icon: Icons.today_rounded, size: 46, filled: true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
        if (value != null) ...[
          const SizedBox(width: 10),
          ProgressRing(
            value: value,
            size: 50,
            stroke: 5,
            child: value >= 1
                ? const Icon(Icons.check_rounded,
                    color: AppColors.lime, size: 22)
                : Text(
                    '${(value * 100).round()}%',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}

class _ExerciseLine extends StatelessWidget {
  final ExerciseProgress progress;
  final void Function(String exerciseKey, String target) onStart;

  const _ExerciseLine({required this.progress, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final p = progress.planned;
    final entry = p.catalogEntry;
    final unit = p.isHold ? 's' : ' reps';
    final done = progress.isComplete;
    final goal = '${p.sets} x ${p.reps}$unit';

    return Semantics(
      button: entry != null,
      label: '${p.name}, ${progress.done} of ${p.target}$unit'
          '${done ? ', done' : ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: entry == null ? null : () => onStart(entry.key, goal),
        borderRadius: BorderRadius.circular(AppRadii.small),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: done ? AppColors.lime : AppColors.surfaceHigh,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  done
                      ? Icons.check_rounded
                      : entry?.value.category.icon ??
                          Icons.fitness_center_rounded,
                  size: 16,
                  color: done ? AppColors.onLime : AppColors.lime,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: done
                                  ? AppColors.textSecondary
                                  : AppColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              decoration:
                                  done ? TextDecoration.lineThrough : null,
                              decorationColor: AppColors.textMuted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${progress.done.clamp(0, 9999)}/${p.target}$unit',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: progress.fraction),
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOutCubic,
                        builder: (_, v, __) => LinearProgressIndicator(
                          value: v,
                          minHeight: 4,
                          color: AppColors.lime,
                          backgroundColor: AppColors.surfaceHigh,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                entry == null
                    ? Icons.videocam_off_outlined
                    : done
                        ? Icons.replay_rounded
                        : Icons.play_circle_fill_rounded,
                size: entry == null ? 18 : 26,
                color: entry == null
                    ? AppColors.textMuted
                    : done
                        ? AppColors.textMuted
                        : AppColors.lime,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RestDay extends StatelessWidget {
  final bool isAiPlan;
  final int extra;

  const _RestDay({
    super.key,
    required this.isAiPlan,
    required this.extra,
  });

  @override
  Widget build(BuildContext context) {
    final noPlanYet = !isAiPlan && extra == 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            noPlanYet ? Icons.rocket_launch_rounded : Icons.bedtime_rounded,
            color: AppColors.lime,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              extra > 0
                  ? 'Nothing planned today, but you logged $extra set${extra == 1 ? '' : 's'}. Bonus!'
                  : noPlanYet
                      ? 'No workout plan yet. Create an AI plan to track your weekly goals, or pick an exercise below.'
                      : 'Nothing planned today. Recover well, or pick any exercise below.',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pulsing placeholder rows while the plan loads.
class _LoadingRows extends StatefulWidget {
  const _LoadingRows({super.key});

  @override
  State<_LoadingRows> createState() => _LoadingRowsState();
}

class _LoadingRowsState extends State<_LoadingRows>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.35, end: 0.9).animate(_c),
      child: Column(
        children: List.generate(
          3,
          (i) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(
                    color: AppColors.surfaceHigh,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: [0.8, 0.6, 0.7][i],
                    child: Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceHigh,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final bool isAiPlan;
  final PlanSyncState state;
  final VoidCallback onRetry;
  final VoidCallback? onCreatePlan;

  const _Footer({
    required this.isAiPlan,
    required this.state,
    required this.onRetry,
    required this.onCreatePlan,
  });

  @override
  Widget build(BuildContext context) {
    final TextSpan text;
    VoidCallback? action;
    if (state == PlanSyncState.error) {
      text = const TextSpan(children: [
        TextSpan(text: "Couldn't load your saved plans.  "),
        TextSpan(text: 'Retry', style: TextStyle(color: AppColors.lime, fontWeight: FontWeight.w700)),
      ]);
      action = onRetry;
    } else if (isAiPlan) {
      text = const TextSpan(text: 'Your AI plan  ·  tap for the full week');
    } else if (state == PlanSyncState.ready && onCreatePlan != null) {
      text = const TextSpan(children: [
        TextSpan(text: 'Get started with your fitness journey.  '),
        TextSpan(text: 'Create an AI plan', style: TextStyle(color: AppColors.lime, fontWeight: FontWeight.w700)),
      ]);
      action = onCreatePlan;
    } else {
      text = const TextSpan(text: 'Tap for the full week');
    }

    return InkWell(
      onTap: action,
      borderRadius: BorderRadius.circular(AppRadii.small),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Row(
          children: [
            Icon(
              state == PlanSyncState.error
                  ? Icons.cloud_off_rounded
                  : isAiPlan
                      ? Icons.auto_awesome_rounded
                      : Icons.calendar_view_week_rounded,
              size: 15,
              color: state == PlanSyncState.error
                  ? AppColors.warning
                  : AppColors.textMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                text,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                size: 18, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
