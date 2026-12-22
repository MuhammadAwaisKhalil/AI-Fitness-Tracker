import 'package:flutter/foundation.dart';

/// Lifecycle states of an active workout session.
enum WorkoutState {
  ready,
  playing,
  paused,
  completed,
}

/// Commands that drive [WorkoutStateMachine] from either UI buttons or gestures.
enum WorkoutEvent {
  play,
  pause,
  nextExercise,
  previousExercise,
  complete,
}

typedef WorkoutTransitionCallback = void Function(
  WorkoutState from,
  WorkoutState to,
  WorkoutEvent event,
  String exerciseKey,
);

/// Single source of truth for workout playback state and active exercise index.
///
/// Both manual buttons in `control_buttons.dart` and hand-gesture triggers in
/// `GestureService` dispatch events here so UI, HUD, rep counting, and
/// `VoiceCoach` announcements never go out of sync.
class WorkoutStateMachine {
  final List<String> exerciseKeys;
  final WorkoutTransitionCallback? onTransition;

  final ValueNotifier<WorkoutState> stateNotifier;
  final ValueNotifier<int> exerciseIndexNotifier;

  WorkoutStateMachine({
    required this.exerciseKeys,
    String? initialExerciseKey,
    WorkoutState initialState = WorkoutState.ready,
    this.onTransition,
  })  : assert(exerciseKeys.isNotEmpty, 'exerciseKeys must not be empty'),
        stateNotifier = ValueNotifier<WorkoutState>(initialState),
        exerciseIndexNotifier = ValueNotifier<int>(
          _resolveInitialIndex(exerciseKeys, initialExerciseKey),
        );

  static int _resolveInitialIndex(List<String> keys, String? initialKey) {
    if (initialKey == null) return 0;
    final idx = keys.indexOf(initialKey);
    return idx >= 0 ? idx : 0;
  }

  WorkoutState get state => stateNotifier.value;
  int get exerciseIndex => exerciseIndexNotifier.value;
  String get currentExerciseKey => exerciseKeys[exerciseIndexNotifier.value];
  bool get hasNextExercise =>
      exerciseIndexNotifier.value < exerciseKeys.length - 1;
  bool get hasPreviousExercise => exerciseIndexNotifier.value > 0;
  bool get isPlaying => stateNotifier.value == WorkoutState.playing;
  bool get isPaused => stateNotifier.value == WorkoutState.paused;

  /// Returns whether [event] would cause a valid transition in the current state.
  ///
  /// Used by `GestureService` for state-aware gating before starting a hold.
  bool canTrigger(WorkoutEvent event) {
    final current = stateNotifier.value;
    switch (event) {
      case WorkoutEvent.play:
        return current == WorkoutState.ready || current == WorkoutState.paused;
      case WorkoutEvent.pause:
        return current == WorkoutState.playing;
      case WorkoutEvent.nextExercise:
        return current != WorkoutState.completed && hasNextExercise;
      case WorkoutEvent.previousExercise:
        return current != WorkoutState.completed && hasPreviousExercise;
      case WorkoutEvent.complete:
        return current != WorkoutState.completed;
    }
  }

  /// Processes [event]. Returns `true` if a valid transition occurred, or
  /// `false` when the event is a no-op in the current state.
  bool handleEvent(WorkoutEvent event) {
    if (!canTrigger(event)) return false;

    final from = stateNotifier.value;
    var to = from;

    switch (event) {
      case WorkoutEvent.play:
        to = WorkoutState.playing;
        stateNotifier.value = to;
      case WorkoutEvent.pause:
        to = WorkoutState.paused;
        stateNotifier.value = to;
      case WorkoutEvent.nextExercise:
        exerciseIndexNotifier.value = exerciseIndexNotifier.value + 1;
      case WorkoutEvent.previousExercise:
        exerciseIndexNotifier.value = exerciseIndexNotifier.value - 1;
      case WorkoutEvent.complete:
        to = WorkoutState.completed;
        stateNotifier.value = to;
    }

    onTransition?.call(from, to, event, currentExerciseKey);
    return true;
  }

  /// Convenience wrappers for callers.
  bool play() => handleEvent(WorkoutEvent.play);
  bool pause() => handleEvent(WorkoutEvent.pause);
  bool nextExercise() => handleEvent(WorkoutEvent.nextExercise);
  bool previousExercise() => handleEvent(WorkoutEvent.previousExercise);
  bool complete() => handleEvent(WorkoutEvent.complete);

  bool togglePlayPause() =>
      isPlaying ? pause() : play();

  /// Selects an arbitrary exercise from the manual picker sheet while keeping
  /// the index and transition callbacks synchronized.
  bool selectExerciseByKey(String key) {
    if (stateNotifier.value == WorkoutState.completed) return false;
    final idx = exerciseKeys.indexOf(key);
    if (idx < 0 || idx == exerciseIndexNotifier.value) return false;

    final from = stateNotifier.value;
    final event = idx > exerciseIndexNotifier.value
        ? WorkoutEvent.nextExercise
        : WorkoutEvent.previousExercise;
    exerciseIndexNotifier.value = idx;
    onTransition?.call(from, from, event, currentExerciseKey);
    return true;
  }

  /// Restores the FSM from `completed` (or `paused`) back to `ready`/`playing`
  /// when starting another set after the summary dialog.
  void resetToState(WorkoutState nextState) {
    stateNotifier.value = nextState;
  }

  void dispose() {
    stateNotifier.dispose();
    exerciseIndexNotifier.dispose();
  }
}

