import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Spoken, sound and haptic feedback during a workout.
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
      say('Voice feedback on', interrupt: true);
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

  // ── Workout events ────────────────────────────────────────────────────────

  void onCountdown(int secondsLeft) => say('$secondsLeft', interrupt: true);

  void onStart(String exerciseName) {
    HapticFeedback.mediumImpact();
    say("Go! Let's do $exerciseName", interrupt: true);
  }

  /// Triggered on every successful full-depth rep: speaks the count.
  void onGoodRep(int repCount) {
    HapticFeedback.mediumImpact();
    if (voiceEnabled.value) SystemSound.play(SystemSoundType.click);
    if (repCount > 0 && repCount % 10 == 0) {
      say('$repCount. Great work, keep it up', interrupt: true);
    } else {
      say('$repCount', interrupt: true);
    }
  }

  /// Triggered when a partial rep is detected.
  void onPartialRep([String? tip]) {
    HapticFeedback.lightImpact();
    _sayThrottled('partial', tip ?? 'Go a little deeper',
        const Duration(seconds: 4));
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
    say(_spoken(message));
  }

  /// Triggered every second of a hold (e.g. plank).
  void onHoldMilestone(int seconds) {
    if (seconds % 5 == 0) HapticFeedback.selectionClick();
    if (seconds > 0 && seconds % 10 == 0) {
      say('$seconds seconds', interrupt: true);
    }
  }

  void onHoldBroken() => _sayThrottled(
      'hold-break', 'Form lost. Re-align to keep the timer going',
      const Duration(seconds: 6));

  void onNotInView() => _sayThrottled(
      'not-in-view', 'Step back so your whole body is in view',
      const Duration(seconds: 10));

  void onExerciseSwitched(String exerciseName) =>
      say('Switched to $exerciseName', interrupt: true);

  void onSetFinished(int reps, bool isHold) => say(
        isHold
            ? 'Set complete. You held for $reps seconds'
            : 'Set complete. $reps reps',
        interrupt: true,
      );

  /// Cleans HUD text for speech (drops symbols the engine would read out).
  static String _spoken(String text) =>
      text.replaceAll(RegExp(r'[!°•]'), '').replaceAll(' - ', ', ').trim();
}
