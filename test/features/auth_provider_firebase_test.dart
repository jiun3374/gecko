import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/auth/auth_provider.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  test('signUp creates account + profile, isAuthenticated', () async {
    final auth = MockFirebaseAuth();
    final db = FakeFirebaseFirestore();
    final p = AuthProvider(auth: auth, db: db);
    await p.signUp(
      name: '김시공',
      email: 'a@b.com',
      password: 'pw123456',
      company: '대한건설',
      role: UserRole.contractor,
    );
    expect(p.isAuthenticated, true);
    expect(p.currentUser!.role, UserRole.contractor);
    expect(p.currentUser!.name, '김시공');
    final doc = await db.collection('users').doc(p.currentUser!.id).get();
    expect(doc.data()!['name'], '김시공');
  });

  test('switchRole updates profile', () async {
    final p = AuthProvider(
      auth: MockFirebaseAuth(),
      db: FakeFirebaseFirestore(),
    );
    await p.signUp(
      name: 'x',
      email: 'a@b.com',
      password: 'pw123456',
      role: UserRole.contractor,
    );
    await p.switchRole(UserRole.client);
    expect(p.currentUser!.role, UserRole.client);
  });
}
