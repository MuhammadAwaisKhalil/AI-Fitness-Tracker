import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../storage/local_database.dart';
import '../storage/plan_store.dart';

/// Structured title/body pair for a scheduled reminder.
class NotificationCopy {
  final String title;
  final String body;
  final String payload;

  const NotificationCopy({
    required this.title,
    required this.body,
    required this.payload,
  });
}

/// Builds the morning workout reminder copy from today's real plan.
NotificationCopy buildMorningMessage({
  required DayPlan todayPlan,
  String? activePlanTitle,
}) {
  if (!todayPlan.isAiPlan || todayPlan.isRestDay) {
    return const NotificationCopy(
      title: 'Ready to move today?',
      body:
          'Get started with your fitness journey — pick a quick workout or build your AI plan.',
      payload: 'plan',
    );
  }
  final count = todayPlan.exercises.length;
  final planName =
      (activePlanTitle != null && activePlanTitle.trim().isNotEmpty)
          ? activePlanTitle.trim()
          : 'your active plan';
  return NotificationCopy(
    title: 'Time to train with FitCheck',
    body:
        '$count exercise${count == 1 ? '' : 's'} lined up in $planName. Tap to view your plan.',
    payload: 'plan',
  );
}

/// Builds the nightly daily-goal summary copy from today's actual progress.
NotificationCopy buildNightMessage({required DayProgress todayProgress}) {
  final plan = todayProgress.plan;
  final sessions = todayProgress.sessions.length;

  if (!plan.isAiPlan || plan.isRestDay) {
    if (sessions > 0) {
      return NotificationCopy(
        title: 'Nice work today!',
        body:
            'You logged $sessions workout set${sessions == 1 ? '' : 's'} today. Tap to see your progress.',
        payload: 'progress',
      );
    }
    return const NotificationCopy(
      title: 'Daily check-in',
      body:
          'No workout logged today. Tomorrow is a fresh chance — tap to check your progress.',
      payload: 'progress',
    );
  }

  final pct = (todayProgress.completion * 100).round();
  if (todayProgress.completion >= 1.0) {
    return const NotificationCopy(
      title: 'Daily goal crushed!',
      body:
          'You completed 100% of today\'s FitCheck plan. Tap to see your progress.',
      payload: 'progress',
    );
  }
  return NotificationCopy(
    title: 'Daily progress check-in',
    body:
        'You hit $pct% of today\'s workout plan. Tap to see your progress and keep the streak alive.',
    payload: 'progress',
  );
}

/// Schedules local morning workout and nightly progress reminders without
/// requiring Firebase or exact-alarm permissions.
class NotificationService {
  static final NotificationService instance = NotificationService._();
  NotificationService._();

  static const int _morningId = 1001;
  static const int _nightId = 1002;
  static const String _channelId = 'fitcheck_daily_reminders';
  static const String _channelName = 'Daily Workout Reminders';
  static const String _channelDesc =
      'Morning workout plan reminders and nightly progress check-ins.';

  static const String _prefEnabled = 'notif_enabled';
  static const String _prefMorningHour = 'notif_morning_hour';
  static const String _prefMorningMinute = 'notif_morning_minute';
  static const String _prefNightHour = 'notif_night_hour';
  static const String _prefNightMinute = 'notif_night_minute';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _prefsLoaded = false;

  final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);
  final ValueNotifier<TimeOfDay> morningTime =
      ValueNotifier<TimeOfDay>(const TimeOfDay(hour: 8, minute: 0));
  final ValueNotifier<TimeOfDay> nightTime =
      ValueNotifier<TimeOfDay>(const TimeOfDay(hour: 21, minute: 0));

  /// Emits `'plan'` or `'progress'` when the user taps a reminder notification.
  final ValueNotifier<String?> pendingRoutePayload =
      ValueNotifier<String?>(null);

  Future<void> init() async {
    await _loadPrefs();
    if (_initialized || kIsWeb) return;
    try {
      tz_data.initializeTimeZones();
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: androidSettings,
          iOS: iosSettings,
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty) {
            pendingRoutePayload.value = payload;
          }
        },
      );
      _initialized = true;
      await _requestPermissions();
      await rescheduleAll();
    } catch (e) {
      debugPrint('NotificationService: init skipped ($e)');
    }
  }

  Future<void> _loadPrefs() async {
    if (_prefsLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_prefEnabled) ?? true;
      morningTime.value = TimeOfDay(
        hour: prefs.getInt(_prefMorningHour) ?? 8,
        minute: prefs.getInt(_prefMorningMinute) ?? 0,
      );
      nightTime.value = TimeOfDay(
        hour: prefs.getInt(_prefNightHour) ?? 21,
        minute: prefs.getInt(_prefNightMinute) ?? 0,
      );
      _prefsLoaded = true;
    } catch (e) {
      debugPrint('NotificationService: prefs load failed ($e)');
    }
  }

  Future<void> _requestPermissions() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('NotificationService: permission request skipped ($e)');
    }
  }

  Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefEnabled, value);
    } catch (_) {}
    if (value) {
      await _requestPermissions();
      await rescheduleAll();
    } else {
      await cancelAll();
    }
  }

  Future<void> setMorningTime(TimeOfDay time) async {
    morningTime.value = time;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefMorningHour, time.hour);
      await prefs.setInt(_prefMorningMinute, time.minute);
    } catch (_) {}
    if (enabled.value) await rescheduleAll();
  }

  Future<void> setNightTime(TimeOfDay time) async {
    nightTime.value = time;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefNightHour, time.hour);
      await prefs.setInt(_prefNightMinute, time.minute);
    } catch (_) {}
    if (enabled.value) await rescheduleAll();
  }

  Future<void> cancelAll() async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(id: _morningId);
      await _plugin.cancel(id: _nightId);
    } catch (e) {
      debugPrint('NotificationService: cancelAll failed ($e)');
    }
  }

  Future<void> rescheduleAll() async {
    if (!_initialized || !enabled.value) return;
    try {
      final now = DateTime.now();
      final sessions = await LocalDatabase.instance.getSessions();
      final todayProgress = PlanStore.instance.progressFor(now, sessions);
      final morningCopy = buildMorningMessage(
        todayPlan: todayProgress.plan,
        activePlanTitle: PlanStore.instance.activePlan?.displayTitle,
      );
      final nightCopy = buildNightMessage(todayProgress: todayProgress);

      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDesc,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
      );

      await _plugin.zonedSchedule(
        id: _morningId,
        title: morningCopy.title,
        body: morningCopy.body,
        scheduledDate: _nextInstance(morningTime.value),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: morningCopy.payload,
        matchDateTimeComponents: DateTimeComponents.time,
      );

      await _plugin.zonedSchedule(
        id: _nightId,
        title: nightCopy.title,
        body: nightCopy.body,
        scheduledDate: _nextInstance(nightTime.value),
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: nightCopy.payload,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } catch (e) {
      debugPrint('NotificationService: reschedule failed ($e)');
    }
  }

  tz.TZDateTime _nextInstance(TimeOfDay time) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }
}

