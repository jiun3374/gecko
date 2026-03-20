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
  static const String photos = '/photos';
  static const String process = '/process';
  static const String status = '/status';
  static const String model = '/model';

  // Timeout (milliseconds)
  static const int connectTimeout = 10000;
  static const int receiveTimeout = 30000;
  static const int uploadTimeout = 120000;
}
