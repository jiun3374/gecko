import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';

/// Firebase Storage — 3D 모델(PLY)·카메라 메타 클라우드 공유.
/// 시공사가 업로드 → URL을 Firestore 기록에 저장 → 고객이 다운로드해서 본다.
class StorageRepository {
  final FirebaseStorage _storage;
  StorageRepository({FirebaseStorage? storage})
    : _storage = storage ?? FirebaseStorage.instance;

  Reference _modelRef(String projectId, String recordId) =>
      _storage.ref('projects/$projectId/models/$recordId.ply');
  Reference _camerasRef(String projectId, String recordId) =>
      _storage.ref('projects/$projectId/models/$recordId.cameras.json');

  /// PLY 업로드 → 다운로드 URL.
  Future<String> uploadModel(
    String projectId,
    String recordId,
    File ply,
  ) async {
    final ref = _modelRef(projectId, recordId);
    await ref.putFile(ply);
    return ref.getDownloadURL();
  }

  /// cameras.json 업로드 → 다운로드 URL.
  Future<String> uploadCameras(
    String projectId,
    String recordId,
    File cameras,
  ) async {
    final ref = _camerasRef(projectId, recordId);
    await ref.putFile(cameras);
    return ref.getDownloadURL();
  }

  /// 다운로드 URL의 파일을 로컬 [dest]로 내려받는다.
  Future<File> downloadToFile(String url, File dest) async {
    if (!await dest.parent.exists()) {
      await dest.parent.create(recursive: true);
    }
    await _storage.refFromURL(url).writeToFile(dest);
    return dest;
  }
}
