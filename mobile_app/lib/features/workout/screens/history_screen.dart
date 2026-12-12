import 'package:flutter/material.dart';

import '../../../core/storage/local_database.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ui_kit.dart';

/// Analytics & History screen showing past sessions, PRs, and form scores.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({Key? key}) : super(key: key);

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<WorkoutSession>> _sessionsFuture;
  late Future<int> _totalRepsFuture;
  late Future<double> _totalCaloriesFuture;
  late Future<double> _avgScoreFuture;
  late Future<Map<String, int>> _prsFuture;

  /// Built once per refresh (not in build) so rebuilds don't restart loading.
  late Future<List<dynamic>> _allData;

  @override
  void initState() {
    super.initState();
    _refreshData();
    LocalDatabase.instance.revision.addListener(_refreshData);
  }

  @override
  void dispose() {
    LocalDatabase.instance.revision.removeListener(_refreshData);
    super.dispose();
  }

  void _refreshData() {
    setState(() {
      _sessionsFuture = LocalDatabase.instance.getSessions();
      _totalRepsFuture = LocalDatabase.instance.getTotalReps();
      _totalCaloriesFuture = LocalDatabase.instance.getTotalCaloriesBurned();
      _avgScoreFuture = LocalDatabase.instance.getAverageFormScore();
      _prsFuture = LocalDatabase.instance.getPersonalBests();
      _allData = Future.wait([
        _sessionsFuture,
        _totalRepsFuture,
        _totalCaloriesFuture,
        _avgScoreFuture,
        _prsFuture,
      ]);
    });
  }

  Future<void> _pullToRefresh() async {
    await LocalDatabase.instance.sync();
    _refreshData();
    await _allData;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Progress')),
      body: FutureBuilder<List<dynamic>>(
        future: _allData,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: AppColors.textMuted, size: 36),
                    const SizedBox(height: 12),
                    const Text(
                      "Couldn't load your progress.",
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _refreshData,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final sessions = snapshot.data![0] as List<WorkoutSession>;
          final totalReps = snapshot.data![1] as int;
          final totalCalories = snapshot.data![2] as double;
          final avgScore = snapshot.data![3] as double;
          final prs = snapshot.data![4] as Map<String, int>;

          return RefreshIndicator(
            onRefresh: _pullToRefresh,
            color: AppColors.onLime,
            backgroundColor: AppColors.lime,
            child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 80),
            children: [
              // Hero metrics
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      icon: Icons.repeat_rounded,
                      value: '$totalReps',
                      unit: 'total',
                      label: 'Reps',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatTile(
                      icon: Icons.verified_rounded,
                      value: '${avgScore.toInt()}%',
                      unit: 'average',
                      label: 'Form Score',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatTile(
                      icon: Icons.local_fire_department_rounded,
                      value: totalCalories.toStringAsFixed(0),
                      unit: 'kcal',
                      label: 'Calories',
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 18),
              _WeeklyChart(sessions: sessions),

              const SizedBox(height: 26),
              const SectionHeader(title: 'Personal Records'),
              if (prs.isEmpty)
                const _EmptyNote('Finish a set to set your first record.')
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: prs.entries.map((entry) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: AppCard(
                          radius: AppRadii.tile,
                          padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
                          child: Row(
                            children: [
                              const IconBadge(
                                icon: Icons.emoji_events_rounded,
                                size: 38,
                              ),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.key,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  Text(
                                    '${entry.value} reps',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),

              const SizedBox(height: 26),
              const SectionHeader(title: 'Recent Sessions'),

              if (sessions.isEmpty)
                const _EmptyNote(
                    'No completed sets yet. Start your first workout!')
              else
                ...sessions.map(_sessionCard),
            ],
          ),
          );
        },
      ),
    );
  }

  Widget _sessionCard(WorkoutSession s) {
    final score = s.formScore;
    final scoreColor = score == null
        ? AppColors.textMuted
        : score >= 85
            ? AppColors.lime
            : (score >= 70 ? AppColors.textPrimary : AppColors.warning);

    final dateStr =
        '${_months[s.timestamp.month - 1]} ${s.timestamp.day}  •  ${s.timestamp.hour.toString().padLeft(2, '0')}:${s.timestamp.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        radius: AppRadii.tile + 4,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const IconBadge(icon: Icons.fitness_center_rounded, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.exerciseName,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dateStr,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      score == null ? '—' : '${score.toInt()}%',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: scoreColor,
                      ),
                    ),
                    const Text(
                      'form',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: LinearProgressIndicator(
                value: ((score ?? 0) / 100).clamp(0.0, 1.0),
                minHeight: 5,
                color: scoreColor,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _metricChip('${s.totalReps} reps', Icons.repeat_rounded),
                _metricChip(_duration(s.durationSeconds), Icons.timer_outlined),
                _metricChip('${s.caloriesBurned.toStringAsFixed(1)} kcal',
                    Icons.local_fire_department_rounded),
              ],
            ),
            if (s.summaryFeedback.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                s.summaryFeedback,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  String _duration(int seconds) {
    if (seconds < 60) return '${seconds}s';
    return '${seconds ~/ 60}m ${seconds % 60}s';
  }

  Widget _metricChip(String text, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.lime),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Bar chart of calories burned on each of the last 7 days.
class _WeeklyChart extends StatelessWidget {
  final List<WorkoutSession> sessions;

  const _WeeklyChart({required this.sessions});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = List.generate(7, (i) => today.subtract(Duration(days: 6 - i)));
    final totals = days.map((d) {
      return sessions
          .where((s) =>
              s.timestamp.year == d.year &&
              s.timestamp.month == d.month &&
              s.timestamp.day == d.day)
          .fold<double>(0, (sum, s) => sum + s.caloriesBurned);
    }).toList();
    final maxVal = totals.fold<double>(0, (m, v) => v > m ? v : m);
    final weekTotal = totals.fold<double>(0, (sum, v) => sum + v);
    const labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Last 7 Days',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              AppPill(
                icon: Icons.local_fire_department_rounded,
                label: '${weekTotal.toStringAsFixed(0)} kcal',
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 120,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(7, (i) {
                final isToday = i == 6;
                final frac = maxVal == 0 ? 0.0 : totals[i] / maxVal;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Flexible(
                          child: FractionallySizedBox(
                            heightFactor: frac < 0.06 ? 0.06 : frac,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 400),
                              decoration: BoxDecoration(
                                color: totals[i] > 0
                                    ? (isToday
                                        ? AppColors.lime
                                        : AppColors.limeTint(0.55))
                                    : AppColors.surfaceHigh,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          labels[days[i].weekday - 1],
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isToday
                                ? AppColors.textPrimary
                                : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  final String text;
  const _EmptyNote(this.text);

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(22),
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary),
        ),
      ),
    );
  }
}
