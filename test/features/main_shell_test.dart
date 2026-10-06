import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/auth/auth_provider.dart';
import 'package:gecko/features/chat/chat_provider.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/features/shell/main_shell.dart';
import 'package:gecko/models/user_role.dart';
import 'package:gecko/repositories/project_repository.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('contractor sees 관리 tab, client sees 알림·보고서', (tester) async {
    final auth =
        AuthProvider(auth: MockFirebaseAuth(), db: FakeFirebaseFirestore());
    await auth.signUp(
        name: 'x',
        email: 'a@b.com',
        password: 'pw123456',
        role: UserRole.contractor);

    Widget app() => MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(
                create: (_) => ProjectProvider(
                    repo: ProjectRepository(db: FakeFirebaseFirestore()))
                  ..bindUser('uidA')),
            ChangeNotifierProvider(create: (_) => ChatProvider()..loadAll()),
          ],
          child: const MaterialApp(home: MainShell()),
        );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('관리'), findsOneWidget);
    expect(find.text('알림·보고서'), findsNothing);

    await auth.switchRole(UserRole.client);
    await tester.pumpAndSettle();
    expect(find.text('알림·보고서'), findsOneWidget);
    expect(find.text('관리'), findsNothing);
  });
}
