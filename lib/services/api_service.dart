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

    if (kDebugMode) {
      _dio.interceptors.add(LogInterceptor(
        requestBody: true,
        responseBody: true,
      ));
    }
  }

  /// 현재 서버 base URL
  String get baseUrl => _dio.options.baseUrl;

  /// 서버 base URL 변경 (설정에서 사용)
  void updateBaseUrl(String url) {
    _dio.options.baseUrl = url;
  }

  /// 영상 파일을 업로드하고 처리 작업 생성 (gs_docker POST /jobs)
  /// 반환값: job_id
  Future<String> createJob({
    required String filePath,
    String trainer = 'gsplat',
    int fps = 5,
    int iterations = 3000,
    void Function(double)? onProgress,
  }) async {
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath),
      'trainer': trainer,
      'fps': fps.toString(),
      'iterations': iterations.toString(),
    });

    final response = await _dio.post(
      ApiConstants.jobs,
      data: formData,
      options: Options(
        sendTimeout:
            Duration(milliseconds: ApiConstants.uploadTimeout),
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
