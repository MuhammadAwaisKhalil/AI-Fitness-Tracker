import 'package:flutter/foundation.dart';

import '../../ml/form_rules.dart';
import '../../ml/models/exercise_spec.dart';
import '../../services/api_service.dart';
import 'local_database.dart';

/// One exercise the user is meant to do on a given day.
class PlannedExercise {
  final String name;
  final int sets;
  final int reps;

  const PlannedExercise(this.name, this.sets, this.reps);

  /// Total reps (or seconds, for holds) the plan asks for.
  int get target => sets * reps;

  /// Matching tracker exercise, if the camera can count this one.
  MapEntry<String, ExerciseSpec>? get catalogEntry => findCatalogExercise(name);

  bool get isHold => catalogEntry?.value.isHoldBased ?? false;
}

/// What a single day of the week asks for.
class DayPlan {
  final List<PlannedExercise> exercises;

  /// True when the plan came from the AI Plan tab, false for the starter split.
  final bool isAiPlan;
  final String? timeSlot;
  final String? intensity;

  const DayPlan({
    required this.exercises,
    this.isAiPlan = false,
    this.timeSlot,
    this.intensity,
  });

  bool get isRestDay => exercises.isEmpty;
}

/// Progress on one planned exercise for a day.
class ExerciseProgress {
  final PlannedExercise planned;
  final int done;

  const ExerciseProgress(this.planned, this.done);

  double get fraction =>
      planned.target == 0 ? 0 : (done / planned.target).clamp(0.0, 1.0);
  bool get isComplete => done >= planned.target && planned.target > 0;
}

/// A day's plan matched against the sessions actually logged that day.
class DayProgress {
  final DateTime day;
  final DayPlan plan;
  final List<ExerciseProgress> exercises;
  final List<WorkoutSession> sessions;

  /// Sessions that don't belong to any planned exercise.
  final List<WorkoutSession> extraSessions;

  const DayProgress({
    required this.day,
    required this.plan,
    required this.exercises,
    required this.sessions,
    required this.extraSessions,
  });

  /// Share of the planned volume completed (each exercise capped at 100 %).
  double get completion {
    final total = exercises.fold<int>(0, (s, e) => s + e.planned.target);
    if (total == 0) return sessions.isEmpty ? 0 : 1;
    final done = exercises.fold<int>(
      0,
      (s, e) => s + e.done.clamp(0, e.planned.target),
    );
    return done / total;
  }

  int get minutes =>
      sessions.fold<int>(0, (s, w) => s + w.durationSeconds) ~/ 60;
  double get kcal => sessions.fold<double>(0, (s, w) => s + w.caloriesBurned);
}

/// Cached summary of the user's 7-day plan completion and extra-exercise bonus.
class WeeklyGoalSummary {
  static const double extraBonusPerSession = 0.02;
  static const double maxExtraBonus = 0.15;

  final double progress;
  final double baseCoverage;
  final double extraBonus;
  final int extraSessionsCount;
  final int plannedDaysCount;
  final int completedDaysCount;
  final int totalSessionsCount;
  final int totalMinutes;
  final double totalKcal;

  const WeeklyGoalSummary({
    required this.progress,
    required this.baseCoverage,
    required this.extraBonus,
    required this.extraSessionsCount,
    required this.plannedDaysCount,
    required this.completedDaysCount,
    required this.totalSessionsCount,
    required this.totalMinutes,
    required this.totalKcal,
  });

  const WeeklyGoalSummary.empty()
      : progress = 0.0,
        baseCoverage = 0.0,
        extraBonus = 0.0,
        extraSessionsCount = 0,
        plannedDaysCount = 0,
        completedDaysCount = 0,
        totalSessionsCount = 0,
        totalMinutes = 0,
        totalKcal = 0.0;
}

/// Computes weekly plan completion + minor bonus (+2% each, max +15%) for
/// qualifying extra exercises outside the day's plan.
WeeklyGoalSummary computeWeeklyGoalFromDays(List<DayProgress> week) {
  final planned = week.where((d) => !d.plan.isRestDay).toList();
  final baseCoverage = planned.isEmpty
      ? 0.0
      : planned.fold<double>(0.0, (s, d) => s + d.completion) / planned.length;
  final completedDays = planned.where((d) => d.completion >= 1.0).length;

  var extraCount = 0;
  var totalSessions = 0;
  var totalSeconds = 0;
  var totalKcal = 0.0;
  for (final d in week) {
    totalSessions += d.sessions.length;
    for (final s in d.sessions) {
      totalSeconds += s.durationSeconds;
      totalKcal += s.caloriesBurned;
    }
    for (final s in d.extraSessions) {
      if (s.totalReps > 0 || s.durationSeconds >= 5) {
        extraCount++;
      }
    }
  }

  final extraBonus = (extraCount * WeeklyGoalSummary.extraBonusPerSession)
      .clamp(0.0, WeeklyGoalSummary.maxExtraBonus);
  final progress = (baseCoverage + extraBonus).clamp(0.0, 1.0);

  return WeeklyGoalSummary(
    progress: progress,
    baseCoverage: baseCoverage,
    extraBonus: extraBonus,
    extraSessionsCount: extraCount,
    plannedDaysCount: planned.length,
    completedDaysCount: completedDays,
    totalSessionsCount: totalSessions,
    totalMinutes: totalSeconds ~/ 60,
    totalKcal: totalKcal,
  );
}

String _normalize(String name) {
  var n = name.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  if (n.endsWith('es') && n.length > 4 && !n.endsWith('kes')) {
    n = n.substring(0, n.length - 2);
  } else if (n.endsWith('s') && !n.endsWith('ss')) {
    n = n.substring(0, n.length - 1);
  }
  return n;
}

bool namesMatch(String a, String b) {
  final x = _normalize(a), y = _normalize(b);
  if (x.isEmpty || y.isEmpty) return false;
  return x == y || x.contains(y) || y.contains(x);
}

/// Finds the tracker exercise whose name matches a free-text plan name
/// (e.g. "Bodyweight Squats" -> Squat).
MapEntry<String, ExerciseSpec>? findCatalogExercise(String name) {
  for (final e in exercises.entries) {
    if (namesMatch(name, e.value.name)) return e;
  }
  return null;
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

enum PlanSyncState { idle, loading, ready, error }

DateTime mondayOf(DateTime d) {
  final day = dateOnly(d);
  return day.subtract(Duration(days: day.weekday - 1));
}

/// Keeps the weekly workout schedule. AI plans are loaded from the server
/// (`GET /coach/schedules`) after sign-in, a week at a time; days without
/// one fall back to a built-in starter split.
class PlanStore {
  static final PlanStore instance = PlanStore._();
  PlanStore._();

  static const int maxSavedPlans = 5;

  final Map<DateTime, DayPlan> _aiPlans = {};
  final List<WorkoutScheduleResult> _savedPlans = [];

  /// Monday of every week already fetched from the server.
  final Set<DateTime> _loadedWeeks = {};
  Future<void>? _inFlight;
  bool _hasLoadedAllPlans = false;

  /// Bumped whenever a plan changes so open screens can refresh.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Server sync state for the most recent load.
  final ValueNotifier<PlanSyncState> syncState =
      ValueNotifier<PlanSyncState>(PlanSyncState.idle);
  String? lastError;

  List<WorkoutScheduleResult> get savedPlans => List.unmodifiable(_savedPlans);
  bool get hasLoadedAllPlans => _hasLoadedAllPlans;

  WorkoutScheduleResult? get activePlan {
    for (final p in _savedPlans) {
      if (p.isActive) return p;
    }
    return _savedPlans.isNotEmpty ? _savedPlans.first : null;
  }

  /// Loads last week through next week + all saved plans from server.
  Future<void> refresh() async {
    final monday = mondayOf(DateTime.now());
    await _load(
      monday.subtract(const Duration(days: 7)),
      monday.add(const Duration(days: 13)),
      force: true,
    );
    await refreshAllPlans();
  }

  /// Fetches every saved plan for the user (up to 5) ordered active/newest first.
  Future<void> refreshAllPlans() async {
    try {
      final all = await ApiService.instance.fetchAllSchedules();
      _replaceSavedPlans(all);
      _hasLoadedAllPlans = true;
      lastError = null;
      syncState.value = PlanSyncState.ready;
    } on ApiException catch (e) {
      lastError = e.message;
      syncState.value = PlanSyncState.error;
    }
    revision.value++;
  }

  void _replaceSavedPlans(List<WorkoutScheduleResult> all) {
    _savedPlans
      ..clear()
      ..addAll(all);
    // Keep date map updated with saved plans so active plan wins if multiple
    // plans share the same date.
    for (final p in all.reversed) {
      if (!p.isActive) _store(p);
    }
    for (final p in all) {
      if (p.isActive) _store(p);
    }
  }

  /// Marks [scheduleId] as the user's single active plan on server + locally.
  Future<WorkoutScheduleResult> activatePlan(int scheduleId) async {
    final updated = await ApiService.instance.activateSchedule(scheduleId);
    for (var i = 0; i < _savedPlans.length; i++) {
      final p = _savedPlans[i];
      _savedPlans[i] = WorkoutScheduleResult(
        id: p.id,
        scheduledDate: p.scheduledDate,
        timeSlot: p.timeSlot,
        intensityLevel: p.intensityLevel,
        equipmentAvailable: p.equipmentAvailable,
        exercises: p.exercises,
        syncedToCalendar: p.syncedToCalendar,
        isActive: p.id == updated.id,
        planTitle: p.id == updated.id ? updated.planTitle : p.planTitle,
        coachNote: p.id == updated.id ? updated.coachNote : p.coachNote,
      );
    }
    _savedPlans.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      return b.id.compareTo(a.id);
    });
    _store(updated);
    revision.value++;
    return updated;
  }

  /// Deletes [scheduleId] on server + locally, syncing any auto-promoted active plan.
  Future<void> deletePlan(int scheduleId) async {
    final newActiveId = await ApiService.instance.deleteSchedule(scheduleId);
    _savedPlans.removeWhere((p) => p.id == scheduleId);
    for (var i = 0; i < _savedPlans.length; i++) {
      final p = _savedPlans[i];
      final shouldBeActive = newActiveId != null && p.id == newActiveId;
      if (p.isActive != shouldBeActive) {
        _savedPlans[i] = WorkoutScheduleResult(
          id: p.id,
          scheduledDate: p.scheduledDate,
          timeSlot: p.timeSlot,
          intensityLevel: p.intensityLevel,
          equipmentAvailable: p.equipmentAvailable,
          exercises: p.exercises,
          syncedToCalendar: p.syncedToCalendar,
          isActive: shouldBeActive,
          planTitle: p.planTitle,
          coachNote: p.coachNote,
        );
      }
    }
    _aiPlans.clear();
    _loadedWeeks.clear();
    _replaceSavedPlans(List.of(_savedPlans));
    revision.value++;
  }

  /// Fetches the week starting [monday] unless it is already loaded.
  Future<void> ensureWeek(DateTime monday) =>
      _load(mondayOf(monday), mondayOf(monday).add(const Duration(days: 6)));

  Future<void> _load(DateTime start, DateTime end, {bool force = false}) {
    final weeks = <DateTime>[];
    for (var m = mondayOf(start); !m.isAfter(end); m = m.add(const Duration(days: 7))) {
      weeks.add(m);
    }
    if (!force && weeks.every(_loadedWeeks.contains)) return Future.value();
    // Let a running load finish first so results never arrive out of order.
    final previous = _inFlight ?? Future.value();
    final next = previous.then((_) => _fetch(start, end, weeks));
    _inFlight = next.whenComplete(() {
      if (identical(_inFlight, next)) _inFlight = null;
    });
    return next;
  }

  Future<void> _fetch(DateTime start, DateTime end, List<DateTime> weeks) async {
    syncState.value = PlanSyncState.loading;
    try {
      final results =
          await ApiService.instance.fetchSchedules(start: start, end: end);
      _aiPlans.removeWhere((d, _) => !d.isBefore(start) && !d.isAfter(end));
      for (final r in results) {
        _store(r); // later plans for the same date replace earlier ones
      }
      _loadedWeeks.addAll(weeks);
      lastError = null;
      syncState.value = PlanSyncState.ready;
    } on ApiException catch (e) {
      lastError = e.statusCode == 404
          ? 'The server does not support loading plans yet.'
          : e.message;
      syncState.value = PlanSyncState.error;
    }
    revision.value++;
  }

  /// Forgets everything (used on log out).
  void reset() {
    _aiPlans.clear();
    _savedPlans.clear();
    _loadedWeeks.clear();
    _hasLoadedAllPlans = false;
    lastError = null;
    syncState.value = PlanSyncState.idle;
    revision.value++;
  }

  /// Starter split matching the 5-session weekly goal (Mon = index 0).
  static const List<List<PlannedExercise>> _starter = [
    [
      PlannedExercise('Squat', 3, 12),
      PlannedExercise('Push-Up', 3, 10),
      PlannedExercise('Plank', 2, 30),
    ],
    [
      PlannedExercise('Bicep Curl', 3, 12),
      PlannedExercise('Shoulder Press', 3, 10),
    ],
    [
      PlannedExercise('Jumping Jacks', 3, 30),
      PlannedExercise('High Knees', 3, 30),
    ],
    [
      PlannedExercise('Lunge', 3, 10),
      PlannedExercise('Squat', 3, 12),
    ],
    [
      PlannedExercise('Push-Up', 3, 10),
      PlannedExercise('Bicep Curl', 3, 12),
      PlannedExercise('Plank', 2, 30),
    ],
    [],
    [],
  ];

  /// Stores a plan generated by the AI coach, making it the single active plan.
  void saveGenerated(WorkoutScheduleResult result) {
    for (var i = 0; i < _savedPlans.length; i++) {
      final p = _savedPlans[i];
      if (p.isActive) {
        _savedPlans[i] = WorkoutScheduleResult(
          id: p.id,
          scheduledDate: p.scheduledDate,
          timeSlot: p.timeSlot,
          intensityLevel: p.intensityLevel,
          equipmentAvailable: p.equipmentAvailable,
          exercises: p.exercises,
          syncedToCalendar: p.syncedToCalendar,
          isActive: false,
          planTitle: p.planTitle,
          coachNote: p.coachNote,
        );
      }
    }
    _savedPlans.removeWhere((p) => p.id == result.id);
    _savedPlans.insert(0, result);
    _hasLoadedAllPlans = true;
    _store(result);
    revision.value++;
  }

  /// Replaces saved plans cleanly in tests without hitting the network.
  @visibleForTesting
  void setPlansForTest(List<WorkoutScheduleResult> plans) {
    _aiPlans.clear();
    _replaceSavedPlans(plans);
    _hasLoadedAllPlans = true;
    revision.value++;
  }

  void _store(WorkoutScheduleResult result) {
    final date = DateTime.tryParse(result.scheduledDate);
    if (date == null) return;
    _aiPlans[dateOnly(date)] = _dayPlanFromResult(result);
  }

  DayPlan _dayPlanFromResult(WorkoutScheduleResult result) => DayPlan(
        exercises: result.exercises
            .map((e) => PlannedExercise(e.exerciseName, e.sets, e.reps))
            .toList(),
        isAiPlan: true,
        timeSlot: result.timeSlot,
        intensity: result.intensityLevel,
      );

  DayPlan planFor(DateTime day) {
    final target = dateOnly(day);
    final active = activePlan;
    if (active != null && target == dateOnly(DateTime.now())) {
      return _dayPlanFromResult(active);
    }
    return _aiPlans[target] ?? DayPlan(exercises: _starter[day.weekday - 1]);
  }

  /// Computes the 7-day weekly goal summary starting from [weekStart].
  WeeklyGoalSummary weeklyGoalFor(
    DateTime weekStart,
    List<WorkoutSession> allSessions,
  ) {
    final monday = dateOnly(weekStart);
    final days = List.generate(
      7,
      (i) => progressFor(monday.add(Duration(days: i)), allSessions),
    );
    return computeWeeklyGoalFromDays(days);
  }

  /// Matches [day]'s plan with the sessions logged on that date.
  DayProgress progressFor(DateTime day, List<WorkoutSession> allSessions) {
    final d = dateOnly(day);
    final plan = planFor(d);
    final sessions =
        allSessions.where((s) => dateOnly(s.timestamp) == d).toList()
          ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final used = <WorkoutSession>{};
    final progress = plan.exercises.map((p) {
      var done = 0;
      for (final s in sessions) {
        if (namesMatch(p.name, s.exerciseName)) {
          done += s.totalReps;
          used.add(s);
        }
      }
      return ExerciseProgress(p, done);
    }).toList();

    return DayProgress(
      day: d,
      plan: plan,
      exercises: progress,
      sessions: sessions,
      extraSessions: sessions.where((s) => !used.contains(s)).toList(),
    );
  }
}
