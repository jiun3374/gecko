import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;
import 'package:uuid/uuid.dart';

import '../../models/capture_mode.dart';
import '../../models/scan_session.dart';
import '../../models/scan_status.dart';
import '../../services/local_storage_service.dart';

class HomeProvider extends ChangeNotifier {
  final LocalStorageService _storage = LocalStorageService();
  final Uuid _uuid = const Uuid();

  List<ScanSession> _sessions = [];
  bool _isLoading = false;

  List<ScanSession> get sessions => _sessions;
  bool get isLoading => _isLoading;

  Future<void> loadSessions() async {
    _isLoading = true;
    notifyListeners();

    try {
      _sessions = await _storage.loadSessions();
      // 최신 순 정렬
      _sessions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      // Self-heal: status가 processing인데 모델 파일이 이미 있으면 completed로 보정.
      // (앱 종료/재시작/listener 누락으로 상태 업데이트가 빠진 경우 대비)
      await _reconcilePendingSessions();
    } catch (e) {
      debugPrint('세션 로드 실패: $e');
      _sessions = [];
    }

    _isLoading = false;
    notifyListeners();
  }

  /// processing 상태 세션 중 모델 파일이 디스크에 이미 있는 것은
  /// completed로 보정한다. 변경된 세션이 있으면 SharedPreferences에 저장.
  Future<void> _reconcilePendingSessions() async {
    bool changed = false;
    for (final session in _sessions) {
      if (session.status != ScanStatus.processing) continue;

      // PLY 단일 파일 우선 확인 (WebView 뷰어가 직접 렌더링).
      // 신규 경로(.ply) → 옛 경로(.bytes — Phase 3 시절 PLY를 그 확장자로 저장) 순서.
      final dir = await _storage.getScanDirectory(session.id);
      final camerasPath = await _storage.getCamerasPath(session.id);
      String? foundModelPath;
      for (final candidate in [
        '${dir.path}/model.ply',
        '${dir.path}/model.bytes',
      ]) {
        if (await File(candidate).exists()) {
          foundModelPath = candidate;
          break;
        }
      }
      if (foundModelPath != null) {
        session.status = ScanStatus.completed;
        session.modelPath = foundModelPath;
        if (await File(camerasPath).exists()) {
          session.camerasPath = camerasPath;
        }
        changed = true;
        continue;
      }

      // GS 번들(5개 .bytes) 폴백 — WebView 뷰어에선 reject되지만 일단 status는 completed로
      if (await _storage.hasGsBundle(session.id)) {
        session.status = ScanStatus.completed;
        session.modelPath = await _storage.getGsBundleDirPath(session.id);
        if (await File(camerasPath).exists()) {
          session.camerasPath = camerasPath;
        }
        changed = true;
      }
    }
    if (changed) {
      await _storage.saveSessions(_sessions);
    }
  }

  Future<String> createSession(
    String name,
    CaptureMode mode, {
    String? projectId,
    String? stageId,
    String? recordPhase,
  }) async {
    final session = ScanSession(
      id: _uuid.v4(),
      name: name,
      createdAt: DateTime.now(),
      captureMode: mode,
      status: ScanStatus.capturing,
      projectId: projectId,
      stageId: stageId,
      recordPhase: recordPhase,
    );
    _sessions.insert(0, session);
    await _storage.saveSessions(_sessions);
    notifyListeners();
    return session.id;
  }

  Future<void> deleteSession(String scanId) async {
    _sessions.removeWhere((s) => s.id == scanId);
    await _storage.saveSessions(_sessions);
    await _storage.deleteSession(scanId);
    notifyListeners();
  }

  Future<void> updateSessionStatus(String scanId, ScanStatus status) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].status = status;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  Future<void> updateSessionPhotos(
    String scanId,
    int count,
    String? thumbnailPath,
  ) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].photoCount = count;
    if (thumbnailPath != null) {
      _sessions[idx].thumbnailPath = thumbnailPath;
    }
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  Future<void> updateSessionVideoPath(
      String scanId, String videoPath) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].videoPath = videoPath;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  Future<void> updateSessionServerId(
      String scanId, String serverId) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].serverId = serverId;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  Future<void> updateSessionUploadScanId(
      String scanId, String uploadScanId) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].uploadScanId = uploadScanId;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  /// 처리가 시작되면 이어 올리기용 ID는 더 쓰지 않는다(중단 배너·재처리 요청 방지).
  Future<void> clearSessionUploadScanId(String scanId) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].uploadScanId = null;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  Future<void> updateSessionModelPath(
      String scanId, String modelPath) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].modelPath = modelPath;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  Future<void> updateSessionCamerasPath(
      String scanId, String camerasPath) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].camerasPath = camerasPath;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  ScanSession? getSession(String scanId) {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    return idx == -1 ? null : _sessions[idx];
  }

  /// 완성된 세션을 통째로 목록에 추가/갱신한다. (디버그용 샘플 모델 주입 등)
  Future<void> addOrUpdateSession(ScanSession session) async {
    _sessions.removeWhere((s) => s.id == session.id);
    _sessions.insert(0, session);
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }
}
