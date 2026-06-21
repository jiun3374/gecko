import 'package:flutter/foundation.dart';
import 'package:video_compress/video_compress.dart';

/// 업로드 전 영상 압축 — 대용량(예: 600MB)을 수십 MB로 줄여
/// 업로드 한도(프록시 100MB 등)·시간 문제를 회피한다.
class VideoCompressService {
  /// 압축된 파일 경로를 반환. 실패하면 null(호출부는 원본을 그대로 업로드).
  static Future<String?> compress(
    String path, {
    void Function(double)? onProgress,
  }) async {
    Subscription? sub;
    try {
      sub = VideoCompress.compressProgress$.subscribe(
        (p) => onProgress?.call((p / 100).clamp(0.0, 1.0)),
      );
      final info = await VideoCompress.compressVideo(
        path,
        // 3DGS 재구성에 충분하면서 용량을 크게 줄이는 균형값.
        quality: VideoQuality.MediumQuality,
        deleteOrigin: false,
        includeAudio: false,
      );
      return info?.path;
    } catch (e) {
      debugPrint('영상 압축 실패(원본 업로드로 진행): $e');
      return null;
    } finally {
      sub?.unsubscribe();
    }
  }
}
