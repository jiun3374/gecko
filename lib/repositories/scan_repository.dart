import 'dart:io';

import '../core/constants/api_constants.dart';
import '../core/constants/feature_flags.dart';
import '../models/photo.dart';
import '../models/processing_status.dart';
import '../models/scan_session.dart';
import '../models/training_options.dart';
import '../models/video.dart';
import '../services/api_service.dart';
import '../services/batch_uploader.dart';
import '../services/local_storage_service.dart';
import '../services/poses_exporter.dart';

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
  final bool _useV2;

  ScanRepository({
    required ApiService api,
    LocalStorageService? storage,
    bool? useScanApiV2,
  })  : _api = api,
        _storage = storage ?? LocalStorageService(),
        _useV2 = useScanApiV2 ?? FeatureFlags.scanApiV2;

  /// 사진 N장 또는 영상 1개를 서버에 업로드하고 처리 작업 생성.
  /// video가 있으면 영상 모드, 없으면 사진 모드. 둘 다 비면 에러.
  /// 사진에 포즈가 있으면 poses.json을 만들어 함께 올린다.
  /// 전체 진행률(0.0~1.0)은 [onProgress], 사진 장수 진행은 [onPhotoProgress].
  /// 새 계약(scanApiV2)에서는 서버 scan_id가 생기면 [onScanCreated]로 알린다(이어 올리기용).
  /// 반환값은 상태 폴링에 쓰는 서버 ID.
  Future<String> createAndUploadScan({
    required ScanSession session,
    required List<Photo> photos,
    Video? video,
    TrainingOptions? training,
    void Function(double)? onProgress,
    void Function(int uploaded, int total)? onPhotoProgress,
    void Function(String scanId)? onScanCreated,
  }) async {
    if (video == null && photos.isEmpty) {
      throw Exception('업로드할 사진 또는 영상이 없습니다. 촬영을 먼저 진행해주세요.');
    }

    void report(double p) => onProgress?.call(p);
    report(0.0);

    final posesPath = video == null
        ? await PosesExporter.write(
            photos, await _storage.getScanDirectory(session.id))
        : null;
    final photoPaths = photos.map((p) => p.filePath).toList();

    if (_useV2 && video == null) {
      final id = await BatchUploader(api: _api).upload(
        existingScanId: session.uploadScanId,
        photoPaths: photoPaths,
        posesPath: posesPath,
        iterations: training?.iterations ?? ApiConstants.defaultIterations,
        onScanCreated: onScanCreated,
        onProgress: (done, total) {
          onPhotoProgress?.call(done, total);
          report(total == 0 ? 0 : done / total);
        },
      );
      report(1.0);
      return id;
    }

    final jobId = video != null
        ? await _api.createJobFromVideo(
            videoPath: video.filePath,
            training: training,
            onProgress: (p) => report(p * 0.95),
          )
        : await _api.createJobFromPhotos(
            photoPaths: photoPaths,
            posesPath: posesPath,
            training: training,
            onProgress: (p) {
              report(p * 0.95);
              onPhotoProgress?.call(
                  (p * photoPaths.length).floor(), photoPaths.length);
            },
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
      await downloadViewsIfAny(status.viewsUrl, scanId);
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

  /// 학습 미리보기 PLY → 스캔 폴더 preview_{step}.ply. 경로 반환.
  Future<String> downloadPreview(String url, String scanId, int step) async {
    final dir = await _storage.getScanDirectory(scanId);
    if (!await dir.exists()) await dir.create(recursive: true);
    final path = '${dir.path}/preview_$step.ply';
    await _api.downloadModel(modelUrl: url, savePath: path);
    return path;
  }

  /// 미리보기 PLY 정리(최종 모델을 받은 뒤). [keep] 은 남긴다.
  Future<void> deletePreviews(String scanId, {String? keep}) async {
    final dir = await _storage.getScanDirectory(scanId);
    if (!await dir.exists()) return;
    await for (final f in dir.list()) {
      final name = f.path.split(RegExp(r'[\\/]')).last;
      if (f is File && name.startsWith('preview_') && name.endsWith('.ply') && f.path != keep) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
  }

  /// views.json(선택) — 있으면 모델 폴더에 저장, 없거나 실패해도 무시.
  Future<void> downloadViewsIfAny(String? url, String scanId) async {
    if (url == null) return;
    try {
      await _api.downloadModel(
        modelUrl: url,
        savePath: await _storage.getViewsPath(scanId),
      );
    } catch (_) {}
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
