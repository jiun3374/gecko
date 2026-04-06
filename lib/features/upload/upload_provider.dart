import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../models/photo.dart';
import '../../models/scan_session.dart';
import '../../models/video.dart';
import '../../repositories/scan_repository.dart';
import '../../services/local_storage_service.dart';

class UploadProvider extends ChangeNotifier {
  final LocalStorageService _storage = LocalStorageService();
  final ScanRepository? _repository;

  List<Photo> _photos = [];
  Video? _video;
  int _totalSizeBytes = 0;
  bool _isLoading = false;

  // 업로드 상태
  bool _isUploading = false;
  double _uploadProgress = 0.0;
  String? _uploadError;

  UploadProvider({ScanRepository? repository}) : _repository = repository;

  List<Photo> get photos => _photos;
  Video? get video => _video;
  bool get hasVideo => _video != null;
  int get totalSizeBytes => _totalSizeBytes;
  bool get isLoading => _isLoading;
  bool get canUpload => _photos.length >= 20 || _video != null;
  int get photoCount => _photos.length;

  bool get isUploading => _isUploading;
  double get uploadProgress => _uploadProgress;
  String? get uploadError => _uploadError;

  String get formattedSize {
    if (_totalSizeBytes < 1024 * 1024) {
      return '${(_totalSizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(_totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Set<String> _selectedPhotoIds = {}; // 선택된 사진 ID들
  Set<String> get selectedPhotoIds => _selectedPhotoIds;

  // 사진 선택 토글 함수
  void toggleSelection(String photoId) {
    if (_selectedPhotoIds.contains(photoId)) {
      _selectedPhotoIds.remove(photoId);
    } else {
      _selectedPhotoIds.add(photoId);
    }
    notifyListeners();
  }

  // 전체 선택/해제 기능 (필요시)
  void clearSelection() {
    _selectedPhotoIds.clear();
    notifyListeners();
  }

  // 메서드 이름을 loadMedia로 변경합니다.
  Future<void> loadMedia(String scanId) async {
    _isLoading = true;
    notifyListeners();

    // 사진, 영상, 전체 용량을 모두 불러옵니다.
    _photos = await _storage.loadPhotos(scanId);
    _video = await _storage.loadVideo(scanId);
    _totalSizeBytes = await _storage.calculateSessionSize(scanId);

    _isLoading = false;
    notifyListeners();
  }

  Future<void> deletePhoto(String scanId, String photoId) async {
    final idx = _photos.indexWhere((p) => p.id == photoId);
    if (idx == -1) return;

    final photo = _photos[idx];
    final file = File(photo.filePath);
    if (await file.exists()) {
      final fileSize = await file.length();
      await file.delete();
      _totalSizeBytes -= fileSize;
    }

    _photos.removeAt(idx);
    await _storage.savePhotos(scanId, _photos);
    notifyListeners();
  }

  Future<void> deleteVideo(String scanId) async {
    if (_video == null) return;
    final file = File(_video!.filePath);
    if (await file.exists()) {
      final fileSize = await file.length();
      await file.delete();
      _totalSizeBytes -= fileSize;
    }
    _video = null;
    await _storage.deleteVideo(scanId);
    notifyListeners();
  }

  /// 서버에 업로드. 성공 시 serverId 반환, 실패 시 null.
  Future<String?> uploadToServer(String scanId, ScanSession session) async {
    if (_repository == null) {
      _uploadError = '서버 연결이 설정되지 않았습니다';
      notifyListeners();
      return null;
    }

    _isUploading = true;
    _uploadProgress = 0.0;
    _uploadError = null;
    notifyListeners();

    try {
      final serverId = await _repository.createAndUploadScan(
        session: session,
        photos: _photos,
        video: _video,
        onProgress: (progress) {
          _uploadProgress = progress;
          notifyListeners();
        },
      );
      _isUploading = false;
      notifyListeners();
      return serverId;
    } catch (e) {
      _uploadError = '업로드 실패: $e';
      _isUploading = false;
      notifyListeners();
      return null;
    }
  }
}
