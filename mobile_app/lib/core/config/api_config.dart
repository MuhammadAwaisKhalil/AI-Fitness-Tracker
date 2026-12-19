/// Central API configuration.
/// 
/// During development, point to your local FastAPI server.
/// In production, replace with your deployed backend URL.
class ApiConfig {
  // For Android emulator use 10.0.2.2, for physical device use your PC's local IP
  // For iOS simulator use localhost
  static const String baseUrl = 'http://10.7.37.60:8000';
  
  // Auth endpoints
  static const String signupUrl = '$baseUrl/user/signup';
  static const String loginUrl = '$baseUrl/user/login';
  static const String googleLoginUrl = '$baseUrl/user/google-login';
  static const String profileUrl = '$baseUrl/user/me';

  // AI Coach endpoints
  static const String nutritionLogUrl = '$baseUrl/coach/nutrition/log';
  static const String nutritionPlanUrl = '$baseUrl/coach/nutrition/plan';
  static const String workoutLogUrl = '$baseUrl/coach/workout/log';
  static const String workoutLogsUrl = '$baseUrl/coach/workout/logs';
  static const String scheduleGenerateUrl = '$baseUrl/coach/schedule/generate';
  static const String schedulesUrl = '$baseUrl/coach/schedules';
  static String scheduleActivateUrl(int id) =>
      '$baseUrl/coach/schedules/$id/activate';
  static String scheduleDeleteUrl(int id) => '$baseUrl/coach/schedules/$id';
  static const String chatUrl = '$baseUrl/coach/chat';
  static const String chatStreamUrl = '$baseUrl/coach/chat/stream';
}
