import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/storage/local_database.dart';
import 'package:mobile_app/core/storage/plan_store.dart';
import 'package:mobile_app/services/api_service.dart';

WorkoutSession _session(String name, int reps, DateTime ts, {int secs = 30}) =>
    WorkoutSession(
      id: '${ts.millisecondsSinceEpoch}-$name',
      exerciseName: name,
      totalReps: reps,
      goodReps: reps,
      partialReps: 0,
      durationSeconds: secs,
      formScore: 95.0,
      caloriesBurned: 20.0,
      timestamp: ts,
      summaryFeedback: '',
    );

void main() {
  tearDown(() => PlanStore.instance.reset());

  test('active saved plan applies to today even if created on an earlier date', () {
    final store = PlanStore.instance;
    const oldPlan = WorkoutScheduleResult(
      id: 10,
      scheduledDate: '2026-01-01',
      timeSlot: 'Morning',
      intensityLevel: 'Beginner',
      equipmentAvailable: false,
      isActive: true,
      planTitle: 'Morning Push Core',
      coachNote: 'Keep core braced.',
      exercises: [
        ScheduledExercise(
          exerciseName: 'Push-Up',
          sets: 3,
          reps: 10,
          estimatedDuration: '8 min',
        ),
      ],
      syncedToCalendar: false,
    );
    const newerInactive = WorkoutScheduleResult(
      id: 11,
      scheduledDate: '2026-01-02',
      timeSlot: 'Evening',
      intensityLevel: 'Advanced',
      equipmentAvailable: true,
      isActive: false,
      planTitle: 'Heavy Legs',
      exercises: [
        ScheduledExercise(
          exerciseName: 'Squat',
          sets: 4,
          reps: 12,
          estimatedDuration: '12 min',
        ),
      ],
      syncedToCalendar: false,
    );

    store.setPlansForTest([oldPlan, newerInactive]);
    final todayPlan = store.planFor(DateTime.now());
    expect(todayPlan.isAiPlan, isTrue);
    expect(todayPlan.exercises.single.name, 'Push-Up');
    expect(todayPlan.exercises.single.target, 30);
  });

  test('zero-plan week has no fake goals or progress', () {
    final monday = DateTime(2026, 3, 2);
    final summary = PlanStore.instance.weeklyGoalFor(monday, const []);
    expect(summary.plannedDaysCount, 0);
    expect(summary.completedDaysCount, 0);
    expect(summary.baseCoverage, 0.0);
    expect(summary.extraBonus, 0.0);
    expect(summary.progress, 0.0);
    expect(summary.totalSessionsCount, 0);
  });

  test('weekly goal reflects explicit AI plan coverage plus +2% extra bonus capped at +15%', () {
    final monday = DateTime(2026, 3, 2);
    final plans = <WorkoutScheduleResult>[
      for (var d = 0; d < 5; d++)
        WorkoutScheduleResult(
          id: 100 + d,
          scheduledDate:
              '2026-03-${(monday.day + d).toString().padLeft(2, '0')}',
          timeSlot: 'Morning',
          intensityLevel: 'Beginner',
          equipmentAvailable: false,
          isActive: d == 0,
          exercises: const [
            ScheduledExercise(
              exerciseName: 'Squat',
              sets: 3,
              reps: 12,
              estimatedDuration: '6 min',
            ),
            ScheduledExercise(
              exerciseName: 'Push-Up',
              sets: 3,
              reps: 10,
              estimatedDuration: '6 min',
            ),
            ScheduledExercise(
              exerciseName: 'Plank',
              sets: 2,
              reps: 30,
              estimatedDuration: '2 min',
            ),
          ],
          syncedToCalendar: false,
        ),
    ];
    PlanStore.instance.setPlansForTest(plans);

    final sessions = <WorkoutSession>[
      // Complete Day 1 (Squat 36, Push-Up 30, Plank 60) -> 1 of 5 planned days = 20%
      _session('Squat', 36, monday.add(const Duration(hours: 9))),
      _session('Push-Up', 30, monday.add(const Duration(hours: 9, minutes: 5))),
      _session('Plank', 60, monday.add(const Duration(hours: 9, minutes: 10)), secs: 60),
      // Extra exercise not in Day 1 plan -> +2% bonus
      _session('Jumping Jacks', 25, monday.add(const Duration(hours: 9, minutes: 15))),
      // Extra exercise on Saturday (no plan) -> +2% bonus
      _session('High Knees', 40, monday.add(const Duration(days: 5, hours: 10))),
    ];

    final summary = PlanStore.instance.weeklyGoalFor(monday, sessions);
    expect(summary.plannedDaysCount, 5);
    expect(summary.completedDaysCount, 1);
    expect(summary.baseCoverage, closeTo(0.20, 1e-6));
    expect(summary.extraSessionsCount, 2);
    expect(summary.extraBonus, closeTo(0.04, 1e-6));
    expect(summary.progress, closeTo(0.24, 1e-6));

    // Add 8 more extra exercises -> 10 total extras -> capped at +15%
    for (var i = 0; i < 8; i++) {
      sessions.add(
        _session('Lunge', 20, monday.add(Duration(hours: 11, minutes: i))),
      );
    }
    final capped = PlanStore.instance.weeklyGoalFor(monday, sessions);
    expect(capped.extraBonus, closeTo(0.15, 1e-6));
    expect(capped.progress, closeTo(0.35, 1e-6));
  });

  test('WorkoutSession.isValidMetrics blocks 0-rep and sub-5s empty sets', () {
    // Rep-based exercises require totalReps > 0 regardless of duration.
    expect(
      WorkoutSession.isValidMetrics(
        exerciseName: 'Squat',
        totalReps: 0,
        durationSeconds: 30,
      ),
      isFalse,
    );
    expect(
      WorkoutSession.isValidMetrics(
        exerciseName: 'Push-Up',
        totalReps: 1,
        durationSeconds: 3,
      ),
      isTrue,
    );

    // Hold-based exercises (Plank) require durationSeconds >= 5.
    expect(
      WorkoutSession.isValidMetrics(
        exerciseName: 'Plank',
        totalReps: 0,
        durationSeconds: 4,
      ),
      isFalse,
    );
    expect(
      WorkoutSession.isValidMetrics(
        exerciseName: 'Plank',
        totalReps: 0,
        durationSeconds: 5,
      ),
      isTrue,
    );
  });
}

