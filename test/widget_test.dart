import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/app.dart';
import 'package:gecko/core/theme/theme_provider.dart';
import 'package:gecko/features/auth/auth_provider.dart';
import 'package:gecko/services/local_storage_service.dart';

void main() {
  testWidgets('App launches and shows splash screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorageService();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create:
                (_) => AuthProvider(
                  auth: MockFirebaseAuth(),
                  db: FakeFirebaseFirestore(),
                ),
          ),
          ChangeNotifierProvider(
            create: (_) => ThemeProvider(storage: storage),
          ),
        ],
        child: GeckoApp(),
      ),
    );
    await tester.pump();

    // 스플래시에 브랜드 워드마크가 보인다
    expect(find.text('Gecko'), findsOneWidget);

    // 스플래시 타이머/반복 애니메이션 정리(온보딩으로 전환)
    await tester.pump(const Duration(seconds: 3));
  });
}
