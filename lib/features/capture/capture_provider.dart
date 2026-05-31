import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:uuid/uuid.dart';

import '../../models/capture_mode.dart';
import '../../models/photo.dart';
import '../../models/photo_shutter_mode.dart';
import '../../models/video.dart';
import '../../services/local_storage_service.dart';

class CaptureProvider extends ChangeNotifier {
  final LocalStorageService _storage = LocalStorageService();
  final Uuid _uuid = const Uuid();

  static const int minPhotos = 20;
  static const int maxPhotos = 150;

  /// 자동 캡처: 누적 회전이 이 값을 넘으면 한 장 찍는다 (라디안).
  static const double _autoRotationThresholdRad = math.pi / 12; // 15°

  /// 자동 캡처: 직전 캡처 후 쿨다운.
  static const Duration _autoCooldown = Duration(milliseconds: 800);

  CameraController? _controller;
  List<Photo> _photos = [];
  bool _isInitialized = false;
  bool _isCapturing = false;
  String? _errorMessage;
  String _scanId = '';

  // 셔터 모드 (수동/자동)
  PhotoShutterMode _shutterMode = PhotoShutterMode.manual;

  // 자동 캡처 상태
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  double _accumulatedRotationRad = 0.0;
  DateTime? _lastGyroEventAt;
  DateTime _lastAutoCaptureAt = DateTime.fromMillisecondsSinceEpoch(0);

  // capture 모드: photo (사진 N장) 또는 video (영상 1개)
  CaptureMode _captureMode = CaptureMode.photo;
  Video? _video;

  // 영상 녹화 상태
  bool _isRecording = false;
  DateTime? _recordingStartedAt;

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
  PhotoShutterMode get shutterMode => _shutterMode;
  bool get isAutoMode => _shutterMode == PhotoShutterMode.auto;

  Video? get video => _video;
  bool get hasVideo => _video != null;
  bool get isRecording => _isRecording;
  Duration get recordingElapsed => _recordingStartedAt == null
      ? Duration.zero
      : DateTime.now().difference(_recordingStartedAt!);

  bool get hasReachedMin => photoCount >= minPhotos;
  bool get hasReachedMax => photoCount >= maxPhotos;

  bool get canCapture {
    if (!_isInitialized || _isCapturing || _controller == null) return false;
    return !hasReachedMax;
  }

  bool get canProceed => hasReachedMin;

  void setShutterMode(PhotoShutterMode mode) {
    if (_shutterMode == mode) return;
    _shutterMode = mode;
    if (mode == PhotoShutterMode.auto) {
      _startAutoCapture();
    } else {
      _stopAutoCapture();
    }
    notifyListeners();
  }

  Future<void> initialize(String scanId,
      {CaptureMode mode = CaptureMode.photo}) async {
    _scanId = scanId;
    _captureMode = mode;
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
        ResolutionPreset.veryHigh,
        // 영상 모드면 오디오 녹음. 사진 모드는 끔.
        enableAudio: mode == CaptureMode.video,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await _controller!.initialize();
      _isInitialized = true;
      _errorMessage = null;

      if (mode == CaptureMode.photo && isAutoMode) {
        _startAutoCapture();
      }
    } catch (e) {
      _errorMessage = '카메라 초기화 실패: $e';
      _isInitialized = false;
    }
    notifyListeners();
  }

  // ── 영상 녹화 ─────────────────────────────────────────────────────
  Future<void> startVideoRecording() async {
    if (_captureMode != CaptureMode.video) return;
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

  Future<void> capturePhoto() async {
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

      if (hasReachedMax) {
        _stopAutoCapture();
      }
    } catch (e) {
      _errorMessage = '촬영 실패: $e';
    }

    _isCapturing = false;
    notifyListeners();
  }

  // ── 자동 캡처 ─────────────────────────────────────────────────────
  void _startAutoCapture() {
    if (_gyroSub != null) return;
    _accumulatedRotationRad = 0;
    _lastGyroEventAt = null;
    _gyroSub = gyroscopeEventStream().listen(
      _onGyroEvent,
      onError: (Object e) {
        debugPrint('자이로 스트림 오류: $e');
      },
    );
  }

  void _stopAutoCapture() {
    _gyroSub?.cancel();
    _gyroSub = null;
    _accumulatedRotationRad = 0;
    _lastGyroEventAt = null;
  }

  void _onGyroEvent(GyroscopeEvent event) {
    final now = DateTime.now();
    final last = _lastGyroEventAt;
    _lastGyroEventAt = now;
    if (last == null) return;

    final dt = now.difference(last).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 0.5) return; // 비정상 간격은 무시

    final omega = math.sqrt(
      event.x * event.x + event.y * event.y + event.z * event.z,
    );
    _accumulatedRotationRad += omega * dt;

    if (!canCapture) return;
    if (now.difference(_lastAutoCaptureAt) < _autoCooldown) return;
    if (_accumulatedRotationRad < _autoRotationThresholdRad) return;

    _accumulatedRotationRad = 0;
    _lastAutoCaptureAt = now;
    // ignore: discarded_futures
    capturePhoto();
  }

  Future<void> disposeCamera() async {
    _stopAutoCapture();
    final ctrl = _controller;
    _controller = null;
    _isInitialized = false;
    await ctrl?.dispose();
  }

  @override
  void dispose() {
    _stopAutoCapture();
    _controller?.dispose();
    _controller = null;
    _isInitialized = false;
    super.dispose();
  }
}
