/// 서버 API 관련 상수 (gs_docker 호환)
abstract class ApiConstants {
  // 개발 서버 (로컬)
  static const String devBaseUrl = 'http://localhost:8000';

  // 운영 서버 (고정 도메인). /v1 없이 사용 — 엔드포인트는 /jobs (gs_docker).
  static const String prodBaseUrl = 'https://api.9ecko.com';

  // 현재 사용할 Base URL (런타임에는 SharedPreferences 저장값이 우선)
  static const String baseUrl = prodBaseUrl;

  // Endpoints (gs_docker)
  static const String jobs = '/jobs'; // 영상 1개 (필드 file)
  static const String jobsImages = '/jobs/images'; // 사진 N장 (필드 files)
  static String jobStatusEndpoint(String jobId) => '/jobs/$jobId';
  static String jobLogEndpoint(String jobId) => '/jobs/$jobId/log';

  // 학습 iterations 기본값 (서버팀 요청 15000)
  static const int defaultIterations = 15000;

  // ── 새 서버 계약 (FeatureFlags.scanApiV2) ──
  static const String scans = '/scans';
  static String scanEndpoint(String id) => '/scans/$id';
  static String scanPhotosEndpoint(String id) => '/scans/$id/photos';
  static String scanPosesEndpoint(String id) => '/scans/$id/poses';
  static String scanProcessEndpoint(String id) => '/scans/$id/process';
  static String scanStatusEndpoint(String id) => '/scans/$id/status';

  // Timeout (milliseconds)
  static const int connectTimeout = 10000;
  static const int receiveTimeout = 30000;
  static const int uploadTimeout = 600000; // 10분 (긴 영상 업로드 + 서버 응답 대기)
}
