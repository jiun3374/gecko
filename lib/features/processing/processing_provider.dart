import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../repositories/scan_repository.dart';

class ProcessingProvider extends ChangeNotifier {
  final ScanRepository _repository;

  Timer? _pollingTimer;
  bool _isPolling = false;
  int _consecutiveFailures = 0;

  double _progress = 0.0;
  String _stage = '';
  bool _isCompleted = false;
  bool _isFailed = false;
  String? _errorMessage;
  String? _modelPath;

  static const List<String> stages = [
    'queued',
    'feature_extraction',
    'feature_matching',
    'sparse_reconstruction',
    'dense_reconstruction',
    'mesh_generation',
    'model_conversion',
  ];

  static const Map<String, String> stageLabels = {
    'queued': '대기 중',
    'feature_extraction': '특징점 추출',
    'feature_matching': '특징점 매칭',
    'sparse_reconstruction': '희소 재구성',
    'dense_reconstruction': '밀집 재구성',
    'mesh_generation': '메시 생성',
    'model_conversion': '모델 변환',
  };

  ProcessingProvider({required ScanRepository repository})
      : _repository = repository;

  double get progress => _progress;
  String get stage => _stage;
  String get stageLabel => stageLabels[_stage] ?? _stage;
  bool get isCompleted => _isCompleted;
  bool get isFailed => _isFailed;
  String? get errorMessage => _errorMessage;
  String? get modelPath => _modelPath;

  int get currentStageIndex {
    final idx = stages.indexOf(_stage);
    return idx == -1 ? 0 : idx;
  }

  bool isStageCompleted(int index) => index < currentStageIndex;
  bool isCurrentStage(int index) => index == currentStageIndex;

  void startPolling(String serverId, String scanId) {
    _consecutiveFailures = 0;
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _poll(serverId, scanId);
    });
    // 즉시 첫 폴링
    _poll(serverId, scanId);
  }

  Future<void> _poll(String serverId, String scanId) async {
    if (_isPolling) return;
    _isPolling = true;
    try {
      final status = await _repository.checkStatus(serverId);
      _consecutiveFailures = 0;

      _progress = status.progress;
      _stage = status.stage ?? '';

      if (status.isCompleted) {
        stopPolling();
        await _downloadModel(serverId, scanId);
      } else if (status.isFailed) {
        stopPolling();
        _isFailed = true;
        _errorMessage = status.errorMessage ?? '처리 중 오류가 발생했습니다';
      }

      notifyListeners();
    } catch (e) {
      _consecutiveFailures++;
      if (_consecutiveFailures >= 10) {
        stopPolling();
        _isFailed = true;
        _errorMessage = '서버 연결에 실패했습니다. 네트워크를 확인해주세요.';
        notifyListeners();
      }
    } finally {
      _isPolling = false;
    }
  }

  Future<void> _downloadModel(String serverId, String scanId) async {
    try {
      _stage = 'downloading';
      notifyListeners();

      _modelPath = await _repository.downloadModel(serverId, scanId);
      _isCompleted = true;
      _progress = 1.0;
    } catch (e) {
      _isFailed = true;
      _errorMessage = '모델 다운로드 실패: $e';
    }
    notifyListeners();
  }

  void stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  void retry(String serverId, String scanId) {
    _isFailed = false;
    _errorMessage = null;
    _isCompleted = false;
    notifyListeners();
    startPolling(serverId, scanId);
  }

  @override
  void dispose() {
    stopPolling();
    super.dispose();
  }
}
