import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/workout/workout_state_machine.dart';

/// Spoken, sound and haptic feedback during a workout, voiced like a gym
/// coach: short, energetic callouts that vary so they don't get repetitive.
///
/// Speech uses the phone's built-in text-to-speech engine through the
/// "ai_fitness/tts" channel (see MainActivity.kt), so it needs no extra
/// packages. Where that channel is missing (iOS, tests) speech is skipped and
/// the haptic cues still work.
///
/// [voiceEnabled] switches spoken and sound cues on or off and is remembered
/// between launches. Haptics always stay on as silent feedback.
class VoiceCoach {
  static final VoiceCoach instance = VoiceCoach._internal();
  VoiceCoach._internal();

  static const _channel = MethodChannel('ai_fitness/tts');
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _prefKey = 'voice_feedback_enabled';

  /// Whether spoken feedback is on. Listen to update toggles live.
  final ValueNotifier<bool> voiceEnabled = ValueNotifier<bool>(true);

  /// Kept for older call sites: true when voice is off.
  bool get isMuted => !voiceEnabled.value;

  bool _loaded = false;
  bool _speechAvailable = true;

  // Throttling so the same cue isn't repeated every camera frame.
  final Map<String, DateTime> _lastSaid = {};
  DateTime _lastAnyWarning = DateTime.fromMillisecondsSinceEpoch(0);

  /// Loads the saved preference and warms up the speech engine. Safe to call
  /// more than once; call when a workout opens.
  Future<void> init() async {
    if (!_loaded) {
      _loaded = true;
      try {
        final saved = await _storage.read(key: _prefKey);
        if (saved != null) voiceEnabled.value = saved == 'true';
      } catch (_) {
        // Keep the default if storage is unavailable.
      }
    }
    if (voiceEnabled.value) await _invoke('init');
  }

  Future<void> setVoiceEnabled(bool value) async {
    voiceEnabled.value = value;
    HapticFeedback.selectionClick();
    if (value) {
      await _invoke('init');
      say("Coach is on. Let's work!", interrupt: true);
    } else {
      await _invoke('stop');
    }
    try {
      await _storage.write(key: _prefKey, value: '$value');
    } catch (_) {}
  }

  void toggleMute() => setVoiceEnabled(!voiceEnabled.value);

  /// Speaks [text] if voice is on. [interrupt] cuts off the current phrase
  /// (used for rep counts so they stay in time with the movement).
  void say(String text, {bool interrupt = false}) {
    if (!voiceEnabled.value || !_speechAvailable) return;
    _invoke('speak', {'text': text, 'interrupt': interrupt});
  }

  /// Says [text] at most once per [gap] for the given [key].
  void _sayThrottled(String key, String text, Duration gap,
      {bool interrupt = false}) {
    final now = DateTime.now();
    final last = _lastSaid[key];
    if (last != null && now.difference(last) < gap) return;
    _lastSaid[key] = now;
    say(text, interrupt: interrupt);
  }

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    if (!_speechAvailable) return;
    try {
      await _channel.invokeMethod(method, args);
    } on MissingPluginException {
      _speechAvailable = false; // no native speech on this platform
    } catch (_) {
      // A failed cue must never interrupt the workout.
    }
  }

  void stop() => _invoke('stop');

  // ── Coach lines ───────────────────────────────────────────────────────────

  final math.Random _rng = math.Random();
  final Map<String, String> _lastLine = {};

  /// Picks a line from [pool], never the same one twice in a row.
  String _pick(String pool, List<String> lines) {
    if (lines.length == 1) return lines.first;
    String line;
    do {
      line = lines[_rng.nextInt(lines.length)];
    } while (line == _lastLine[pool]);
    _lastLine[pool] = line;
    return line;
  }

  static const _startLines = [
    "Alright, let's work! {x}. Let's go!",
    "{x}. Time to earn it. Go!",
    "Let's get it! {x}, starting now!",
  ];
  static const _fiveLines = [
    "That's it, keep pushing!",
    'Looking strong!',
    'Nice and smooth, keep going!',
    "Good pace, don't slow down!",
  ];
  static const _tenLines = [
    "Strong work, don't stop now!",
    "That's what I'm talking about!",
    'Beast mode! Keep it coming!',
  ];
  static const _partialPrefix = [
    'Come on!',
    'More range!',
    'All the way!',
    "Don't cheat the rep!",
  ];
  static const _warnPrefix = ['Hey,', 'Watch it,', 'Form check,'];
  static const _holdLines = [
    'Hold it, hold it!',
    'Stay tight!',
    "Breathe. You've got this!",
    "Don't you drop!",
  ];
  static const _holdBrokenLines = [
    "Don't quit on me! Get back in position.",
    'Reset your form, the clock is waiting!',
  ];
  static const _setDoneLines = [
    'Great work, grab some water.',
    'Strong set! Shake it out.',
    "That's how it's done!",
  ];

  // ── Workout events ────────────────────────────────────────────────────────

  void onCountdown(int secondsLeft) => say('$secondsLeft', interrupt: true);

  void onStart(String exerciseName) {
    HapticFeedback.mediumImpact();
    say(_pick('start', _startLines).replaceAll('{x}', exerciseName),
        interrupt: true);
  }

  /// Triggered on every successful full-depth rep: speaks the count, with a
  /// callout every fifth rep.
  void onGoodRep(int repCount) {
    HapticFeedback.mediumImpact();
    if (voiceEnabled.value) SystemSound.play(SystemSoundType.click);
    if (repCount > 0 && repCount % 10 == 0) {
      say('$repCount! ${_pick('ten', _tenLines)}', interrupt: true);
    } else if (repCount > 0 && repCount % 5 == 0) {
      say('$repCount! ${_pick('five', _fiveLines)}', interrupt: true);
    } else {
      say('$repCount', interrupt: true);
    }
  }

  /// Triggered when a partial rep is detected.
  void onPartialRep([String? tip]) {
    HapticFeedback.lightImpact();
    _sayThrottled(
      'partial',
      '${_pick('partial', _partialPrefix)} ${_spoken(tip ?? 'Go deeper')}',
      const Duration(seconds: 4),
    );
  }

  /// Triggered (possibly every frame) while a form error is visible.
  void onFormWarning(String message) {
    HapticFeedback.heavyImpact();
    final now = DateTime.now();
    // At most one warning every 3 s, and the same one every 6 s.
    if (now.difference(_lastAnyWarning) < const Duration(seconds: 3)) return;
    final last = _lastSaid['warn:$message'];
    if (last != null && now.difference(last) < const Duration(seconds: 6)) {
      return;
    }
    _lastAnyWarning = now;
    _lastSaid['warn:$message'] = now;
    final text = _spoken(message);
    say('${_pick('warn', _warnPrefix)} '
        '${text.isEmpty ? text : text[0].toLowerCase() + text.substring(1)}');
  }

  /// Triggered every second of a hold (e.g. plank).
  void onHoldMilestone(int seconds) {
    if (seconds % 5 == 0) HapticFeedback.selectionClick();
    if (seconds > 0 && seconds % 10 == 0) {
      say('$seconds seconds! ${_pick('hold', _holdLines)}', interrupt: true);
    }
  }

  void onHoldBroken() => _sayThrottled('hold-break',
      _pick('hold-break', _holdBrokenLines), const Duration(seconds: 6));

  void onNotInView() => _sayThrottled(
      'not-in-view',
      'Step back, I need to see all of you.',
      const Duration(seconds: 10));

  void onExerciseSwitched(String exerciseName) =>
      say('$exerciseName. Lock in!', interrupt: true);

  /// Announces valid FSM state changes and exercise switches.
  void onWorkoutTransition({
    required WorkoutState from,
    required WorkoutState to,
    required WorkoutEvent event,
    String? exerciseName,
  }) {
    switch (event) {
      case WorkoutEvent.play:
        HapticFeedback.mediumImpact();
        if (from == WorkoutState.ready && to == WorkoutState.playing) {
          say('Workout started.', interrupt: true);
        } else if (from == WorkoutState.paused && to == WorkoutState.playing) {
          say('Workout resumed.', interrupt: true);
        }
      case WorkoutEvent.pause:
        if (from == WorkoutState.playing && to == WorkoutState.paused) {
          HapticFeedback.mediumImpact();
          say('Workout paused.', interrupt: true);
        }
      case WorkoutEvent.nextExercise:
      case WorkoutEvent.previousExercise:
        if (exerciseName != null && exerciseName.isNotEmpty) {
          HapticFeedback.selectionClick();
          say('Switching to $exerciseName.', interrupt: true);
        }
      case WorkoutEvent.complete:
        break;
    }
  }

  void onSetFinished(int reps, bool isHold) {
    if (reps == 0) {
      say("Set ended. Let's get some reps in next time!", interrupt: true);
      return;
    }
    final done = isHold
        ? 'Set done! You held for $reps seconds.'
        : 'Set done! $reps ${reps == 1 ? 'rep' : 'reps'}.';
    say('$done ${_pick('done', _setDoneLines)}', interrupt: true);
  }

  /// Cleans HUD text for speech (drops symbols the engine would read out).
  static String _spoken(String text) =>
      text.replaceAll(RegExp(r'[!°•]'), '').replaceAll(' - ', ', ').trim();
}
