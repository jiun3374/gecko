import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/photo.dart';
import '../../services/local_storage_service.dart';

class CaptureProvider extends ChangeNotifier {
  final LocalStorageService _storage = LocalStorageService();
  final Uuid _uuid = const Uuid();

  static const int maxPhotos = 50;

  CameraController? _controller;
  List<Photo> _photos = [];
  bool _isInitialized = false;
  bool _isCapturing = false;
  String? _errorMessage;
  String _scanId = '';

  CameraController? get controller => _controller;
  List<Photo> get photos => _photos;
  bool get isInitialized => _isInitialized;
  bool get isCapturing => _isCapturing;
  int get photoCount => _photos.length;
  bool get canCapture => _isInitialized && !_isCapturing && _photos.length < maxPhotos;
  String? get errorMessage => _errorMessage;
  String? get lastPhotoPath => _photos.isNotEmpty ? _photos.last.filePath : null;

  Future<void> initialize(String scanId) async {
    _scanId = scanId;
    _errorMessage = null;

    // 기존 사진 로드
    _photos = await _storage.loadPhotos(scanId);

    // 카메라 초기화
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        _errorMessage = '사용 가능한 카메라가 없습니다';
        notifyListeners();
        return;
      }

      _controller = CameraController(
        cameras.first,
        ResolutionPreset.high,
        enableAudio: false,
      );

      await _controller!.initialize();
      _isInitialized = true;
      _errorMessage = null;
    } catch (e) {
      _errorMessage = '카메라 초기화 실패: $e';
      _isInitialized = false;
    }
    notifyListeners();
  }

  Future<void> capturePhoto() async {
    if (!canCapture || _controller == null) return;

    _isCapturing = true;
    notifyListeners();

    try {
      final xFile = await _controller!.takePicture();

      // 파일을 앱 디렉토리로 복사
      final dir = await _storage.getPhotosDirectory(_scanId);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final photoNum = (_photos.length + 1).toString().padLeft(3, '0');
      final destPath = '${dir.path}/photo_$photoNum.jpg';
      await File(xFile.path).copy(destPath);

      // Photo 모델 생성
      final photo = Photo(
        id: _uuid.v4(),
        scanId: _scanId,
        filePath: destPath,
        capturedAt: DateTime.now(),
      );
      _photos.add(photo);

      // 저장
      await _storage.savePhotos(_scanId, _photos);
    } catch (e) {
      _errorMessage = '촬영 실패: $e';
    }

    _isCapturing = false;
    notifyListeners();
  }

  Future<void> disposeCamera() async {
    await _controller?.dispose();
    _controller = null;
    _isInitialized = false;
  }

  @override
  void dispose() {
    disposeCamera();
    super.dispose();
  }
}
