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

  /// 스캔 세션을 서버에 생성하고 미디어를 업로드한 뒤 처리 시작.
  /// 전체 진행률(0.0~1.0)을 [onProgress]로 보고.
  /// 완료 시 serverId 반환.
  Future<String> createAndUploadScan({
    required ScanSession session,
    required List<Photo> photos,
    Video? video,
    void Function(double)? onProgress,
  }) async {
    void report(double p) => onProgress?.call(p);

    // 1) 서버에 스캔 세션 생성
    report(0.0);
    final serverId = await _api.createScan(
      name: session.name,
      photoCount: photos.length,
      hasVideo: video != null,
    );
    report(0.05);

    // 2) 사진 업로드 (5% ~ 60%)
    if (photos.isNotEmpty) {
      final paths = photos.map((p) => p.filePath).toList();
      await _api.uploadPhotos(
        serverId: serverId,
        photoPaths: paths,
        onProgress: (p) => report(0.05 + p * 0.55),
      );
    }
    report(0.60);

    // 3) 영상 업로드 (60% ~ 90%)
    if (video != null) {
      await _api.uploadVideo(
        serverId: serverId,
        videoPath: video.filePath,
        onProgress: (p) => report(0.60 + p * 0.30),
      );
    }
    report(0.90);

    // 4) 처리 시작 요청 (90% ~ 100%)
    await _api.startProcessing(serverId: serverId);
    report(1.0);

    return serverId;
  }

  /// 처리 상태 조회
  Future<ProcessingStatusResponse> checkStatus(String serverId) async {
    return _api.getProcessingStatus(serverId: serverId);
  }

  /// PLY 모델 다운로드 → 로컬 경로 반환
  Future<String> downloadModel(String serverId, String scanId) async {
    final savePath = await _storage.getModelPath(scanId);
    await _api.downloadModel(
      serverId: serverId,
      savePath: savePath,
    );
    return savePath;
  }
}
