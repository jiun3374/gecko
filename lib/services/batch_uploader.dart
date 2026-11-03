// lib/services/batch_uploader.dart
import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../core/utils/file_name.dart';

/// 새 서버 업로드 계약 (spec §4.3). ApiService가 구현한다.
abstract class ScanUploadApi {
  Future<String> createScan();
  Future<void> uploadPhotoBatch(String scanId, List<String> photoPaths);
  Future<Set<String>> getReceivedFiles(String scanId);
  Future<void> uploadPoses(String scanId, String posesPath);
  Future<void> startProcessing(String scanId, {required int iterations});
}

/// 사진을 배치로 나눠 올리고, 끊기면 이어 올린다.
/// - 네트워크 오류·5xx: 1s, 2s, 4s 백오프로 최대 [maxRetries]회 재시도
/// - 413: 배치 크기를 절반으로 줄여 계속 (1장에서도 413이면 에러)
/// - 그 밖의 4xx: 즉시 에러
class BatchUploader {
  BatchUploader({
    required this.api,
    this.batchSize = 20,
    this.maxRetries = 3,
    Future<void> Function(Duration)? delay,
  }) : _delay = delay ?? Future<void>.delayed;

  final ScanUploadApi api;
  final int batchSize;
  final int maxRetries;
  final Future<void> Function(Duration) _delay;

  Future<String> upload({
    String? existingScanId,
    required List<String> photoPaths,
    String? posesPath,
    required int iterations,
    void Function(String scanId)? onScanCreated,
    void Function(int uploaded, int total)? onProgress,
  }) async {
    var received = <String>{};
    String? resumed = existingScanId;
    if (resumed != null) {
      final id = resumed;
      try {
        received = await _retry(() => api.getReceivedFiles(id));
      } on DioException catch (e) {
        // 서버가 스캔을 잃었으면(재시작·정리) 새 스캔으로 처음부터 올린다.
        if (e.response?.statusCode != 404) rethrow;
        resumed = null;
      }
    }
    final String scanId = resumed ?? await _retry<String>(api.createScan);
    if (resumed == null) onScanCreated?.call(scanId);
    final total = photoPaths.length;
    final pending = [
      for (final p in photoPaths)
        if (!received.contains(fileNameOf(p))) p,
    ];
    var done = total - pending.length;
    onProgress?.call(done, total);

    var size = batchSize;
    var i = 0;
    while (i < pending.length) {
      final end = math.min(i + size, pending.length);
      final batch = pending.sublist(i, end);
      try {
        await _retry(() => api.uploadPhotoBatch(scanId, batch));
      } on DioException catch (e) {
        if (e.response?.statusCode == 413 && size > 1) {
          size = math.max(1, size ~/ 2);
          continue;
        }
        rethrow;
      }
      i = end;
      done += batch.length;
      onProgress?.call(done, total);
    }

    if (posesPath != null) {
      await _retry(() => api.uploadPoses(scanId, posesPath));
    }
    await _retry(() => api.startProcessing(scanId, iterations: iterations));
    return scanId;
  }

  Future<T> _retry<T>(Future<T> Function() fn) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await fn();
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        final retriable = status == null || status >= 500;
        if (!retriable || attempt >= maxRetries) rethrow;
        await _delay(Duration(seconds: 1 << attempt));
      }
    }
  }
}
