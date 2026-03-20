import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../models/photo.dart';
import '../../services/local_storage_service.dart';

class UploadProvider extends ChangeNotifier {
  final LocalStorageService _storage = LocalStorageService();

  List<Photo> _photos = [];
  int _totalSizeBytes = 0;
  bool _isLoading = false;

  List<Photo> get photos => _photos;
  int get totalSizeBytes => _totalSizeBytes;
  bool get isLoading => _isLoading;
  int get photoCount => _photos.length;

  String get formattedSize {
    if (_totalSizeBytes < 1024 * 1024) {
      return '${(_totalSizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(_totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> loadPhotos(String scanId) async {
    _isLoading = true;
    notifyListeners();

    _photos = await _storage.loadPhotos(scanId);
    _totalSizeBytes = await _storage.calculateSessionSize(scanId);

    _isLoading = false;
    notifyListeners();
  }

  Future<void> deletePhoto(String scanId, String photoId) async {
    final idx = _photos.indexWhere((p) => p.id == photoId);
    if (idx == -1) return;

    final photo = _photos[idx];

    // 파일 삭제
    final file = File(photo.filePath);
    if (await file.exists()) {
      final fileSize = await file.length();
      await file.delete();
      _totalSizeBytes -= fileSize;
    }

    // 목록에서 제거
    _photos.removeAt(idx);
    await _storage.savePhotos(scanId, _photos);
    notifyListeners();
  }
}
