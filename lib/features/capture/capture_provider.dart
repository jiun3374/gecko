import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/video.dart';
import '../../services/local_storage_service.dart';

/// 영상 촬영 전용. 사진 촬영은 ArCaptureProvider(ARCore)가 담당한다.
class CaptureProvider extends ChangeNotifier {
  final LocalStorageService _storage = LocalStorageService();
  final Uuid _uuid = const Uuid();

  CameraController? _controller;
  bool _isInitialized = false;
  String? _errorMessage;
  String _scanId = '';
  Video? _video;
  bool _isRecording = false;
  DateTime? _recordingStartedAt;

  CameraController? get controller => _controller;
  bool get isInitialized => _isInitialized;
  String? get errorMessage => _errorMessage;
  Video? get video => _video;
  bool get hasVideo => _video != null;
  bool get isRecording => _isRecording;
  Duration get recordingElapsed =>
      _recordingStartedAt == null
          ? Duration.zero
          : DateTime.now().difference(_recordingStartedAt!);

  Future<void> initialize(String scanId) async {
    _scanId = scanId;
    _errorMessage = null;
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
        ResolutionPreset.veryHigh,
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await _controller!.initialize();
      _isInitialized = true;
    } catch (e) {
      _errorMessage = '카메라 초기화 실패: $e';
      _isInitialized = false;
    }
    notifyListeners();
  }

  Future<void> startVideoRecording() async {
    if (_isRecording || _controller == null || !_isInitialized) return;
    try {
      await _controller!.startVideoRecording();
      _isRecording = true;
      _recordingStartedAt = DateTime.now();
      _errorMessage = null;
    } catch (e) {
      _errorMessage = '녹화 시작 실패: $e';
    }
    notifyListeners();
  }

  Future<void> stopVideoRecording() async {
    if (!_isRecording || _controller == null) return;
    try {
      final xFile = await _controller!.stopVideoRecording();
      final dir = await _storage.getScanDirectory(_scanId);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final destPath = '${dir.path}/video.mp4';
      await File(xFile.path).copy(destPath);
      final video = Video(
        id: _uuid.v4(),
        scanId: _scanId,
        filePath: destPath,
        capturedAt: DateTime.now(),
        durationMs: recordingElapsed.inMilliseconds,
      );
      _video = video;
      await _storage.saveVideo(_scanId, video);
    } catch (e) {
      _errorMessage = '녹화 중지 실패: $e';
    } finally {
      _isRecording = false;
      _recordingStartedAt = null;
    }
    notifyListeners();
  }

  Future<void> disposeCamera() async {
    final ctrl = _controller;
    _controller = null;
    _isInitialized = false;
    await ctrl?.dispose();
  }

  @override
  void dispose() {
    _controller?.dispose();
    _controller = null;
    _isInitialized = false;
    super.dispose();
  }
}
