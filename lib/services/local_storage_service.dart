import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/photo.dart';
import '../models/scan_session.dart';
import '../models/video.dart';

class LocalStorageService {
  static const _sessionsKey = 'scan_sessions';
  static const _serverUrlKey = 'server_url';
  static String _photosKey(String scanId) => 'photos_$scanId';
  static String _videoKey(String scanId) => 'video_$scanId';

  // ── Server URL ──

  Future<String?> loadServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_serverUrlKey);
  }

  Future<void> saveServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverUrlKey, url);
  }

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
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_photosKey(scanId));
    await prefs.remove(_videoKey(scanId));

    // 전체 스캔 디렉토리 삭제 (사진 + 영상 + 모델)
    final dir = await getScanDirectory(scanId);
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

  // ── Video ──

  Future<Video?> loadVideo(String scanId) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_videoKey(scanId));
    if (jsonStr == null) return null;
    try {
      return Video.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveVideo(String scanId, Video video) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_videoKey(scanId), jsonEncode(video.toJson()));
  }

  Future<void> deleteVideo(String scanId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_videoKey(scanId));
  }

  // ── File System ──

  Future<Directory> getScanDirectory(String scanId) async {
    final docsDir = await getApplicationDocumentsDirectory();
    return Directory('${docsDir.path}/gecko_scans/$scanId');
  }

  Future<Directory> getPhotosDirectory(String scanId) async {
    return getScanDirectory(scanId);
  }

  Future<String> getModelPath(String scanId) async {
    final dir = await getScanDirectory(scanId);
    return '${dir.path}/model.bytes';
  }

  Future<String> getCamerasPath(String scanId) async {
    final dir = await getScanDirectory(scanId);
    return '${dir.path}/cameras.json';
  }

  Future<bool> hasModel(String scanId) async {
    final path = await getModelPath(scanId);
    return File(path).exists();
  }

  Future<int> calculateSessionSize(String scanId) async {
    final dir = await getScanDirectory(scanId);
    if (!await dir.exists()) return 0;
    int total = 0;
    await for (final entity in dir.list(recursive: true)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }
}
