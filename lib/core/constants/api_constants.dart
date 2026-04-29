/// 서버 API 관련 상수 (gs_docker 호환)
abstract class ApiConstants {
  // 개발 서버 (로컬)
  static const String devBaseUrl = 'http://localhost:8000';

  // 운영 서버 (추후 변경)
  static const String prodBaseUrl = 'https://api.gecko-app.com';

  // 현재 사용할 Base URL
  static const String baseUrl = devBaseUrl;

  // Endpoints (gs_docker)
  static const String jobs = '/jobs';
  static String jobStatusEndpoint(String jobId) => '/jobs/$jobId';
  static String jobLogEndpoint(String jobId) => '/jobs/$jobId/log';

  // Timeout (milliseconds)
  static const int connectTimeout = 10000;
  static const int receiveTimeout = 30000;
  static const int uploadTimeout = 300000; // 5분 (영상 업로드)
}
