import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/processing_status.dart';
import '../../repositories/scan_repository.dart';

class ProcessingProvider extends ChangeNotifier {
  final ScanRepository _repository;

  Timer? _pollingTimer;
  bool _isPolling = false;
  int _consecutiveFailures = 0;

  double _progress = 0.0;
  String _stage = '';
  String? _serverMessage;
  TrainingPreview? _preview;
  String? _previewPath;
  int? _previewShownStep;
  bool _previewBusy = false;
  bool _previewViewsFetched = false;
  bool _isCompleted = false;
  bool _isFailed = false;
  String? _errorMessage;
  String? _modelPath;
  String? _camerasPath;

  static const List<String> stages = [
    'queued',
    'preprocessing',
    'training',
    'exporting',
  ];

  static const Map<String, String> stageLabels = {
    'queued': '대기 중',
    'preprocessing': '전처리',
    'training': '학습 중',
    'exporting': '모델 추출',
  };

  ProcessingProvider({required ScanRepository repository})
    : _repository = repository;

  double get progress => _progress;
  String get stage => _stage;
  String get stageLabel => stageLabels[_stage] ?? _stage;

  /// 서버 안내 문구(대기 순번·처리 PC 꺼짐 등)
  String? get serverMessage => _serverMessage;

  /// 학습 중 미리보기: 받은 PLY 로컬 경로(새 단계마다 바뀜)와 그 단계 정보
  String? get previewPath => _previewPath;
  TrainingPreview? get preview => _preview;
  int? get previewShownStep => _previewShownStep;
  bool get isCompleted => _isCompleted;
  bool get isFailed => _isFailed;
  String? get errorMessage => _errorMessage;
  String? get modelPath => _modelPath;
  String? get camerasPath => _camerasPath;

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
      _serverMessage = status.message;
      if (status.preview != null && !status.isCompleted) {
        _preview = status.preview;
        unawaited(_fetchPreview(scanId));
      }

      if (status.isCompleted) {
        stopPolling();
        // 최종 모델을 받으면 미리보기 파일은 필요 없다
        unawaited(_repository.deletePreviews(scanId).catchError((_) {}));
        // WebView 뷰어가 PLY를 직접 렌더링하므로 PLY 단일 파일을 우선 받음.
        // GS 번들(.bytes 5개)은 PLY가 없을 때만 폴백.
        if (status.modelUrl != null) {
          await _downloadModel(status.modelUrl!, scanId);
          if (!_isFailed && status.camerasUrl != null) {
            await _downloadCameras(status.camerasUrl!, scanId);
          }
          if (!_isFailed) {
            await _repository.downloadViewsIfAny(status.viewsUrl, scanId);
          }
        } else if (status.hasGsBundle) {
          await _downloadGsBundle(status, scanId);
          if (!_isFailed && status.camerasUrl != null) {
            await _downloadCameras(status.camerasUrl!, scanId);
          }
        } else {
          _isCompleted = true;
          _progress = 1.0;
        }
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

  Future<void> _downloadModel(String modelUrl, String scanId) async {
    try {
      _stage = 'downloading';
      notifyListeners();

      _modelPath = await _repository.downloadModel(modelUrl, scanId);
      _isCompleted = true;
      _progress = 1.0;
    } catch (e) {
      _isFailed = true;
      _errorMessage = '모델 다운로드 실패: $e';
    }
    notifyListeners();
  }

  Future<void> _downloadGsBundle(
    ProcessingStatusResponse status,
    String scanId,
  ) async {
    try {
      _stage = 'downloading';
      _progress = 0.0;
      notifyListeners();

      _modelPath = await _repository.downloadGsBundle(
        scanId: scanId,
        chunkUrl: status.chunkUrl!,
        colorUrl: status.colorUrl!,
        otherUrl: status.otherUrl!,
        posUrl: status.posUrl!,
        shUrl: status.shUrl!,
        onProgress: (p) {
          _progress = p;
          notifyListeners();
        },
      );
      _isCompleted = true;
      _progress = 1.0;
    } catch (e) {
      _isFailed = true;
      _errorMessage = '모델 다운로드 실패: $e';
    }
    notifyListeners();
  }

  /// 새 미리보기 단계가 있으면 받는다. 받는 중에 더 새 단계가 나오면 끝난 뒤 그것만 받는다(중간 건너뜀).
  Future<void> _fetchPreview(String scanId) async {
    if (_previewBusy) return;
    _previewBusy = true;
    try {
      while (true) {
        final p = _preview;
        if (p == null || p.step == _previewShownStep || _isCompleted || _isFailed) break;
        if (!_previewViewsFetched) {
          await _repository.downloadViewsIfAny(p.viewsUrl, scanId);
          _previewViewsFetched = true;
        }
        final path = await _repository.downloadPreview(p.url, scanId, p.step);
        _previewPath = path;
        _previewShownStep = p.step;
        notifyListeners();
        // 뷰어는 이전 단계를 이미 메모리에 올려 두었으니 파일은 새 단계만 남긴다
        unawaited(_repository.deletePreviews(scanId, keep: path).catchError((_) {}));
      }
    } catch (e) {
      debugPrint('미리보기 받기 실패(무시): $e');
    } finally {
      _previewBusy = false;
    }
  }

  /// cameras.json은 옵션이므로 실패해도 전체 실패 처리하지 않음
  Future<void> _downloadCameras(String camerasUrl, String scanId) async {
    try {
      _camerasPath = await _repository.downloadCameras(camerasUrl, scanId);
    } catch (e) {
      // 로깅만, 모델은 이미 받았으니 그대로 진행
      debugPrint('cameras 다운로드 실패 (계속 진행): $e');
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
