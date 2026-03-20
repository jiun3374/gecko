import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/photo.dart';
import '../models/scan_session.dart';

class LocalStorageService {
  static const _sessionsKey = 'scan_sessions';
  static String _photosKey(String scanId) => 'photos_$scanId';

  // ── Sessions ──

  Future<List<ScanSession>> loadSessions() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_sessionsKey);
    if (jsonStr == null) return [];
    try {
      final list = jsonDecode(jsonStr) as List;
      return list
          .map((e) => ScanSession.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSessions(List<ScanSession> sessions) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(sessions.map((s) => s.toJson()).toList());
    await prefs.setString(_sessionsKey, jsonStr);
  }

  Future<void> deleteSession(String scanId) async {
    // 사진 메타데이터 삭제
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_photosKey(scanId));

    // 사진 파일 디렉토리 삭제
    final dir = await getPhotosDirectory(scanId);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  // ── Photos ──

  Future<List<Photo>> loadPhotos(String scanId) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_photosKey(scanId));
    if (jsonStr == null) return [];
    try {
      final list = jsonDecode(jsonStr) as List;
      return list
          .map((e) => Photo.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> savePhotos(String scanId, List<Photo> photos) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(photos.map((p) => p.toJson()).toList());
    await prefs.setString(_photosKey(scanId), jsonStr);
  }

  // ── File System ──

  Future<Directory> getPhotosDirectory(String scanId) async {
    final docsDir = await getApplicationDocumentsDirectory();
    return Directory('${docsDir.path}/gecko_scans/$scanId');
  }

  Future<int> calculateSessionSize(String scanId) async {
    final dir = await getPhotosDirectory(scanId);
    if (!await dir.exists()) return 0;
    int total = 0;
    await for (final entity in dir.list()) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }
}
