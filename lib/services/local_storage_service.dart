import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/annotation.dart';
import '../models/app_user.dart';
import '../models/chat_message.dart';
import '../models/photo.dart';
import '../models/project.dart';
import '../models/scan_session.dart';
import '../models/video.dart';

class LocalStorageService {
  static const _sessionsKey = 'scan_sessions';
  static const _projectsKey = 'projects';
  static const _serverUrlKey = 'server_url';
  static const _serverTargetKey = 'server_target'; // 'team' | 'ours'
  static const _ourServerUrlKey = 'our_server_url';
  static const _trainingPresetKey = 'training_preset';
  static const _albumSavedKey = 'album_saved'; // 앨범에 저장한 스캔 id 목록
  static const _customTrainingKey = 'custom_training'; // 개발자 옵션: 'iterations,strategy' 또는 없음
  static const _themeModeKey = 'theme_mode';
  static const _onboardingSeenKey = 'onboarding_seen';
  static const _arIntroSeenKey = 'ar_capture_intro_seen';
  static const _currentUserKey = 'current_user';
  static const _loggedInKey = 'logged_in';
  static const _annotationsKey = 'annotations';
  static const _chatKey = 'chat_messages';
  static String _photosKey(String scanId) => 'photos_$scanId';
  static String _videoKey(String scanId) => 'video_$scanId';

  // ── Projects (현장/공정/기록 — 새 데이터 계층) ──

  Future<List<Project>> loadProjects() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString(_projectsKey);
    if (jsonStr == null) return [];
    try {
      final list = jsonDecode(jsonStr) as List;
      return list
          .map((e) => Project.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveProjects(List<Project> projects) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(projects.map((p) => p.toJson()).toList());
    await prefs.setString(_projectsKey, jsonStr);
  }

  // ── Current user (로컬/목업 인증) ──

  Future<AppUser?> loadCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_currentUserKey);
    if (raw == null) return null;
    try {
      return AppUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCurrentUser(AppUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currentUserKey, jsonEncode(user.toJson()));
  }

  Future<void> clearCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_currentUserKey);
    await prefs.remove(_loggedInKey);
  }

  /// 세션 플래그 — 계정(저장된 사용자)과 별개. 로그아웃해도 계정은 남고
  /// 이 플래그만 false가 되어, 재시작 후에도 로그아웃이 유지된다.
  Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_loggedInKey) ?? false;
  }

  Future<void> setLoggedIn(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_loggedInKey, value);
  }

  // ── Onboarding ──

  /// 온보딩을 한 번이라도 끝까지 봤는지. 최초 실행 게이트에 사용.
  Future<bool> isOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingSeenKey) ?? false;
  }

  Future<void> setOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingSeenKey, true);
  }

  Future<bool> isArIntroSeen() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_arIntroSeenKey) ?? false;
  }

  Future<void> setArIntroSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_arIntroSeenKey, true);
  }

  // ── Annotations ──

  Future<List<Annotation>> loadAnnotations() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_annotationsKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Annotation.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveAnnotations(List<Annotation> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _annotationsKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  // ── Chat ──

  Future<List<ChatMessage>> loadChatMessages() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_chatKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveChatMessages(List<ChatMessage> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _chatKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  // ── Theme ──

  /// 저장된 테마 모드 문자열 ('light' | 'dark' | 'system'). 없으면 null.
  Future<String?> loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_themeModeKey);
  }

  Future<void> saveThemeMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode);
  }

  // ── Server URL ──

  Future<String?> loadServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_serverUrlKey);
  }

  Future<void> saveServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverUrlKey, url);
  }

  /// 테스트용 서버 선택: 'team'(서버팀 api.9ecko.com) | 'ours'(우리 서버). 기본 'team'.
  Future<String> loadServerTarget() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_serverTargetKey) ?? 'team';
  }

  Future<void> saveServerTarget(String target) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_serverTargetKey, target);
  }

  /// 앨범에 저장한 적 있는 스캔인지(중복 저장 안내용)
  Future<bool> isAlbumSaved(String scanId) async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_albumSavedKey) ?? const []).contains(scanId);
  }

  Future<void> markAlbumSaved(String scanId) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_albumSavedKey) ?? <String>[];
    if (!list.contains(scanId)) {
      list.add(scanId);
      await prefs.setStringList(_albumSavedKey, list);
    }
  }

  /// 마지막으로 고른 품질 단계 이름(fast|standard|quality|custom). 기본 standard.
  Future<String> loadTrainingPreset() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_trainingPresetKey) ?? 'standard';
  }

  Future<void> saveTrainingPreset(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_trainingPresetKey, name);
  }

  /// 개발자 옵션 — 직접 설정한 학습 반복 수·방식. 꺼져 있으면 null.
  Future<({int iterations, String strategy})?> loadCustomTraining() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_customTrainingKey);
    if (raw == null) return null;
    final parts = raw.split(',');
    final it = int.tryParse(parts.first);
    if (it == null) return null;
    return (iterations: it, strategy: parts.length > 1 ? parts[1] : 'mcmc');
  }

  Future<void> saveCustomTraining(int? iterations, String strategy) async {
    final prefs = await SharedPreferences.getInstance();
    if (iterations == null) {
      await prefs.remove(_customTrainingKey);
    } else {
      await prefs.setString(_customTrainingKey, '$iterations,$strategy');
    }
  }

  /// 우리 서버 주소(오라클/노트북). 아직 없으면 null.
  Future<String?> loadOurServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_ourServerUrlKey);
  }

  Future<void> saveOurServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ourServerUrlKey, url);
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

  /// 현장(프로젝트)별 파일 저장 디렉토리.
  /// 사진/영상 등 기록 파일이 여기에 복사된다.
  Future<Directory> getProjectDirectory(String projectId) async {
    final docsDir = await getApplicationDocumentsDirectory();
    return Directory('${docsDir.path}/gecko_projects/$projectId');
  }

  /// 현장 디렉토리 통째 삭제 (현장 삭제 시).
  Future<void> deleteProjectFiles(String projectId) async {
    final dir = await getProjectDirectory(projectId);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<Directory> getPhotosDirectory(String scanId) async {
    return getScanDirectory(scanId);
  }

  /// Gaussian Splatting 번들의 5개 .bytes 파일명 (Unity 측 StreamingAssets와 동일).
  static const List<String> gsBundleFileNames = [
    'chunk.bytes',
    'color.bytes',
    'other.bytes',
    'pos.bytes',
    'sh.bytes',
  ];
  static const String camerasFileName = 'cameras.json';
  static const String viewsFileName = 'views.json';

  /// PLY 단일 모델 파일 경로. WebView (GaussianSplats3D) 가 이 경로를 직접 로드.
  Future<String> getModelPath(String scanId) async {
    final dir = await getScanDirectory(scanId);
    return '${dir.path}/model.ply';
  }

  Future<String> getCamerasPath(String scanId) async {
    final dir = await getScanDirectory(scanId);
    return '${dir.path}/$camerasFileName';
  }

  /// views.json — cameras.json 옆에 둔다(뷰어가 모델 폴더에서 찾음).
  Future<String> getViewsPath(String scanId) async {
    final dir = await getScanDirectory(scanId);
    return '${dir.path}/$viewsFileName';
  }

  /// scanId의 GS 번들 디렉토리 ({app_docs}/gecko_scans/{scanId}).
  /// 안에 chunk/color/other/pos/sh.bytes 5개 + cameras.json이 들어감.
  Future<String> getGsBundleDirPath(String scanId) async {
    final dir = await getScanDirectory(scanId);
    return dir.path;
  }

  /// chunk.bytes 같은 한 파일의 절대 경로.
  Future<String> getGsFilePath(String scanId, String fileName) async {
    final dir = await getScanDirectory(scanId);
    return '${dir.path}/$fileName';
  }

  /// 5개 .bytes 파일이 모두 존재하는지
  Future<bool> hasGsBundle(String scanId) async {
    for (final name in gsBundleFileNames) {
      final path = await getGsFilePath(scanId, name);
      if (!await File(path).exists()) return false;
    }
    return true;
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
