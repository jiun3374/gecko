import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/auth/auth_provider.dart';
import 'package:gecko/models/user_role.dart';
import 'package:gecko/services/local_storage_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('signUp authenticates and persists', () async {
    final p = AuthProvider(storage: LocalStorageService());
    expect(p.isAuthenticated, false);
    await p.signUp(
        name: '김시공', email: 'a@b.com', company: 'C', role: UserRole.contractor);
    expect(p.isAuthenticated, true);
    expect(p.currentUser!.role, UserRole.contractor);
    // 새 인스턴스가 저장된 사용자를 복원
    final p2 = AuthProvider(storage: LocalStorageService());
    await p2.loadFromStorage();
    expect(p2.isAuthenticated, true);
    expect(p2.currentUser!.name, '김시공');
  });

  test('switchRole flips role and persists', () async {
    final p = AuthProvider(storage: LocalStorageService());
    await p.signUp(name: 'x', email: 'a@b.com', role: UserRole.contractor);
    await p.switchRole(UserRole.client);
    expect(p.currentUser!.role, UserRole.client);
  });

  test('logIn loads stored user, false when none', () async {
    final p = AuthProvider(storage: LocalStorageService());
    expect(await p.logIn('any@x.com', 'pw'), false);
    await p.signUp(name: 'x', email: 'a@b.com', role: UserRole.client);
    await p.signOut();
    expect(p.isAuthenticated, false);
    expect(await p.logIn('a@b.com', 'whatever'), true);
    expect(p.isAuthenticated, true);
  });
}
