import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/api_constants.dart';
import '../models/processing_status.dart';

class ApiService {
  late final Dio _dio;

  ApiService({String? baseUrl}) {
    _dio = Dio(BaseOptions(
      baseUrl: baseUrl ?? ApiConstants.baseUrl,
      connectTimeout:
          Duration(milliseconds: ApiConstants.connectTimeout),
      receiveTimeout:
          Duration(milliseconds: ApiConstants.receiveTimeout),
    ));

    // 디버깅용: release에서도 서버 응답 본문을 logcat에 노출.
    // multipart 본문이 길어 requestBody는 끔. responseBody만.
    _dio.interceptors.add(LogInterceptor(
      requestBody: false,
      responseBody: true,
      logPrint: (o) => debugPrint('[Dio] $o'),
    ));
  }

  /// 현재 서버 base URL
  String get baseUrl => _dio.options.baseUrl;

  /// 서버 base URL 변경 (설정에서 사용)
  void updateBaseUrl(String url) {
    _dio.options.baseUrl = url;
  }

  /// 사진 N장 업로드하고 처리 작업 생성 (gs_docker POST /jobs).
  /// 'files' 필드(복수)로 multipart에 N개 첨부.
  Future<String> createJobFromPhotos({
    required List<String> photoPaths,
    String trainer = 'gsplat',
    int iterations = 3000,
    void Function(double)? onProgress,
  }) async {
    if (photoPaths.isEmpty) {
      throw Exception('업로드할 사진이 없습니다');
    }

    final formData = FormData();
    for (final p in photoPaths) {
      formData.files.add(MapEntry('files', await MultipartFile.fromFile(p)));
    }
    formData.fields.addAll([
      MapEntry('trainer', trainer),
      MapEntry('iterations', iterations.toString()),
    ]);

    return _postJob(formData, onProgress);
  }

  /// 영상 1개 업로드하고 처리 작업 생성 (gs_docker POST /jobs).
  /// 'file' 필드(단수)로 multipart 첨부.
  Future<String> createJobFromVideo({
    required String videoPath,
    String trainer = 'gsplat',
    int fps = 5,
    int iterations = 3000,
    void Function(double)? onProgress,
  }) async {
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(videoPath),
      'trainer': trainer,
      'fps': fps.toString(),
      'iterations': iterations.toString(),
    });
    return _postJob(formData, onProgress);
  }

  /// 공통 POST + job_id 추출
  Future<String> _postJob(
      FormData formData, void Function(double)? onProgress) async {
    try {
      final response = await _dio.post(
        ApiConstants.jobs,
        data: formData,
        options: Options(
          sendTimeout: Duration(milliseconds: ApiConstants.uploadTimeout),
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
      ApiConstants.jobStatusEndpoint(serverId),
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
      onReceiveProgress: (received, total) {
        if (total > 0 && onProgress != null) {
          onProgress(received / total);
        }
      },
    );
  }
}
