import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  test('label', () {
    expect(UserRole.contractor.label, '시공사');
    expect(UserRole.client.label, '고객');
  });
  test('userRoleFromName parses and defaults', () {
    expect(userRoleFromName('client'), UserRole.client);
    expect(userRoleFromName('contractor'), UserRole.contractor);
    expect(userRoleFromName(null), UserRole.contractor);
    expect(userRoleFromName('garbage'), UserRole.contractor);
  });
}
