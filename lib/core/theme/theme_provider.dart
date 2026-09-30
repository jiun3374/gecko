import 'package:flutter/material.dart';

import '../../services/local_storage_service.dart';

/// 앱 테마 모드(라이트/다크/시스템)를 관리하고 SharedPreferences에 저장.
///
/// 기본값은 [ThemeMode.light] — 화면 재구성(Phase 3)으로 현장 홈/상세가
/// 테마 적응형이 되면서 브랜드(웜 화이트 + 로즈골드/골드)를 기본으로 둔다.
/// (viewer/demo 등 일부 화면은 의도적으로 다크 유지) 사용자는 설정에서 전환 가능.
class ThemeProvider extends ChangeNotifier {
  static const ThemeMode _defaultMode = ThemeMode.light;

  final LocalStorageService _storage;
  ThemeMode _mode;

  ThemeProvider({LocalStorageService? storage, ThemeMode? initial})
      : _storage = storage ?? LocalStorageService(),
        _mode = initial ?? _defaultMode;

  ThemeMode get mode => _mode;

  /// 저장된 문자열을 ThemeMode로 변환. 없으면 기본값.
  static ThemeMode parse(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return _defaultMode;
    }
  }

  static String serialize(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
    await _storage.saveThemeMode(serialize(mode));
  }
}
