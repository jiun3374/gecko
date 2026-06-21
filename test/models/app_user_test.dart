import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/app_user.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  final u = AppUser(
      id: 'u1',
      name: '김시공',
      email: 'a@b.com',
      company: '대한건설',
      role: UserRole.contractor);

  test('json round-trip', () {
    final back = AppUser.fromJson(u.toJson());
    expect(back.id, 'u1');
    expect(back.name, '김시공');
    expect(back.email, 'a@b.com');
    expect(back.company, '대한건설');
    expect(back.role, UserRole.contractor);
  });

  test('copyWith changes role only', () {
    final c = u.copyWith(role: UserRole.client);
    expect(c.role, UserRole.client);
    expect(c.name, '김시공');
  });
}
