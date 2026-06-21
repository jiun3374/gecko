import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/app_user.dart';
import '../../models/user_role.dart';
import '../../services/local_storage_service.dart';

/// 로컬/목업 인증. 비밀번호는 검증하지 않는다(2차에 실인증으로 교체).
class AuthProvider extends ChangeNotifier {
  final LocalStorageService _storage;
  AppUser? _user;

  AuthProvider({LocalStorageService? storage})
      : _storage = storage ?? LocalStorageService();

  AppUser? get currentUser => _user;
  bool get isAuthenticated => _user != null;

  /// 세션 플래그가 켜져 있을 때만 저장된 사용자를 복원(로그아웃 유지).
  Future<void> loadFromStorage() async {
    _user = await _storage.isLoggedIn()
        ? await _storage.loadCurrentUser()
        : null;
    notifyListeners();
  }

  Future<void> signUp({
    required String name,
    required String email,
    String? company,
    required UserRole role,
  }) async {
    _user = AppUser(
      id: const Uuid().v4(),
      name: name,
      email: email,
      company: company,
      role: role,
    );
    await _storage.saveCurrentUser(_user!);
    await _storage.setLoggedIn(true);
    notifyListeners();
  }

  /// 저장된 사용자(계정)가 있으면 세션을 켠다(비번 무시). 없으면 false.
  Future<bool> logIn(String email, String password) async {
    final stored = await _storage.loadCurrentUser();
    if (stored == null) return false;
    _user = stored;
    await _storage.setLoggedIn(true);
    notifyListeners();
    return true;
  }

  Future<void> switchRole(UserRole role) async {
    if (_user == null) return;
    _user = _user!.copyWith(role: role);
    await _storage.saveCurrentUser(_user!);
    notifyListeners();
  }

  /// 세션만 종료(계정은 저장소에 남겨 다시 로그인 가능).
  Future<void> signOut() async {
    _user = null;
    await _storage.setLoggedIn(false);
    notifyListeners();
  }
}
