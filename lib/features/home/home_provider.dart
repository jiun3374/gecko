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
    } catch (e) {
      debugPrint('세션 로드 실패: $e');
      _sessions = [];
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<String> createSession(String name, CaptureMode mode) async {
    final session = ScanSession(
      id: _uuid.v4(),
      name: name,
      createdAt: DateTime.now(),
      captureMode: mode,
      status: ScanStatus.capturing,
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

  Future<void> updateSessionModelPath(
      String scanId, String modelPath) async {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    if (idx == -1) return;
    _sessions[idx].modelPath = modelPath;
    await _storage.saveSessions(_sessions);
    notifyListeners();
  }

  ScanSession? getSession(String scanId) {
    final idx = _sessions.indexWhere((s) => s.id == scanId);
    return idx == -1 ? null : _sessions[idx];
  }
}
