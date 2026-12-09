import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../models/photo.dart';
import '../../models/scan_session.dart';
import '../../models/video.dart';
import '../../models/training_options.dart';
import '../../repositories/scan_repository.dart';
import '../../services/local_storage_service.dart';
import '../../services/video_compress_service.dart';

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
  String _phaseLabel = '업로드 중'; // '영상 압축 중' | '업로드 중'
  int _uploadedPhotos = 0;
  int _totalPhotos = 0;

  /// 압축 임계값 — 이보다 큰 영상만 압축(작은 건 재인코딩 불필요).
  static const int _compressThresholdBytes = 80 * 1024 * 1024;

  UploadProvider({ScanRepository? repository}) : _repository = repository;

  List<Photo> get photos => _photos;
  Video? get video => _video;
  bool get hasVideo => _video != null;
  int get totalSizeBytes => _totalSizeBytes;
  bool get isLoading => _isLoading;
  int get photoCount => _photos.length;

  bool get isUploading => _isUploading;
  double get uploadProgress => _uploadProgress;
  String? get uploadError => _uploadError;
  String get phaseLabel => _phaseLabel;
  int get uploadedPhotos => _uploadedPhotos;
  int get totalPhotos => _totalPhotos;

  /// 진행 문구: 사진이면 "업로드 45/120장", 영상이면 "업로드 중 37%".
  String get progressLabel =>
      _totalPhotos > 0 && _phaseLabel == '업로드 중'
          ? '업로드 $_uploadedPhotos/$_totalPhotos장'
          : '$_phaseLabel ${(_uploadProgress * 100).toInt()}%';

  String get formattedSize {
    if (_totalSizeBytes < 1024 * 1024) {
      return '${(_totalSizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(_totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> loadPhotos(String scanId) async {
    _isLoading = true;
    notifyListeners();

    try {
      _photos = await _storage.loadPhotos(scanId);
      _video = await _storage.loadVideo(scanId);
      _totalSizeBytes = await _storage.calculateSessionSize(scanId);
    } catch (e) {
      _photos = [];
      _video = null;
      _totalSizeBytes = 0;
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> deletePhoto(String scanId, String photoId) async {
    final idx = _photos.indexWhere((p) => p.id == photoId);
    if (idx == -1) return;

    final photo = _photos[idx];
    try {
      final file = File(photo.filePath);
      if (await file.exists()) {
        final fileSize = await file.length();
        await file.delete();
        _totalSizeBytes -= fileSize;
      }
    } catch (_) {
      // 파일 삭제 실패해도 목록에서는 제거
    }

    _photos.removeAt(idx);
    await _storage.savePhotos(scanId, _photos);
    notifyListeners();
  }

  Future<void> deleteVideo(String scanId) async {
    if (_video == null) return;
    try {
      final file = File(_video!.filePath);
      if (await file.exists()) {
        final fileSize = await file.length();
        await file.delete();
        _totalSizeBytes -= fileSize;
      }
    } catch (_) {
      // 파일 삭제 실패해도 메타데이터는 제거
    }
    _video = null;
    await _storage.deleteVideo(scanId);
    notifyListeners();
  }

  /// 서버에 업로드. 성공 시 serverId 반환, 실패 시 null.
  Future<String?> uploadToServer(
    String scanId,
    ScanSession session, {
    void Function(String uploadScanId)? onUploadScanCreated,
    TrainingOptions? training,
  }) async {
    if (_repository == null) {
      _uploadError = '서버 연결이 설정되지 않았습니다';
      notifyListeners();
      return null;
    }

    _isUploading = true;
    _uploadProgress = 0.0;
    _uploadError = null;
    _phaseLabel = '업로드 중';
    _uploadedPhotos = 0;
    _totalPhotos = _video == null ? _photos.length : 0;
    notifyListeners();

    try {
      // 대용량 영상이면 업로드 전에 압축(600MB → 수십 MB).
      var uploadVideo = _video;
      if (_video != null) {
        final f = File(_video!.filePath);
        final size = await f.exists() ? await f.length() : 0;
        if (size > _compressThresholdBytes) {
          _phaseLabel = '영상 압축 중';
          _uploadProgress = 0.0;
          notifyListeners();
          final compressed = await VideoCompressService.compress(
            _video!.filePath,
            onProgress: (p) {
              _uploadProgress = p;
              notifyListeners();
            },
          );
          if (compressed != null) {
            uploadVideo = Video(
              id: _video!.id,
              scanId: _video!.scanId,
              filePath: compressed,
              capturedAt: _video!.capturedAt,
              durationMs: _video!.durationMs,
            );
          }
        }
      }

      _phaseLabel = '업로드 중';
      _uploadProgress = 0.0;
      notifyListeners();
      final serverId = await _repository.createAndUploadScan(
        session: session,
        photos: _photos,
        video: uploadVideo,
        training: training,
        onProgress: (progress) {
          _uploadProgress = progress;
          notifyListeners();
        },
        onPhotoProgress: (done, total) {
          _uploadedPhotos = done;
          _totalPhotos = total;
          notifyListeners();
        },
        onScanCreated: onUploadScanCreated,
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
