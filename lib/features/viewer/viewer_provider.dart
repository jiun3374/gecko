import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/viewer_mode.dart';

class ViewerProvider extends ChangeNotifier {
  dynamic _unityController;
  bool _isUnityReady = false;
  String? _modelPath;
  String? _camerasPath;
  ViewerMode _viewerMode = ViewerMode.orbit;
  bool _isModelLoaded = false;
  String? _errorMessage;
  final List<String> _logs = [];

  bool get isUnityReady => _isUnityReady;
  String? get modelPath => _modelPath;
  String? get camerasPath => _camerasPath;
  ViewerMode get viewerMode => _viewerMode;
  bool get isModelLoaded => _isModelLoaded;
  String? get errorMessage => _errorMessage;
  String get debugLog => _logs.join('\n');

  void log(String msg) {
    debugPrint('[Gecko] $msg');
    _logs.add(msg);
    if (_logs.length > 20) _logs.removeAt(0);
    notifyListeners();
  }

  void onUnityCreated(dynamic controller) {
    log('onUnityCreated called: $controller');
    _unityController = controller;
    _isUnityReady = true;

    // 초기 모드 설정
    _sendViewerMode();

    // 다운로드된 외부 모델 경로가 있으면 Unity에 전달.
    // 없으면 Unity가 StreamingAssets의 번들 데이터를 그대로 사용.
    if (_modelPath != null) {
      _sendModelToUnity();
    }
  }

  void loadModel(String? modelPath, {String? camerasPath}) {
    _modelPath = modelPath;
    _camerasPath = camerasPath;
    if (_isUnityReady && _modelPath != null) {
      _sendModelToUnity();
    }
    notifyListeners();
  }

  void _sendModelToUnity() {
    // GeckoManager.LoadModel(string) payload — 외부 바이너리 모델/cameras 경로.
    // 경로가 비면 Unity는 StreamingAssets 번들 사용.
    final payload = jsonEncode({
      'model': _modelPath,
      if (_camerasPath != null) 'cameras': _camerasPath,
    });
    _unityController?.postMessage('GeckoManager', 'LoadModel', payload);
    log('LoadModel payload: $payload');
  }

  void setViewerMode(ViewerMode mode) {
    _viewerMode = mode;
    _sendViewerMode();
    notifyListeners();
  }

  void _sendViewerMode() {
    _unityController?.postMessage(
      'GeckoManager',
      'SetViewerMode',
      _viewerMode.name,
    );
  }

  void resetCamera() {
    _unityController?.postMessage('GeckoManager', 'ResetCamera', '');
  }

  void onUnityMessage(dynamic message) {
    final msg = message.toString();
    log('Unity msg: $msg');
    if (msg == 'READY') {
      _isUnityReady = true;
    } else if (msg == 'MODEL_LOADED') {
      _isModelLoaded = true;
    } else if (msg.startsWith('ERROR:')) {
      _errorMessage = msg.substring(6);
    }
    notifyListeners();
  }
}
