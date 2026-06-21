import '../models/photo.dart';
import '../models/processing_status.dart';
import '../models/scan_session.dart';
import '../models/video.dart';
import '../services/api_service.dart';
import '../services/local_storage_service.dart';

/// resolveOnce 결과.
class ScanResolveResult {
  final bool completed;
  final bool failed;
  final String? modelPath;
  final String? camerasPath;
  const ScanResolveResult({
    this.completed = false,
    this.failed = false,
    this.modelPath,
    this.camerasPath,
  });
}

class ScanRepository {
  final ApiService _api;
  final LocalStorageService _storage;

  ScanRepository({
    required ApiService api,
    LocalStorageService? storage,
  })  : _api = api,
        _storage = storage ?? LocalStorageService();

  /// 사진 N장 또는 영상 1개를 서버에 업로드하고 처리 작업 생성.
  /// video가 있으면 영상 모드, 없으면 사진 모드. 둘 다 비면 에러.
  /// 전체 진행률(0.0~1.0)을 [onProgress]로 보고. 완료 시 jobId 반환.
  Future<String> createAndUploadScan({
    required ScanSession session,
    required List<Photo> photos,
    Video? video,
    void Function(double)? onProgress,
  }) async {
    if (video == null && photos.isEmpty) {
      throw Exception('업로드할 사진 또는 영상이 없습니다. 촬영을 먼저 진행해주세요.');
    }

    void report(double p) => onProgress?.call(p);
    report(0.0);

    final jobId = video != null
        ? await _api.createJobFromVideo(
            videoPath: video.filePath,
            onProgress: (p) => report(p * 0.95),
          )
        : await _api.createJobFromPhotos(
            photoPaths: photos.map((p) => p.filePath).toList(),
            onProgress: (p) => report(p * 0.95),
          );
    report(1.0);

    return jobId;
  }

  /// 처리 상태 조회
  Future<ProcessingStatusResponse> checkStatus(String serverId) async {
    return _api.getProcessingStatus(serverId: serverId);
  }

  /// 일회성 확인 — 완료됐으면 모델(+카메라)을 받아 경로를 돌려준다.
  /// (처리 화면을 나가서 폴링이 끊긴 스캔을 나중에 이어붙일 때 사용)
  Future<ScanResolveResult> resolveOnce(String serverId, String scanId) async {
    final status = await checkStatus(serverId);
    if (status.isFailed) return const ScanResolveResult(failed: true);
    if (!status.isCompleted) return const ScanResolveResult();
    if (status.modelUrl != null) {
      final modelPath = await downloadModel(status.modelUrl!, scanId);
      String? camerasPath;
      if (status.camerasUrl != null) {
        try {
          camerasPath = await downloadCameras(status.camerasUrl!, scanId);
        } catch (_) {}
      }
      return ScanResolveResult(
          completed: true, modelPath: modelPath, camerasPath: camerasPath);
    }
    // 모델 URL이 없으면(번들/없음) 완료만 표시.
    return const ScanResolveResult(completed: true);
  }

  /// (legacy) 단일 모델 다운로드 → 로컬 경로 반환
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

  /// Gaussian Splatting 번들(5개 .bytes) 다운로드.
  /// 전체 진행률(0.0~1.0)을 [onProgress]로 보고. 모두 받으면 디렉토리 경로 반환.
  Future<String> downloadGsBundle({
    required String scanId,
    required String chunkUrl,
    required String colorUrl,
    required String otherUrl,
    required String posUrl,
    required String shUrl,
    void Function(double)? onProgress,
  }) async {
    final files = [
      ('chunk.bytes', chunkUrl),
      ('color.bytes', colorUrl),
      ('other.bytes', otherUrl),
      ('pos.bytes', posUrl),
      ('sh.bytes', shUrl),
    ];
    final perFileWeight = 1.0 / files.length;

    for (var i = 0; i < files.length; i++) {
      final (name, url) = files[i];
      final savePath = await _storage.getGsFilePath(scanId, name);
      final baseProgress = i * perFileWeight;
      await _api.downloadModel(
        modelUrl: url,
        savePath: savePath,
        onProgress: (p) => onProgress?.call(baseProgress + p * perFileWeight),
      );
    }
    onProgress?.call(1.0);
    return await _storage.getGsBundleDirPath(scanId);
  }
}
