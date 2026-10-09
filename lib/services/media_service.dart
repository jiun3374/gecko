import 'package:flutter/services.dart';

/// 스캔 사진을 폰 앨범(사진 앱)으로 복사한다. 원본(앱 전용 폴더)은 그대로.
/// Android: Pictures/Gecko/{album} 에 저장(Android 10+, 권한 불필요).
class MediaService {
  static const _channel = MethodChannel('gecko/media');

  /// 저장한 장수. 지원 안 되는 플랫폼이면 [MediaSaveException].
  Future<int> saveToAlbum(List<String> paths, {required String album}) async {
    try {
      final n = await _channel.invokeMethod<int>('saveToAlbum', {'paths': paths, 'album': album});
      return n ?? 0;
    } on PlatformException catch (e) {
      throw MediaSaveException(e.message ?? e.code);
    } on MissingPluginException {
      throw MediaSaveException('이 기기에서는 앨범 저장을 지원하지 않아요');
    }
  }
}

class MediaSaveException implements Exception {
  final String message;
  const MediaSaveException(this.message);
  @override
  String toString() => message;
}
