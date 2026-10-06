import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/scan_status.dart';
import '../repositories/scan_repository.dart';
import '../repositories/storage_repository.dart';
import '../features/home/home_provider.dart';
import '../features/projects/project_provider.dart';

/// 처리 화면을 나가서 폴링이 끊긴 "현장 스캔"을 현장 진입 시 재확인한다.
/// 서버에서 완료됐으면 모델을 받아 공정 기록으로 등록하고 Storage에 올린다.
/// → 처리 중 화면을 안 지켜도 나중에 현장 열면 모델이 들어온다.
///
/// 반환: 새로 불러온(이어붙인) 스캔 수.
Future<int> resumePendingProjectScans({
  required String projectId,
  required HomeProvider home,
  required ProjectProvider projects,
  required ScanRepository scanRepo,
}) async {
  final pending =
      home.sessions
          .where(
            (s) =>
                s.projectId == projectId &&
                s.serverId != null &&
                (s.status == ScanStatus.processing ||
                    s.status == ScanStatus.uploading),
          )
          .toList();

  var imported = 0;
  for (final s in pending) {
    try {
      final r = await scanRepo.resolveOnce(s.serverId!, s.id);
      if (r.failed) {
        await home.updateSessionStatus(s.id, ScanStatus.failed);
        continue;
      }
      if (!r.completed) continue;

      await home.updateSessionStatus(s.id, ScanStatus.completed);
      if (r.modelPath != null) {
        await home.updateSessionModelPath(s.id, r.modelPath!);
      }
      if (r.camerasPath != null) {
        await home.updateSessionCamerasPath(s.id, r.camerasPath!);
      }
      final updated = home.getSession(s.id);
      if (updated == null) continue;
      final added = await projects.importScan(updated);
      if (added) {
        imported++;
        if (r.modelPath != null) {
          _uploadToCloud(
            projects,
            projectId,
            s.id,
            r.modelPath!,
            r.camerasPath,
          );
        }
      }
    } catch (e) {
      debugPrint('스캔 이어붙이기 실패(${s.id}): $e');
    }
  }
  return imported;
}

/// 모델/카메라를 Storage에 올리고 기록에 URL 저장(백그라운드).
Future<void> _uploadToCloud(
  ProjectProvider projects,
  String projectId,
  String recordId,
  String modelPath,
  String? camerasPath,
) async {
  try {
    final storage = StorageRepository();
    final modelUrl = await storage.uploadModel(
      projectId,
      recordId,
      File(modelPath),
    );
    String? camerasUrl;
    if (camerasPath != null && File(camerasPath).existsSync()) {
      camerasUrl = await storage.uploadCameras(
        projectId,
        recordId,
        File(camerasPath),
      );
    }
    await projects.setRecordModelUrls(
      projectId,
      recordId,
      modelUrl: modelUrl,
      camerasUrl: camerasUrl,
    );
  } catch (e) {
    debugPrint('이어붙인 모델 업로드 실패: $e');
  }
}
