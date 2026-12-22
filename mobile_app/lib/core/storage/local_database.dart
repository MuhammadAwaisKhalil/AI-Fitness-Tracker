import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/auth/services/auth_service.dart';
import '../../services/api_service.dart';
import 'plan_store.dart';

/// Represents a single recorded workout set.
class WorkoutSession {
  final String id;
  final String exerciseName;
  final int totalReps;
  final int goodReps;
  final int partialReps;
  final int durationSeconds;

  /// Null for sets restored from the server, which only stores reps, time
  /// and calories.
  final double? formScore;
  final double caloriesBurned;
  final DateTime timestamp;
  final String summaryFeedback;

  /// Id of the matching `workout_logs` row once uploaded, else null.
  final int? serverId;

  const WorkoutSession({
    required this.id,
    required this.exerciseName,
    required this.totalReps,
    required this.goodReps,
    required this.partialReps,
    required this.durationSeconds,
    required this.formScore,
    required this.caloriesBurned,
    required this.timestamp,
    required this.summaryFeedback,
    this.serverId,
  });

  bool get isSynced => serverId != null;

  /// True when the session reflects actual completed work:
  /// rep-based exercises require `totalReps > 0`; hold-based exercises (e.g. Plank)
  /// require `durationSeconds >= 5`.
  static bool isValidMetrics({
    required String exerciseName,
    required int totalReps,
    required int durationSeconds,
  }) {
    final isHold =
        findCatalogExercise(exerciseName)?.value.isHoldBased ?? false;
    return isHold ? durationSeconds >= 5 : totalReps > 0;
  }

  bool get hasValidWork => isValidMetrics(
        exerciseName: exerciseName,
        totalReps: totalReps,
        durationSeconds: durationSeconds,
      );

  WorkoutSession withServerId(int id) => WorkoutSession(
        id: this.id,
        exerciseName: exerciseName,
        totalReps: totalReps,
        goodReps: goodReps,
        partialReps: partialReps,
        durationSeconds: durationSeconds,
        formScore: formScore,
        caloriesBurned: caloriesBurned,
        timestamp: timestamp,
        summaryFeedback: summaryFeedback,
        serverId: id,
      );

  factory WorkoutSession.fromServer(WorkoutLogResult log) => WorkoutSession(
        id: 'srv-${log.id}',
        exerciseName: log.exerciseName,
        totalReps: log.reps ??
            // Holds (plank) are counted in seconds.
            ((log.durationMinutes ?? 0) * 60).round(),
        goodReps: log.reps ?? 0,
        partialReps: 0,
        durationSeconds: ((log.durationMinutes ?? 0) * 60).round(),
        formScore: null,
        caloriesBurned: (log.caloriesBurned ?? 0).toDouble(),
        timestamp: log.loggedAt,
        summaryFeedback: '',
        serverId: log.id,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'exerciseName': exerciseName,
        'totalReps': totalReps,
        'goodReps': goodReps,
        'partialReps': partialReps,
        'durationSeconds': durationSeconds,
        'formScore': formScore,
        'caloriesBurned': caloriesBurned,
        'timestamp': timestamp.toIso8601String(),
        'summaryFeedback': summaryFeedback,
        'serverId': serverId,
      };

  factory WorkoutSession.fromJson(Map<String, dynamic> map) => WorkoutSession(
        id: map['id'] as String,
        exerciseName: map['exerciseName'] as String,
        totalReps: (map['totalReps'] as num).toInt(),
        goodReps: (map['goodReps'] as num).toInt(),
        partialReps: (map['partialReps'] as num).toInt(),
        durationSeconds: (map['durationSeconds'] as num).toInt(),
        formScore: (map['formScore'] as num?)?.toDouble(),
        caloriesBurned: (map['caloriesBurned'] as num).toDouble(),
        timestamp: DateTime.parse(map['timestamp'] as String),
        summaryFeedback: (map['summaryFeedback'] as String?) ?? '',
        serverId: (map['serverId'] as num?)?.toInt(),
      );
}

/// Workout history for the signed-in user.
///
/// Sets are kept on the phone (per account, so they survive restarts and
/// work offline) and mirrored to the server's `workout_logs` table. On
/// [sync] the server's copy is merged in, so progress also comes back after
/// a reinstall or on another phone, and sets that failed to upload earlier
/// are retried.
class LocalDatabase {
  static final LocalDatabase instance = LocalDatabase._init();
  LocalDatabase._init();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _maxKept = 400;

  final List<WorkoutSession> _sessions = [];
  String? _loadedFor;
  Future<void>? _loading;
  Future<void>? _syncing;

  /// Bumped whenever sessions change, so open screens can refresh themselves.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Last sync failure, or null when the server copy is up to date.
  final ValueNotifier<String?> syncError = ValueNotifier<String?>(null);

  String get _account => AuthService.instance.currentEmail ?? 'guest';
  String get _key => 'workout_sessions_v2:$_account';

  /// Loads this account's saved sets from the phone (once per account).
  Future<void> _ensureLoaded() {
    if (_loadedFor == _account) return _loading ?? Future.value();
    _loadedFor = _account;
    return _loading = _readFromDisk();
  }

  Future<void> _readFromDisk() async {
    _sessions.clear();
    try {
      final raw = await _storage.read(key: _key);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        _sessions.addAll(
          list
              .map((e) => WorkoutSession.fromJson(e as Map<String, dynamic>))
              .where((s) => s.hasValidWork),
        );
        _sortNewestFirst();
      }
    } catch (e) {
      debugPrint('LocalDatabase: could not read saved sessions: $e');
    }
    revision.value++;
  }

  Future<void> _writeToDisk() async {
    try {
      final keep = _sessions.take(_maxKept).map((s) => s.toJson()).toList();
      await _storage.write(key: _key, value: jsonEncode(keep));
    } catch (e) {
      debugPrint('LocalDatabase: could not save sessions: $e');
    }
  }

  void _sortNewestFirst() =>
      _sessions.sort((a, b) => b.timestamp.compareTo(a.timestamp));

  /// Saves a finished set on the phone right away, then uploads it.
  /// Empty / 0-rep sets are rejected cleanly before touching local or server DBs.
  /// Returns null when the upload worked, or the reason it didn't (the set
  /// stays saved and is retried on the next [sync]).
  Future<String?> saveSession(WorkoutSession session) async {
    if (!session.hasValidWork) {
      return 'No valid work completed to save.';
    }
    await _ensureLoaded();
    _sessions.insert(0, session);
    revision.value++;
    await _writeToDisk();
    return _upload(session);
  }

  Future<String?> _upload(WorkoutSession s) async {
    if (!s.hasValidWork) return 'No valid work completed to save.';
    if (!AuthService.instance.isLoggedIn) return 'Not signed in';
    try {
      final id = await ApiService.instance.logWorkout(
        exerciseName: s.exerciseName,
        totalReps: s.totalReps,
        durationSeconds: s.durationSeconds,
        caloriesBurned: s.caloriesBurned,
      );
      final i = _sessions.indexWhere((x) => x.id == s.id);
      if (i >= 0) _sessions[i] = _sessions[i].withServerId(id);
      await _writeToDisk();
      revision.value++;
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Merges the server's saved sets into the local list and retries
  /// today's sets that haven't been uploaded yet. Safe to call often.
  Future<void> sync() {
    return _syncing ??= _doSync().whenComplete(() => _syncing = null);
  }

  Future<void> _doSync() async {
    await _ensureLoaded();
    if (!AuthService.instance.isLoggedIn) return;
    final account = _account;

    // Upload sets that failed earlier. The server stamps sets with the
    // upload time, so only same-day sets are retried to keep dates right.
    final today = DateTime.now();
    for (final s in List.of(_sessions)) {
      if (!s.isSynced && s.hasValidWork && _sameDay(s.timestamp, today)) {
        await _upload(s);
      }
    }

    try {
      final logs = await ApiService.instance.fetchWorkoutLogs(days: 60);
      if (account != _account) return; // signed out meanwhile
      final known = _sessions.map((s) => s.serverId).whereType<int>().toSet();
      var added = 0;
      for (final log in logs) {
        if (known.contains(log.id)) continue;
        _sessions.add(WorkoutSession.fromServer(log));
        added++;
      }
      if (added > 0) {
        _sortNewestFirst();
        await _writeToDisk();
        revision.value++;
      }
      syncError.value = null;
    } on ApiException catch (e) {
      syncError.value = e.message;
    }
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Forgets the in-memory copy on logout (the phone copy stays, per account).
  void reset() {
    _sessions.clear();
    _loadedFor = null;
    _loading = null;
    syncError.value = null;
    revision.value++;
  }

  Future<List<WorkoutSession>> getSessions() async {
    await _ensureLoaded();
    return List.unmodifiable(_sessions);
  }

  Future<int> getTotalReps() async {
    await _ensureLoaded();
    return _sessions.fold<int>(0, (sum, s) => sum + s.totalReps);
  }

  Future<double> getTotalCaloriesBurned() async {
    await _ensureLoaded();
    return _sessions.fold<double>(0, (sum, s) => sum + s.caloriesBurned);
  }

  /// Calories burned on a specific local calendar day (e.g. today).
  Future<double> getCaloriesBurnedForDate(DateTime day) async {
    await _ensureLoaded();
    return _sessions
        .where((s) => _sameDay(s.timestamp, day))
        .fold<double>(0, (sum, s) => sum + s.caloriesBurned);
  }

  /// Average form score over sets that have one (server-only sets don't).
  Future<double> getAverageFormScore() async {
    await _ensureLoaded();
    final scored = _sessions.map((s) => s.formScore).whereType<double>();
    if (scored.isEmpty) return 0.0;
    return scored.reduce((a, b) => a + b) / scored.length;
  }

  Future<Map<String, int>> getPersonalBests() async {
    await _ensureLoaded();
    final Map<String, int> prs = {};
    for (final s in _sessions) {
      if (!prs.containsKey(s.exerciseName) ||
          s.totalReps > prs[s.exerciseName]!) {
        prs[s.exerciseName] = s.totalReps;
      }
    }
    return prs;
  }
}
