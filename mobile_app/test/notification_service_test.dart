import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/services/notification_service.dart';
import 'package:mobile_app/core/storage/local_database.dart';
import 'package:mobile_app/core/storage/plan_store.dart';

WorkoutSession _session(String name, int reps, DateTime ts) => WorkoutSession(
      id: '${ts.millisecondsSinceEpoch}-$name',
      exerciseName: name,
      totalReps: reps,
      goodReps: reps,
      partialReps: 0,
      durationSeconds: 30,
      formScore: 92.0,
      caloriesBurned: 25.0,
      timestamp: ts,
      summaryFeedback: '',
    );

void main() {
  test('morning message reflects active AI workout plan', () {
    const plan = DayPlan(
      isAiPlan: true,
      exercises: [
        PlannedExercise('Push-Up', 3, 10),
        PlannedExercise('Squat', 3, 12),
      ],
    );
    final msg = buildMorningMessage(
      todayPlan: plan,
      activePlanTitle: 'Full Body Starter',
    );
    expect(msg.payload, 'plan');
    expect(msg.body, contains('2 exercises'));
    expect(msg.body, contains('Full Body Starter'));
  });

  test('morning message encourages getting started when no plan exists', () {
    final msg = buildMorningMessage(
      todayPlan: const DayPlan(exercises: []),
    );
    expect(msg.payload, 'plan');
    expect(msg.body, contains('Get started with your fitness journey'));
  });

  test('night message celebrates completed daily plan', () {
    final now = DateTime.now();
    const planned = PlannedExercise('Squat', 2, 10);
    final progress = DayProgress(
      day: dateOnly(now),
      plan: const DayPlan(isAiPlan: true, exercises: [planned]),
      exercises: const [ExerciseProgress(planned, 20)],
      sessions: [_session('Squat', 20, now)],
      extraSessions: const [],
    );
    final msg = buildNightMessage(todayProgress: progress);
    expect(msg.payload, 'progress');
    expect(msg.title, contains('crushed'));
    expect(msg.body, contains('100%'));
  });

  test('night message reports partial completion when goal is incomplete', () {
    final now = DateTime.now();
    const planned = PlannedExercise('Squat', 2, 10);
    final progress = DayProgress(
      day: dateOnly(now),
      plan: const DayPlan(isAiPlan: true, exercises: [planned]),
      exercises: const [ExerciseProgress(planned, 10)],
      sessions: [_session('Squat', 10, now)],
      extraSessions: const [],
    );
    final msg = buildNightMessage(todayProgress: progress);
    expect(msg.payload, 'progress');
    expect(msg.body, contains('50%'));
  });
}

