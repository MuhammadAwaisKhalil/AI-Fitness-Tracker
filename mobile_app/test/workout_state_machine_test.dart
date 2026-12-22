import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/features/workout/workout_state_machine.dart';

void main() {
  group('WorkoutStateMachine', () {
    test('allows ready -> playing -> paused -> playing transitions', () {
      final transitions = <(WorkoutState, WorkoutState, WorkoutEvent, String)>[];
      final fsm = WorkoutStateMachine(
        exerciseKeys: const ['1', '2', '3'],
        onTransition: (from, to, event, key) {
          transitions.add((from, to, event, key));
        },
      );

      expect(fsm.state, WorkoutState.ready);
      expect(fsm.canTrigger(WorkoutEvent.play), isTrue);
      expect(fsm.canTrigger(WorkoutEvent.pause), isFalse);

      // ready -> playing
      expect(fsm.play(), isTrue);
      expect(fsm.state, WorkoutState.playing);

      // play while already playing is an ignored no-op
      expect(fsm.play(), isFalse);
      expect(fsm.state, WorkoutState.playing);

      // playing -> paused
      expect(fsm.pause(), isTrue);
      expect(fsm.state, WorkoutState.paused);

      // pause while already paused is an ignored no-op
      expect(fsm.pause(), isFalse);
      expect(fsm.state, WorkoutState.paused);

      // paused -> playing
      expect(fsm.play(), isTrue);
      expect(fsm.state, WorkoutState.playing);

      expect(transitions, const [
        (WorkoutState.ready, WorkoutState.playing, WorkoutEvent.play, '1'),
        (WorkoutState.playing, WorkoutState.paused, WorkoutEvent.pause, '1'),
        (WorkoutState.paused, WorkoutState.playing, WorkoutEvent.play, '1'),
      ]);

      fsm.dispose();
    });

    test('ignores pause when ready and ignores play/pause/switch when completed', () {
      var callbackCount = 0;
      final fsm = WorkoutStateMachine(
        exerciseKeys: const ['1', '2', '3'],
        onTransition: (_, __, ___, ____) => callbackCount++,
      );

      // Pause in ready is invalid
      expect(fsm.pause(), isFalse);
      expect(callbackCount, 0);

      // Complete from ready
      expect(fsm.complete(), isTrue);
      expect(fsm.state, WorkoutState.completed);
      expect(callbackCount, 1);

      // All subsequent events in completed are ignored no-ops
      expect(fsm.play(), isFalse);
      expect(fsm.pause(), isFalse);
      expect(fsm.nextExercise(), isFalse);
      expect(fsm.previousExercise(), isFalse);
      expect(fsm.complete(), isFalse);
      expect(fsm.selectExerciseByKey('2'), isFalse);
      expect(callbackCount, 1);

      fsm.dispose();
    });

    test('handles nextExercise and previousExercise across ready, playing, paused with boundary checks', () {
      final events = <(WorkoutEvent, String)>[];
      final fsm = WorkoutStateMachine(
        exerciseKeys: const ['1', '2', '3'],
        onTransition: (_, __, event, key) => events.add((event, key)),
      );

      // At first exercise (index 0): previousExercise is ignored
      expect(fsm.currentExerciseKey, '1');
      expect(fsm.hasPreviousExercise, isFalse);
      expect(fsm.previousExercise(), isFalse);

      // Allowed in ready
      expect(fsm.nextExercise(), isTrue);
      expect(fsm.currentExerciseKey, '2');

      // Allowed in playing
      expect(fsm.play(), isTrue);
      expect(fsm.nextExercise(), isTrue);
      expect(fsm.currentExerciseKey, '3');

      // At last exercise (index 2): nextExercise is ignored
      expect(fsm.hasNextExercise, isFalse);
      expect(fsm.nextExercise(), isFalse);

      // Allowed in paused
      expect(fsm.pause(), isTrue);
      expect(fsm.previousExercise(), isTrue);
      expect(fsm.currentExerciseKey, '2');

      expect(events, const [
        (WorkoutEvent.nextExercise, '2'),
        (WorkoutEvent.play, '2'),
        (WorkoutEvent.nextExercise, '3'),
        (WorkoutEvent.pause, '3'),
        (WorkoutEvent.previousExercise, '2'),
      ]);

      fsm.dispose();
    });

    test('selectExerciseByKey syncs index and ignores same-key or invalid-key calls', () {
      var calls = 0;
      final fsm = WorkoutStateMachine(
        exerciseKeys: const ['1', '2', '3'],
        onTransition: (_, __, ___, ____) => calls++,
      );

      expect(fsm.selectExerciseByKey('1'), isFalse);
      expect(fsm.selectExerciseByKey('unknown'), isFalse);
      expect(calls, 0);

      expect(fsm.selectExerciseByKey('3'), isTrue);
      expect(fsm.currentExerciseKey, '3');
      expect(fsm.exerciseIndex, 2);
      expect(calls, 1);

      fsm.dispose();
    });
  });
}

