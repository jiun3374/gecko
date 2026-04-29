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

    // Unity에 테스트 메시지 전송
    try {
      _unityController?.postMessage('GeckoManager', 'ResetCamera', '');
      log('ResetCamera 메시지 전송 완료');
    } catch (e) {
      log('메시지 전송 실패: $e');
    }

    if (_modelPath != null) {
      _sendModelToUnity();
    }
  }

  void loadModel(String? plyPath, {String? camerasPath}) {
    _modelPath = plyPath;
    _camerasPath = camerasPath;
    if (_isUnityReady && _modelPath != null) {
      _sendModelToUnity();
    }
    notifyListeners();
  }

  void _sendModelToUnity() {
    // Unity GeckoManager.LoadModel(string)이 받을 payload는 JSON 문자열.
    // 예: {"ply":"/path/to/model.ply","cameras":"/path/to/cameras.json"}
    // cameras가 없으면 빈 문자열 또는 키 자체가 빠짐 — Unity는 둘 다 받아 처리.
    final payload = jsonEncode({
      'ply': _modelPath,
      if (_camerasPath != null) 'cameras': _camerasPath,
    });
    _unityController?.postMessage('GeckoManager', 'LoadModel', payload);
    log('LoadModel payload: $payload');
  }

  void setViewerMode(ViewerMode mode) {
    _viewerMode = mode;
    _unityController?.postMessage(
      'GeckoManager',
      'SetViewerMode',
      mode.name,
    );
    notifyListeners();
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
