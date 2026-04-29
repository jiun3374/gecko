import '../models/photo.dart';
import '../models/processing_status.dart';
import '../models/scan_session.dart';
import '../models/video.dart';
import '../services/api_service.dart';
import '../services/local_storage_service.dart';

class ScanRepository {
  final ApiService _api;
  final LocalStorageService _storage;

  ScanRepository({
    required ApiService api,
    LocalStorageService? storage,
  })  : _api = api,
        _storage = storage ?? LocalStorageService();

  /// 영상을 서버에 업로드하고 처리 작업 생성 (gs_docker POST /jobs).
  /// 전체 진행률(0.0~1.0)을 [onProgress]로 보고.
  /// 완료 시 jobId 반환.
  Future<String> createAndUploadScan({
    required ScanSession session,
    required List<Photo> photos,
    Video? video,
    void Function(double)? onProgress,
  }) async {
    // gs_docker는 영상 파일만 지원
    if (video == null) {
      throw Exception('서버에 업로드하려면 영상이 필요합니다. 영상 모드로 촬영해주세요.');
    }

    void report(double p) => onProgress?.call(p);
    report(0.0);

    final jobId = await _api.createJob(
      filePath: video.filePath,
      onProgress: (p) => report(p * 0.95),
    );
    report(1.0);

    return jobId;
  }

  /// 처리 상태 조회
  Future<ProcessingStatusResponse> checkStatus(String serverId) async {
    return _api.getProcessingStatus(serverId: serverId);
  }

  /// 모델 다운로드 → 로컬 경로 반환
  Future<String> downloadModel(String modelUrl, String scanId) async {
    final savePath = await _storage.getModelPath(scanId);
    await _api.downloadModel(
      modelUrl: modelUrl,
      savePath: savePath,
    );
    return savePath;
  }

  /// 카메라 메타데이터(JSON) 다운로드 → 로컬 경로 반환
  Future<String> downloadCameras(String camerasUrl, String scanId) async {
    final savePath = await _storage.getCamerasPath(scanId);
    await _api.downloadModel(
      modelUrl: camerasUrl,
      savePath: savePath,
    );
    return savePath;
  }
}
