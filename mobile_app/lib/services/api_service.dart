import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/config/api_config.dart';
import '../core/services/token_storage.dart';
import '../core/storage/local_database.dart';
import '../features/auth/services/auth_service.dart';

/// Exception thrown when a FastAPI call fails or returns an error status.
class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

/// Response model for `POST /coach/nutrition/log`.
class NutritionLogResult {
  final int id;
  final String itemName;
  final String itemType;
  final double quantity;
  final String unit;
  final int calories;
  final DateTime loggedAt;

  const NutritionLogResult({
    required this.id,
    required this.itemName,
    required this.itemType,
    required this.quantity,
    required this.unit,
    required this.calories,
    required this.loggedAt,
  });

  factory NutritionLogResult.fromJson(Map<String, dynamic> json) {
    return NutritionLogResult(
      id: (json['id'] as num).toInt(),
      itemName: json['item_name'] as String,
      itemType: json['item_type'] as String,
      quantity: (json['quantity'] as num).toDouble(),
      unit: json['unit'] as String,
      calories: (json['calories'] as num).toInt(),
      loggedAt: DateTime.parse(json['logged_at'] as String),
    );
  }
}

/// Exercise item inside `POST /coach/schedule/generate`.
class ScheduledExercise {
  final String exerciseName;
  final int sets;
  final int reps;
  final String estimatedDuration;

  const ScheduledExercise({
    required this.exerciseName,
    required this.sets,
    required this.reps,
    required this.estimatedDuration,
  });

  factory ScheduledExercise.fromJson(Map<String, dynamic> json) {
    return ScheduledExercise(
      exerciseName: (json['exercise_name'] ?? json['name'] ?? 'Exercise') as String,
      sets: (json['sets'] as num?)?.toInt() ?? 3,
      reps: (json['reps'] as num?)?.toInt() ?? 10,
      estimatedDuration:
          (json['estimated_duration'] ?? json['duration'] ?? '10 mins').toString(),
    );
  }
}

/// One saved set from `GET /coach/workout/logs`.
class WorkoutLogResult {
  final int id;
  final String exerciseName;
  final int? reps;
  final double? durationMinutes;
  final int? caloriesBurned;

  /// When the server saved it, converted to the phone's local time.
  final DateTime loggedAt;

  const WorkoutLogResult({
    required this.id,
    required this.exerciseName,
    required this.reps,
    required this.durationMinutes,
    required this.caloriesBurned,
    required this.loggedAt,
  });

  factory WorkoutLogResult.fromJson(Map<String, dynamic> j) => WorkoutLogResult(
        id: (j['id'] as num).toInt(),
        exerciseName: j['exercise_name'] as String,
        reps: (j['reps'] as num?)?.toInt(),
        durationMinutes: (j['duration_minutes'] as num?)?.toDouble(),
        caloriesBurned: (j['calories_burned'] as num?)?.toInt(),
        loggedAt: _parseServerTime(j['logged_at'] as String),
      );

  /// The server sends UTC; a timestamp without an offset is treated as UTC.
  static DateTime _parseServerTime(String raw) {
    final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(raw);
    return DateTime.parse(hasZone ? raw : '${raw}Z').toLocal();
  }
}

/// Response model for `POST /coach/schedule/generate` and `/coach/schedules`.
class WorkoutScheduleResult {
  final int id;
  final String scheduledDate;
  final String timeSlot;
  final String intensityLevel;
  final bool equipmentAvailable;
  final List<ScheduledExercise> exercises;
  final bool syncedToCalendar;
  final bool isActive;
  final String? planTitle;
  final String? coachNote;

  const WorkoutScheduleResult({
    required this.id,
    required this.scheduledDate,
    required this.timeSlot,
    required this.intensityLevel,
    required this.equipmentAvailable,
    required this.exercises,
    required this.syncedToCalendar,
    this.isActive = false,
    this.planTitle,
    this.coachNote,
  });

  String get displayTitle =>
      (planTitle != null && planTitle!.trim().isNotEmpty)
          ? planTitle!.trim()
          : '$intensityLevel $timeSlot Plan';

  factory WorkoutScheduleResult.fromJson(Map<String, dynamic> json) {
    final rawExercises = (json['exercises'] as List<dynamic>? ?? []);
    return WorkoutScheduleResult(
      id: (json['id'] as num).toInt(),
      scheduledDate: json['scheduled_date'] as String,
      timeSlot: json['time_slot'] as String,
      intensityLevel: json['intensity_level'] as String,
      equipmentAvailable: json['equipment_available'] as bool,
      exercises: rawExercises
          .map((e) => ScheduledExercise.fromJson(e as Map<String, dynamic>))
          .toList(),
      syncedToCalendar: json['synced_to_calendar'] as bool? ?? false,
      isActive: json['is_active'] as bool? ?? false,
      planTitle: json['plan_title'] as String?,
      coachNote: json['coach_note'] as String?,
    );
  }
}

/// Incremental SSE event emitted by `POST /coach/chat/stream`.
enum ChatStreamEventType { status, delta, done }

class ChatStreamEvent {
  final ChatStreamEventType type;
  final String text;

  const ChatStreamEvent(this.type, this.text);
}

/// One suggested meal inside `GET` and `POST /coach/nutrition/plan`.
class NutritionMealItem {
  final String mealName;
  final String description;
  final int calories;
  final int proteinG;
  final int carbsG;
  final int fatG;

  const NutritionMealItem({
    required this.mealName,
    required this.description,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  factory NutritionMealItem.fromJson(Map<String, dynamic> json) {
    return NutritionMealItem(
      mealName: (json['meal_name'] ?? 'Meal') as String,
      description: (json['description'] ?? '') as String,
      calories: (json['calories'] as num?)?.toInt() ?? 0,
      proteinG: (json['protein_g'] as num?)?.toInt() ?? 0,
      carbsG: (json['carbs_g'] as num?)?.toInt() ?? 0,
      fatG: (json['fat_g'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Response model for `GET` and `POST /coach/nutrition/plan`.
class NutritionPlanResult {
  final int id;
  final int userId;
  final int? workoutScheduleId;
  final String? workoutPlanTitle;
  final String goal;
  final String activityLevel;
  final String? dietPreference;
  final int age;
  final String sex;
  final double weightKg;
  final double heightCm;
  final int bmr;
  final int tdee;
  final int calorieTarget;
  final int proteinG;
  final int carbsG;
  final int fatG;
  final List<NutritionMealItem> meals;
  final DateTime createdAt;
  final String disclaimer;

  const NutritionPlanResult({
    required this.id,
    required this.userId,
    this.workoutScheduleId,
    this.workoutPlanTitle,
    required this.goal,
    required this.activityLevel,
    required this.dietPreference,
    required this.age,
    required this.sex,
    required this.weightKg,
    required this.heightCm,
    required this.bmr,
    required this.tdee,
    required this.calorieTarget,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.meals,
    required this.createdAt,
    required this.disclaimer,
  });

  factory NutritionPlanResult.fromJson(Map<String, dynamic> json) {
    final rawMeals = (json['meals'] as List<dynamic>? ?? []);
    return NutritionPlanResult(
      id: (json['id'] as num).toInt(),
      userId: (json['user_id'] as num).toInt(),
      workoutScheduleId: (json['workout_schedule_id'] as num?)?.toInt(),
      workoutPlanTitle: json['workout_plan_title'] as String?,
      goal: json['goal'] as String,
      activityLevel: json['activity_level'] as String,
      dietPreference: json['diet_preference'] as String?,
      age: (json['age'] as num).toInt(),
      sex: json['sex'] as String,
      weightKg: (json['weight_kg'] as num).toDouble(),
      heightCm: (json['height_cm'] as num).toDouble(),
      bmr: (json['bmr'] as num).toInt(),
      tdee: (json['tdee'] as num).toInt(),
      calorieTarget: (json['calorie_target'] as num).toInt(),
      proteinG: (json['protein_g'] as num).toInt(),
      carbsG: (json['carbs_g'] as num).toInt(),
      fatG: (json['fat_g'] as num).toInt(),
      meals: rawMeals
          .map((e) => NutritionMealItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      createdAt: WorkoutLogResult._parseServerTime(json['created_at'] as String),
      disclaimer: (json['disclaimer'] as String?) ??
          'General guidance, not medical advice; talk to a doctor or registered dietitian.',
    );
  }
}

/// Response model for `GET` / `PUT /user/profile`.
class UserProfileData {
  final bool hasProfile;
  final double? weightKg;
  final double? heightCm;
  final int? age;
  final String? sex;
  final String? activityLevel;
  final String? fitnessGoal;
  final String? medicalConditions;

  const UserProfileData({
    required this.hasProfile,
    this.weightKg,
    this.heightCm,
    this.age,
    this.sex,
    this.activityLevel,
    this.fitnessGoal,
    this.medicalConditions,
  });

  factory UserProfileData.fromJson(Map<String, dynamic> json) => UserProfileData(
        hasProfile: json['has_profile'] == true,
        weightKg: (json['weight_kg'] as num?)?.toDouble(),
        heightCm: (json['height_cm'] as num?)?.toDouble(),
        age: (json['age'] as num?)?.toInt(),
        sex: json['sex'] as String?,
        activityLevel: json['activity_level'] as String?,
        fitnessGoal: json['fitness_goal'] as String?,
        medicalConditions: json['medical_conditions'] as String?,
      );
}

/// Persisted message returned by `GET /coach/chat/history`.
class PersistedChatMessage {
  final int id;
  final String role;
  final String messageText;
  final DateTime timestamp;

  const PersistedChatMessage({
    required this.id,
    required this.role,
    required this.messageText,
    required this.timestamp,
  });

  factory PersistedChatMessage.fromJson(Map<String, dynamic> json) =>
      PersistedChatMessage(
        id: (json['id'] as num).toInt(),
        role: json['role'] as String,
        messageText: json['message_text'] as String,
        timestamp:
            WorkoutLogResult._parseServerTime(json['timestamp'] as String),
      );
}

/// Central HTTP service communicating with the FastAPI AI Coach backend.
///
/// Automatically attaches the authenticated user's JWT from [AuthService]
/// (falling back to [TokenStorage]) on every request.
class ApiService {
  static final ApiService instance = ApiService._();
  ApiService._();

  static const Duration _timeout = Duration(seconds: 20);

  /// AI endpoints can need several Gemini calls (tool use, backup model).
  /// The server gives up after 45 s (LLM_DEADLINE_SECONDS in llm_service.py)
  /// and saves nothing in that case, so this must stay above 45 s: the app
  /// then always hears the server's real answer instead of timing out first.
  static const Duration _aiTimeout = Duration(seconds: 60);

  Future<Map<String, String>> _authHeaders() async {
    final token = AuthService.instance.token ?? await TokenStorage.getToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(401, 'Not authenticated. Please log in again.');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  String _extractErrorMessage(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        if (decoded['rejection_reason'] is String &&
            (decoded['rejection_reason'] as String).isNotEmpty) {
          return decoded['rejection_reason'] as String;
        }
        if (decoded['detail'] is String &&
            (decoded['detail'] as String).isNotEmpty) {
          return decoded['detail'] as String;
        }
        if (decoded['detail'] is List && (decoded['detail'] as List).isNotEmpty) {
          final first = (decoded['detail'] as List).first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
        }
      }
    } catch (_) {
      // Ignore JSON parsing failures on error payloads.
    }
    return fallback;
  }

  /// `POST /coach/nutrition/log`
  Future<NutritionLogResult> logNutrition({
    required String item,
    required double quantity,
    required String unit,
    required String itemType,
  }) async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .post(
            Uri.parse(ApiConfig.nutritionLogUrl),
            headers: headers,
            body: jsonEncode({
              'item': item,
              'quantity': quantity,
              'unit': unit,
              'item_type': itemType,
            }),
          )
          .timeout(_aiTimeout);

      if (response.statusCode == 201 || response.statusCode == 200) {
        return NutritionLogResult.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }

      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Failed to log nutrition item.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `GET /coach/nutrition/logs` — fetches persisted food/drink entries for a day.
  Future<List<NutritionLogResult>> fetchNutritionLogs({DateTime? date}) async {
    try {
      final headers = await _authHeaders();
      final uri = date == null
          ? Uri.parse(ApiConfig.nutritionLogsUrl)
          : Uri.parse(ApiConfig.nutritionLogsUrl).replace(
              queryParameters: {'date': _isoDate(date)},
            );
      final response = await http.get(uri, headers: headers).timeout(_timeout);
      if (response.statusCode == 200) {
        final raw = jsonDecode(response.body) as List<dynamic>;
        return raw
            .map((e) => NutritionLogResult.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not load nutrition logs.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `DELETE /coach/nutrition/logs/{id}`
  Future<void> deleteNutritionLog(int logId) async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .delete(Uri.parse(ApiConfig.nutritionLogDeleteUrl(logId)),
              headers: headers)
          .timeout(_timeout);
      if (response.statusCode == 200 || response.statusCode == 404) return;
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Failed to delete nutrition entry.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `GET /coach/nutrition/plan` — returns `null` when no plan exists for the active (or specified) workout plan.
  Future<NutritionPlanResult?> fetchNutritionPlan({
    int? workoutScheduleId,
  }) async {
    try {
      final headers = await _authHeaders();
      final uri = workoutScheduleId == null
          ? Uri.parse(ApiConfig.nutritionPlanUrl)
          : Uri.parse(ApiConfig.nutritionPlanUrl).replace(
              queryParameters: {'workout_schedule_id': '$workoutScheduleId'},
            );
      final response = await http.get(uri, headers: headers).timeout(_timeout);

      if (response.statusCode == 200) {
        return NutritionPlanResult.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      if (response.statusCode == 404) {
        return null;
      }

      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not load your nutrition plan.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `GET /coach/nutrition/plans` — lists all saved nutrition plans (1 per workout plan).
  Future<List<NutritionPlanResult>> fetchAllNutritionPlans() async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .get(Uri.parse(ApiConfig.nutritionPlansUrl), headers: headers)
          .timeout(_timeout);
      if (response.statusCode == 200) {
        final raw = jsonDecode(response.body) as List<dynamic>;
        return raw
            .map((e) => NutritionPlanResult.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not load saved nutrition plans.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `POST /coach/nutrition/plan`
  Future<NutritionPlanResult> generateNutritionPlan({
    int? age,
    String? sex,
    double? weightKg,
    double? heightCm,
    String? activityLevel,
    String goal = 'maintain',
    String? dietPreference,
    int? workoutScheduleId,
  }) async {
    try {
      final headers = await _authHeaders();
      final payload = <String, dynamic>{
        if (age != null) 'age': age,
        if (sex != null) 'sex': sex,
        if (weightKg != null) 'weight_kg': weightKg,
        if (heightCm != null) 'height_cm': heightCm,
        if (activityLevel != null) 'activity_level': activityLevel,
        'goal': goal,
        if (dietPreference != null && dietPreference.trim().isNotEmpty)
          'diet_preference': dietPreference.trim(),
        if (workoutScheduleId != null) 'workout_schedule_id': workoutScheduleId,
      };

      final response = await http
          .post(
            Uri.parse(ApiConfig.nutritionPlanUrl),
            headers: headers,
            body: jsonEncode(payload),
          )
          .timeout(_aiTimeout);

      if (response.statusCode == 201 || response.statusCode == 200) {
        return NutritionPlanResult.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }

      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Failed to generate nutrition plan.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `DELETE /coach/nutrition/plan`
  Future<void> deleteNutritionPlan({int? workoutScheduleId}) async {
    try {
      final headers = await _authHeaders();
      final uri = workoutScheduleId == null
          ? Uri.parse(ApiConfig.nutritionPlanUrl)
          : Uri.parse(ApiConfig.nutritionPlanUrl).replace(
              queryParameters: {'workout_schedule_id': '$workoutScheduleId'},
            );
      final response = await http.delete(uri, headers: headers).timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 404) {
        return;
      }

      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Failed to delete nutrition plan.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `GET /user/profile`
  Future<UserProfileData> fetchUserProfile() async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .get(Uri.parse(ApiConfig.userProfileUrl), headers: headers)
          .timeout(_timeout);
      if (response.statusCode == 200) {
        return UserProfileData.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not load profile.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `PUT /user/profile`
  Future<UserProfileData> updateUserProfile({
    required double weightKg,
    required double heightCm,
    int? age,
    String? sex,
    String? activityLevel,
    String fitnessGoal = 'General fitness',
    String? medicalConditions,
  }) async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .put(
            Uri.parse(ApiConfig.userProfileUrl),
            headers: headers,
            body: jsonEncode({
              'weight_kg': weightKg,
              'height_cm': heightCm,
              if (age != null) 'age': age,
              if (sex != null) 'sex': sex,
              if (activityLevel != null) 'activity_level': activityLevel,
              'fitness_goal': fitnessGoal,
              'medical_conditions': medicalConditions,
            }),
          )
          .timeout(_timeout);
      if (response.statusCode == 200) {
        return UserProfileData.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not save profile.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `GET /coach/chat/history?limit=5`
  Future<List<PersistedChatMessage>> fetchChatHistory({int limit = 5}) async {
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(ApiConfig.chatHistoryUrl).replace(
        queryParameters: {'limit': '${limit.clamp(1, 5)}'},
      );
      final response = await http.get(uri, headers: headers).timeout(_timeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final raw = (data['messages'] as List<dynamic>? ?? []);
        return raw
            .map((e) => PersistedChatMessage.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not load chat history.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `DELETE /coach/chat/history`
  Future<int> clearChatHistory() async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .delete(Uri.parse(ApiConfig.chatHistoryUrl), headers: headers)
          .timeout(_timeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return (data['deleted_count'] as num?)?.toInt() ?? 0;
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not clear chat history.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `POST /coach/workout/log`
  ///
  /// Saves a finished camera-tracked set on the server so the AI Coach can
  /// see it in the user's workout history. Returns the server-side id.
  Future<int> logWorkout({
    required String exerciseName,
    required int totalReps,
    required int durationSeconds,
    required double caloriesBurned,
  }) async {
    if (!WorkoutSession.isValidMetrics(
      exerciseName: exerciseName,
      totalReps: totalReps,
      durationSeconds: durationSeconds,
    )) {
      throw const ApiException(400, 'This set has no valid reps or duration to save.');
    }
    final payload = <String, dynamic>{
      'exercise_name': exerciseName,
      if (totalReps > 0) 'reps': totalReps,
      if (durationSeconds > 0) 'duration_minutes': durationSeconds / 60.0,
      'calories_burned': caloriesBurned.round().clamp(0, 5000),
    };
    if (!payload.containsKey('reps') &&
        !payload.containsKey('duration_minutes')) {
      throw const ApiException(400, 'This set has no reps or duration to save.');
    }

    try {
      final headers = await _authHeaders();
      final response = await http
          .post(
            Uri.parse(ApiConfig.workoutLogUrl),
            headers: headers,
            body: jsonEncode(payload),
          )
          .timeout(_timeout);

      if (response.statusCode == 201 || response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return (data['id'] as num).toInt();
      }

      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Failed to save workout.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// `GET /coach/schedules` — saved plans between [start] and [end], oldest
  /// date first (several plans for one date come in creation order).
  Future<List<WorkoutScheduleResult>> fetchSchedules({
    required DateTime start,
    required DateTime end,
  }) async {
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(ApiConfig.schedulesUrl).replace(
        queryParameters: {'start': _isoDate(start), 'end': _isoDate(end)},
      );
      final response =
          await http.get(uri, headers: headers).timeout(_timeout);

      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        return list
            .map((e) =>
                WorkoutScheduleResult.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not load your workout plans.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `GET /coach/schedules?all_plans=true` — all saved plans for the signed-in user.
  Future<List<WorkoutScheduleResult>> fetchAllSchedules() async {
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(ApiConfig.schedulesUrl).replace(
        queryParameters: {'all_plans': 'true'},
      );
      final response =
          await http.get(uri, headers: headers).timeout(_timeout);

      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        return list
            .map((e) =>
                WorkoutScheduleResult.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not load your saved plans.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `PATCH /coach/schedules/{id}/activate` — marks one plan active.
  Future<WorkoutScheduleResult> activateSchedule(int scheduleId) async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .patch(
            Uri.parse(ApiConfig.scheduleActivateUrl(scheduleId)),
            headers: headers,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        return WorkoutScheduleResult.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not activate workout plan.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `DELETE /coach/schedules/{id}` — deletes a saved plan and returns new active id.
  Future<int?> deleteSchedule(int scheduleId) async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .delete(
            Uri.parse(ApiConfig.scheduleDeleteUrl(scheduleId)),
            headers: headers,
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return (data['new_active_id'] as num?)?.toInt();
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not delete workout plan.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `GET /coach/workout/logs`: the user's saved sets, newest first.
  Future<List<WorkoutLogResult>> fetchWorkoutLogs({int days = 60}) async {
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(ApiConfig.workoutLogsUrl)
          .replace(queryParameters: {'days': '$days'});
      final response =
          await http.get(uri, headers: headers).timeout(_timeout);

      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        return list
            .map((e) => WorkoutLogResult.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Could not load your workouts.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `POST /coach/schedule/generate`
  Future<WorkoutScheduleResult> generateSchedule({
    required String timeSlot,
    required String intensityLevel,
    required bool equipment,
    String? medicalDisability,
    DateTime? scheduledDate,
  }) async {
    try {
      final headers = await _authHeaders();
      final payload = <String, dynamic>{
        // The server defaults to its UTC date; send the phone's own day so a
        // plan made after local midnight lands on the right day.
        'scheduled_date': _isoDate(scheduledDate ?? DateTime.now()),
        'time_slot': timeSlot,
        'intensity_level': intensityLevel,
        'equipment': equipment,
        if (medicalDisability != null && medicalDisability.trim().isNotEmpty)
          'medical_disability': medicalDisability.trim(),
      };

      final response = await http
          .post(
            Uri.parse(ApiConfig.scheduleGenerateUrl),
            headers: headers,
            body: jsonEncode(payload),
          )
          .timeout(_aiTimeout);

      if (response.statusCode == 201 || response.statusCode == 200) {
        return WorkoutScheduleResult.fromJson(
          jsonDecode(response.body) as Map<String, dynamic>,
        );
      }

      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Failed to generate workout schedule.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `POST /coach/chat`
  Future<String> sendChatMessage(String message) async {
    try {
      final headers = await _authHeaders();
      final response = await http
          .post(
            Uri.parse(ApiConfig.chatUrl),
            headers: headers,
            body: jsonEncode({'message': message}),
          )
          .timeout(_aiTimeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return data['reply'] as String? ?? '';
      }

      throw ApiException(
        response.statusCode,
        _extractErrorMessage(response, 'Coach could not respond right now.'),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    }
  }

  /// `POST /coach/chat/stream` — streams status and token deltas over SSE.
  Stream<ChatStreamEvent> streamChatMessage(String message) async* {
    final client = http.Client();
    try {
      final headers = await _authHeaders();
      final request = http.Request('POST', Uri.parse(ApiConfig.chatStreamUrl))
        ..headers.addAll(headers)
        ..headers['Accept'] = 'text/event-stream'
        ..body = jsonEncode({'message': message});

      final streamed = await client.send(request).timeout(_aiTimeout);
      if (streamed.statusCode != 200) {
        final rawBody = await streamed.stream.bytesToString();
        final fakeRes = http.Response(rawBody, streamed.statusCode);
        throw ApiException(
          streamed.statusCode,
          _extractErrorMessage(fakeRes, 'Coach could not respond right now.'),
        );
      }

      await for (final line in streamed.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty) continue;
        final data = jsonDecode(payload) as Map<String, dynamic>;
        final type = data['type'] as String? ?? '';
        if (type == 'status') {
          yield ChatStreamEvent(
            ChatStreamEventType.status,
            data['text'] as String? ?? '',
          );
        } else if (type == 'delta') {
          yield ChatStreamEvent(
            ChatStreamEventType.delta,
            data['text'] as String? ?? '',
          );
        } else if (type == 'done') {
          yield ChatStreamEvent(
            ChatStreamEventType.done,
            data['reply'] as String? ?? '',
          );
        } else if (type == 'error') {
          throw ApiException(
            503,
            data['detail'] as String? ?? 'Coach could not respond right now.',
          );
        }
      }
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(408, 'Request timed out. Check your connection.');
    } catch (e) {
      throw ApiException(500, 'Network error: $e');
    } finally {
      client.close();
    }
  }
}

