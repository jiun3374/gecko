import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/models/app_user.dart';
import 'package:gecko/models/user_role.dart';
import 'package:gecko/services/local_storage_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('save/load/clear current user', () async {
    final s = LocalStorageService();
    expect(await s.loadCurrentUser(), isNull);
    await s.saveCurrentUser(
      AppUser(id: 'u1', name: '김고객', email: 'c@d.com', role: UserRole.client),
    );
    final loaded = await s.loadCurrentUser();
    expect(loaded!.name, '김고객');
    expect(loaded.role, UserRole.client);
    await s.clearCurrentUser();
    expect(await s.loadCurrentUser(), isNull);
  });
}
