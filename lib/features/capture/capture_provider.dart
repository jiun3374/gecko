import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/capture_mode.dart';
import '../../models/photo.dart';
import '../../models/video.dart';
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

  // 영상 촬영 관련
  CaptureMode _captureMode = CaptureMode.photo;
  bool _isRecording = false;
  Duration _recordingDuration = Duration.zero;
  Timer? _recordingTimer;
  Video? _video;

  // 루프 클로저 & 고스트 이미지
  Uint8List? _ghostImageBytes;
  bool _showLoopClosureDialog = false;

  // Getters
  CameraController? get controller => _controller;
  List<Photo> get photos => _photos;
  bool get isInitialized => _isInitialized;
  bool get isCapturing => _isCapturing;
  int get photoCount => _photos.length;
  String? get errorMessage => _errorMessage;
  String? get lastPhotoPath =>
      _photos.isNotEmpty ? _photos.last.filePath : null;

  CaptureMode get captureMode => _captureMode;
  bool get isRecording => _isRecording;
  Duration get recordingDuration => _recordingDuration;
  Video? get video => _video;
  bool get hasVideo => _video != null;

  Uint8List? get ghostImageBytes => _ghostImageBytes;
  bool get showLoopClosureDialog => _showLoopClosureDialog;

  bool get canCapture {
    if (!_isInitialized || _isCapturing || _controller == null) return false;
    if (_captureMode == CaptureMode.photo) {
      return _photos.length < maxPhotos;
    }
    return !_isRecording;
  }

  bool get canProceed => photoCount > 0 || hasVideo;

  String get recordingDurationText {
    final min = _recordingDuration.inMinutes;
    final sec = _recordingDuration.inSeconds % 60;
    return '${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  void setCaptureMode(CaptureMode mode) {
    _captureMode = mode;
  }

  Future<void> initialize(String scanId) async {
    _scanId = scanId;
    _errorMessage = null;

    _photos = await _storage.loadPhotos(scanId);
    _video = await _storage.loadVideo(scanId);

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        _errorMessage = '사용 가능한 카메라가 없습니다';
        notifyListeners();
        return;
      }

      _controller = CameraController(
        cameras.first,
        ResolutionPreset.veryHigh, // 1080p로 상향
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.jpeg,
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

  // AE/AF Lock
  Future<void> lockFocusAndExposure() async {
    if (_controller == null || !_isInitialized) return;
    try {
      await _controller!.setFocusMode(FocusMode.locked);
      await _controller!.setExposureMode(ExposureMode.locked);
    } catch (e) {
      debugPrint('AE/AF Lock 실패: $e');
    }
  }

  Future<void> unlockFocusAndExposure() async {
    if (_controller == null) return;
    try {
      await _controller!.setFocusMode(FocusMode.auto);
      await _controller!.setExposureMode(ExposureMode.auto);
    } catch (e) {
      debugPrint('AE/AF Unlock 실패: $e');
    }
  }

  // 사진 촬영
  Future<void> capturePhoto() async {
    if (_captureMode != CaptureMode.photo) return;
    if (!canCapture || _controller == null) return;

    _isCapturing = true;
    notifyListeners();

    try {
      final xFile = await _controller!.takePicture();

      final dir = await _storage.getPhotosDirectory(_scanId);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final photoNum = (_photos.length + 1).toString().padLeft(3, '0');
      final destPath = '${dir.path}/photo_$photoNum.jpg';
      await File(xFile.path).copy(destPath);

      final photo = Photo(
        id: _uuid.v4(),
        scanId: _scanId,
        filePath: destPath,
        capturedAt: DateTime.now(),
      );
      _photos.add(photo);

      await _storage.savePhotos(_scanId, _photos);
    } catch (e) {
      _errorMessage = '촬영 실패: $e';
    }

    _isCapturing = false;
    notifyListeners();
  }

  // 영상 녹화 시작
  Future<void> startVideoRecording({Uint8List? ghostBytes}) async {
    if (_captureMode != CaptureMode.video) return;
    if (_isRecording || _controller == null || !_isInitialized) return;

    try {
      await lockFocusAndExposure();
      await _controller!.startVideoRecording();

      _ghostImageBytes = ghostBytes;
      _isRecording = true;
      _recordingDuration = Duration.zero;
      _showLoopClosureDialog = false;
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        _recordingDuration += const Duration(seconds: 1);
        notifyListeners();
      });
      _errorMessage = null;
    } catch (e) {
      _errorMessage = '녹화 시작 실패: $e';
      await unlockFocusAndExposure();
    }
    notifyListeners();
  }

  // 종료 버튼 클릭 — 1분 이상이면 루프 클로저 다이얼로그
  void requestStopRecording() {
    if (!_isRecording) return;
    if (_recordingDuration.inSeconds >= 60 && _ghostImageBytes != null) {
      _showLoopClosureDialog = true;
      notifyListeners();
    } else {
      stopVideoRecording();
    }
  }

  void dismissLoopClosureDialog() {
    _showLoopClosureDialog = false;
    notifyListeners();
  }

  Future<void> stopVideoRecording() async {
    if (!_isRecording || _controller == null) return;

    _showLoopClosureDialog = false;
    _recordingTimer?.cancel();
    _recordingTimer = null;

    try {
      final xFile = await _controller!.stopVideoRecording();
      await unlockFocusAndExposure();

      final dir = await _storage.getScanDirectory(_scanId);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final destPath = '${dir.path}/video.mp4';
      await File(xFile.path).copy(destPath);

      if (_video != null) {
        final oldFile = File(_video!.filePath);
        if (await oldFile.exists()) await oldFile.delete();
      }

      _video = Video(
        id: _uuid.v4(),
        scanId: _scanId,
        filePath: destPath,
        capturedAt: DateTime.now(),
        durationMs: _recordingDuration.inMilliseconds,
      );

      await _storage.saveVideo(_scanId, _video!);
    } catch (e) {
      _errorMessage = '녹화 저장 실패: $e';
    }

    _isRecording = false;
    notifyListeners();
  }

  Future<void> deleteVideo() async {
    if (_video == null) return;
    final file = File(_video!.filePath);
    if (await file.exists()) await file.delete();
    _video = null;
    await _storage.deleteVideo(_scanId);
    notifyListeners();
  }

  Future<void> disposeCamera() async {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    final ctrl = _controller;
    _controller = null;
    _isInitialized = false;
    await ctrl?.dispose();
  }

  @override
  void dispose() {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    _controller?.dispose();
    _controller = null;
    _isInitialized = false;
    super.dispose();
  }
}
