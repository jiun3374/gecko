import 'package:flutter/foundation.dart';

/// WebView 기반 3D 뷰어 상태.
/// PLY 단일 파일을 로컬 절대 경로로 들고 있고, viewer.html이 file:// 로 로드.
class ViewerProvider extends ChangeNotifier {
  String? _modelPath;
  String? _camerasPath;
  String? _statusMessage;
  String? _errorMessage;
  bool _isModelLoaded = false;

  /// 로드 직후 진단(방향 출처·AR 걷기 정합). 몇 초 보여주고 숨긴다.
  String? _loadInfo;
  String? get loadInfo => _loadInfo;

  String? get modelPath => _modelPath;
  String? get camerasPath => _camerasPath;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  bool get isModelLoaded => _isModelLoaded;

  void loadModel(String? modelPath, {String? camerasPath}) {
    _modelPath = modelPath;
    _camerasPath = camerasPath;
    _isModelLoaded = false;
    _errorMessage = null;
    notifyListeners();
  }

  /// viewer.html이 보내는 상태 메시지 처리.
  void onViewerStatus(String message, {bool isError = false}) {
    if (isError) {
      _errorMessage = message;
    } else {
      _statusMessage = message;
      if (message.startsWith('로드 완료')) {
        _isModelLoaded = true;
        final nl = message.indexOf('\n');
        _loadInfo = nl < 0 ? null : message.substring(nl + 1);
      }
    }
    notifyListeners();
  }
}
