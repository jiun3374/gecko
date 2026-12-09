import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/api_constants.dart';
import '../core/constants/feature_flags.dart';
import '../core/utils/file_name.dart';
import '../models/processing_status.dart';
import '../models/training_options.dart';
import 'batch_uploader.dart';

class ApiService implements ScanUploadApi {
  late final Dio _dio;

  /// [adapter]는 테스트에서 네트워크 대신 요청을 가로챌 때만 쓴다.
  ApiService({String? baseUrl, HttpClientAdapter? adapter}) {
    _dio = Dio(
      BaseOptions(
        baseUrl: baseUrl ?? ApiConstants.baseUrl,
        connectTimeout: Duration(milliseconds: ApiConstants.connectTimeout),
        receiveTimeout: Duration(milliseconds: ApiConstants.receiveTimeout),
      ),
    );

    if (adapter != null) _dio.httpClientAdapter = adapter;

    // 디버깅용: release에서도 서버 응답 본문을 logcat에 노출.
    // multipart 본문이 길어 requestBody는 끔. responseBody만.
    _dio.interceptors.add(
      LogInterceptor(
        requestBody: false,
        responseBody: true,
        logPrint: (o) => debugPrint('[Dio] $o'),
      ),
    );
  }

  /// 현재 서버 base URL
  String get baseUrl => _dio.options.baseUrl;

  /// 서버 base URL 변경 (설정에서 사용)
  void updateBaseUrl(String url) {
    _dio.options.baseUrl = url;
  }

  /// 사진 N장 업로드하고 처리 작업 생성 (gs_docker POST /jobs/images).
  /// 'files' 필드(복수)로 multipart에 N개 첨부. [posesPath]가 있으면 'poses' 필드로 첨부.
  Future<String> createJobFromPhotos({
    required List<String> photoPaths,
    String? posesPath,
    String trainer = 'gsplat',
    int iterations = ApiConstants.defaultIterations,
    TrainingOptions? training,
    void Function(double)? onProgress,
  }) async {
    if (photoPaths.isEmpty) {
      throw Exception('업로드할 사진이 없습니다');
    }

    final formData = FormData();
    for (final p in photoPaths) {
      formData.files.add(
        MapEntry(
          'files',
          await MultipartFile.fromFile(p, filename: fileNameOf(p)),
        ),
      );
    }
    if (posesPath != null) {
      formData.files.add(
        MapEntry(
          'poses',
          await MultipartFile.fromFile(posesPath, filename: 'poses.json'),
        ),
      );
    }
    formData.fields.addAll([
      MapEntry('trainer', trainer),
      ..._trainingFields(training, iterations).entries,
    ]);

    return _postJob(ApiConstants.jobsImages, formData, onProgress);
  }

  /// 영상 1개 업로드하고 처리 작업 생성 (gs_docker POST /jobs).
  /// 'file' 필드(단수)로 multipart 첨부.
  Future<String> createJobFromVideo({
    required String videoPath,
    String trainer = 'gsplat',
    int fps = 5,
    int iterations = ApiConstants.defaultIterations,
    TrainingOptions? training,
    void Function(double)? onProgress,
  }) async {
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(videoPath),
      'trainer': trainer,
      'fps': fps.toString(),
      ..._trainingFields(training, iterations),
    });
    return _postJob(ApiConstants.jobs, formData, onProgress);
  }

  /// 학습 옵션 폼 필드. [training]이 없으면 iterations 하나만 보낸다(서버 기본값 사용).
  static Map<String, String> _trainingFields(TrainingOptions? training, int iterations) =>
      training?.toFields() ?? {'iterations': '$iterations'};

  /// 공통 POST + job_id 추출
  Future<String> _postJob(
    String endpoint,
    FormData formData,
    void Function(double)? onProgress,
  ) async {
    try {
      final response = await _dio.post(
        endpoint,
        data: formData,
        options: Options(
          // 전송(sendTimeout)뿐 아니라, 전송 후 서버 응답 대기(receiveTimeout)도
          // 길게 줘야 함. 전역 receiveTimeout(30s)을 쓰면 긴 영상에서 서버가
          // job_id를 돌려주기 전에 타임아웃 → "서버 응답 null"이 떴음.
          sendTimeout: Duration(milliseconds: ApiConstants.uploadTimeout),
          receiveTimeout: Duration(milliseconds: ApiConstants.uploadTimeout),
        ),
        onSendProgress: (sent, total) {
          if (total > 0 && onProgress != null) {
            onProgress(sent / total);
          }
        },
      );

      final data = response.data;
      if (data is Map<String, dynamic>) {
        final jobId = data['job_id'] ?? data['id'];
        if (jobId != null) return jobId.toString();
      }
      throw Exception('서버 응답에 job_id가 없습니다: $data');
    } on DioException catch (e) {
      // 타임아웃(응답 null)인 경우: 원인을 사람이 알 수 있게.
      if (e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.connectionTimeout) {
        throw Exception(
          '업로드/서버 응답 시간 초과입니다. 영상이 너무 길거나 네트워크가 느릴 수 있어요. '
          '더 짧은 영상으로, Wi-Fi에서 다시 시도해주세요.',
        );
      }
      // 서버 거부 시 정확한 spec 진단을 위해 응답 본문을 메시지에 포함
      final status = e.response?.statusCode;
      final body = e.response?.data;
      throw Exception('서버 응답 $status: $body');
    }
  }

  /// 처리 상태 조회 (gs_docker GET /jobs/{job_id})
  Future<ProcessingStatusResponse> getProcessingStatus({
    required String serverId,
  }) async {
    final response = await _dio.get(
      FeatureFlags.scanApiV2
          ? ApiConstants.scanStatusEndpoint(serverId)
          : ApiConstants.jobStatusEndpoint(serverId),
    );
    return ProcessingStatusResponse.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  /// 모델 파일 다운로드 (URL 직접 지정)
  Future<void> downloadModel({
    required String modelUrl,
    required String savePath,
    void Function(double)? onProgress,
  }) async {
    await _dio.download(
      modelUrl,
      savePath,
      // 큰 PLY 다운로드 — 전역 receiveTimeout(30s)은 서버가 잠깐만 멈칫해도
      // 터지므로 길게(uploadTimeout) 적용.
      options: Options(
        receiveTimeout: Duration(milliseconds: ApiConstants.uploadTimeout),
      ),
      onReceiveProgress: (received, total) {
        if (total > 0 && onProgress != null) {
          onProgress(received / total);
        }
      },
    );
  }

  // ── 새 서버 계약 (FeatureFlags.scanApiV2) ─────────────────────

  Options get _longOptions => Options(
    sendTimeout: Duration(milliseconds: ApiConstants.uploadTimeout),
    receiveTimeout: Duration(milliseconds: ApiConstants.uploadTimeout),
  );

  @override
  Future<String> createScan() async {
    final res = await _dio.post(ApiConstants.scans);
    final data = res.data;
    final id = data is Map ? (data['scan_id'] ?? data['id']) : null;
    if (id == null) throw Exception('서버 응답에 scan_id가 없습니다: $data');
    return id.toString();
  }

  @override
  Future<void> uploadPhotoBatch(String scanId, List<String> photoPaths) async {
    final form = FormData();
    for (final p in photoPaths) {
      form.files.add(
        MapEntry(
          'files',
          await MultipartFile.fromFile(p, filename: fileNameOf(p)),
        ),
      );
    }
    await _dio.post(
      ApiConstants.scanPhotosEndpoint(scanId),
      data: form,
      options: _longOptions,
    );
  }

  @override
  Future<Set<String>> getReceivedFiles(String scanId) async {
    final res = await _dio.get(ApiConstants.scanEndpoint(scanId));
    final data = res.data;
    final list = data is Map ? data['received'] : null;
    return list is List ? list.map((e) => e.toString()).toSet() : <String>{};
  }

  @override
  Future<void> uploadPoses(String scanId, String posesPath) async {
    final form = FormData.fromMap({
      'file': await MultipartFile.fromFile(posesPath, filename: 'poses.json'),
    });
    await _dio.post(
      ApiConstants.scanPosesEndpoint(scanId),
      data: form,
      options: _longOptions,
    );
  }

  @override
  Future<void> startProcessing(String scanId, {required int iterations}) async {
    await _dio.post(
      ApiConstants.scanProcessEndpoint(scanId),
      data: {'iterations': iterations},
    );
  }
}
