import 'package:flutter/foundation.dart';

import '../../models/viewer_mode.dart';

class ViewerProvider extends ChangeNotifier {
  // Unity export 연동 시 UnityWidgetController 사용
  dynamic _unityController;
  bool _isUnityReady = false;
  String? _modelPath;
  ViewerMode _viewerMode = ViewerMode.orbit;
  bool _isModelLoaded = false;
  String? _errorMessage;

  bool get isUnityReady => _isUnityReady;
  String? get modelPath => _modelPath;
  ViewerMode get viewerMode => _viewerMode;
  bool get isModelLoaded => _isModelLoaded;
  String? get errorMessage => _errorMessage;

  void onUnityCreated(dynamic controller) {
    _unityController = controller;
    _isUnityReady = true;
    notifyListeners();

    if (_modelPath != null) {
      _sendModelToUnity();
    }
  }

  void loadModel(String? path) {
    _modelPath = path;
    if (_isUnityReady && _modelPath != null) {
      _sendModelToUnity();
    }
    notifyListeners();
  }

  void _sendModelToUnity() {
    _unityController?.postMessage(
      'GeckoManager',
      'LoadPLYModel',
      _modelPath!,
    );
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
