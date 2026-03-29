import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/api_constants.dart';
import '../models/processing_status.dart';

class ApiService {
  late final Dio _dio;

  ApiService() {
    _dio = Dio(BaseOptions(
      baseUrl: ApiConstants.baseUrl,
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

  /// 서버에 새 스캔 세션 생성 → serverId 반환
  Future<String> createScan({
    required String name,
    int photoCount = 0,
    bool hasVideo = false,
  }) async {
    final response = await _dio.post(
      ApiConstants.scans,
      data: {
        'name': name,
        'photo_count': photoCount,
        'has_video': hasVideo,
      },
    );
    return response.data['scan_id'] as String;
  }

  /// 사진 업로드 (multipart)
  Future<void> uploadPhotos({
    required String serverId,
    required List<String> photoPaths,
    void Function(double)? onProgress,
  }) async {
    final formData = FormData();
    for (final path in photoPaths) {
      formData.files.add(MapEntry(
        'files',
        await MultipartFile.fromFile(path),
      ));
    }

    await _dio.post(
      ApiConstants.photosEndpoint(serverId),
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
  }

  /// 영상 업로드 (multipart)
  Future<void> uploadVideo({
    required String serverId,
    required String videoPath,
    void Function(double)? onProgress,
  }) async {
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(videoPath),
    });

    await _dio.post(
      ApiConstants.videoEndpoint(serverId),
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
  }

  /// 3D 처리 시작 요청
  Future<void> startProcessing({required String serverId}) async {
    await _dio.post(ApiConstants.processEndpoint(serverId));
  }

  /// 처리 상태 조회
  Future<ProcessingStatusResponse> getProcessingStatus({
    required String serverId,
  }) async {
    final response = await _dio.get(
      ApiConstants.statusEndpoint(serverId),
    );
    return ProcessingStatusResponse.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  /// PLY 모델 파일 다운로드
  Future<void> downloadModel({
    required String serverId,
    required String savePath,
    void Function(double)? onProgress,
  }) async {
    await _dio.download(
      ApiConstants.modelEndpoint(serverId),
      savePath,
      onReceiveProgress: (received, total) {
        if (total > 0 && onProgress != null) {
          onProgress(received / total);
        }
      },
    );
  }
}
