/// Central API configuration.
/// 
/// During development, point to your local FastAPI server.
/// In production, replace with your deployed backend URL.
class ApiConfig {
  // Override at build time for deployed backends:
  //   flutter build apk --release --dart-define=API_BASE_URL=https://your-api.onrender.com
  // Defaults to local LAN server for development.
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.7.37.60:8000',
  );
  
  // Auth endpoints
  static const String signupUrl = '$baseUrl/user/signup';
  static const String loginUrl = '$baseUrl/user/login';
  static const String googleLoginUrl = '$baseUrl/user/google-login';
  static const String profileUrl = '$baseUrl/user/me';
  static const String userProfileUrl = '$baseUrl/user/profile';
  static const String refreshUrl = '$baseUrl/user/refresh';

  // AI Coach endpoints
  static const String nutritionLogUrl = '$baseUrl/coach/nutrition/log';
  static const String nutritionLogsUrl = '$baseUrl/coach/nutrition/logs';
  static String nutritionLogDeleteUrl(int id) =>
      '$baseUrl/coach/nutrition/logs/$id';
  static const String nutritionPlanUrl = '$baseUrl/coach/nutrition/plan';
  static const String nutritionPlansUrl = '$baseUrl/coach/nutrition/plans';
  static const String workoutLogUrl = '$baseUrl/coach/workout/log';
  static const String workoutLogsUrl = '$baseUrl/coach/workout/logs';
  static const String scheduleGenerateUrl = '$baseUrl/coach/schedule/generate';
  static const String schedulesUrl = '$baseUrl/coach/schedules';
  static String scheduleActivateUrl(int id) =>
      '$baseUrl/coach/schedules/$id/activate';
  static String scheduleDeleteUrl(int id) => '$baseUrl/coach/schedules/$id';
  static const String chatUrl = '$baseUrl/coach/chat';
  static const String chatStreamUrl = '$baseUrl/coach/chat/stream';
  static const String chatHistoryUrl = '$baseUrl/coach/chat/history';
}
