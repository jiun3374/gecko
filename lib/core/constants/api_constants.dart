/// 서버 API 관련 상수
abstract class ApiConstants {
  // 개발 서버 (로컬)
  static const String devBaseUrl = 'http://localhost:8000/v1';

  // 운영 서버 (추후 변경)
  static const String prodBaseUrl = 'https://api.gecko-app.com/v1';

  // 현재 사용할 Base URL
  static const String baseUrl = devBaseUrl;

  // Endpoints
  static const String scans = '/scans';
  static String scanEndpoint(String id) => '/scans/$id';
  static String photosEndpoint(String id) => '/scans/$id/photos';
  static String videoEndpoint(String id) => '/scans/$id/video';
  static String processEndpoint(String id) => '/scans/$id/process';
  static String statusEndpoint(String id) => '/scans/$id/status';
  static String modelEndpoint(String id) => '/scans/$id/model';

  // Timeout (milliseconds)
  static const int connectTimeout = 10000;
  static const int receiveTimeout = 30000;
  static const int uploadTimeout = 300000; // 5분 (영상 업로드)
}
