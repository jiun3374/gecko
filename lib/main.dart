import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'firebase_options.dart';
import 'core/theme/theme_provider.dart';
import 'features/annotations/annotation_provider.dart';
import 'features/auth/auth_provider.dart';
import 'features/chat/chat_provider.dart';
import 'features/home/home_provider.dart';
import 'features/projects/project_provider.dart';
import 'services/api_service.dart';
import 'services/local_storage_service.dart';

/// 저장된 URL에서 이전 버전의 /v1 suffix 제거
String? _migrateUrl(String? url) {
  if (url == null) return null;
  var result = url;
  while (result.endsWith('/')) {
    result = result.substring(0, result.length - 1);
  }
  if (result.endsWith('/v1')) {
    result = result.substring(0, result.length - 3);
  }
  return result;
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 화면 끝까지 그리고 하단 시스템 내비게이션 바는 투명하게.
  // 각 화면은 SafeArea(top: false)로 버튼·목록이 바 위로 올라오게 한다(카메라·뷰어는 직접 여백 처리).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // 앱은 세로 고정. 3D 뷰어만 가로 보기를 허용한다(viewer_screen).
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
    statusBarColor: Colors.transparent,
  ));
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  final storage = LocalStorageService();
  final savedUrl = _migrateUrl(await storage.loadServerUrl());
  if (savedUrl != null) {
    await storage.saveServerUrl(savedUrl);
  }
  final themeMode = ThemeProvider.parse(await storage.loadThemeMode());

  // Firebase 세션이 있으면 사용자 프로필 복원
  final auth = AuthProvider();
  await auth.loadFromStorage();

  runApp(
    MultiProvider(
      providers: [
        Provider(create: (_) => ApiService(baseUrl: savedUrl)),
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider(create: (_) => HomeProvider()..loadSessions()),
        ChangeNotifierProxyProvider<AuthProvider, ProjectProvider>(
          create: (_) => ProjectProvider(),
          update: (_, auth, project) =>
              (project ?? ProjectProvider())..bindUser(auth.uid),
        ),
        ChangeNotifierProvider(
            create: (_) => AnnotationProvider()..loadAll()),
        ChangeNotifierProvider(create: (_) => ChatProvider()..loadAll()),
        ChangeNotifierProvider(
          create: (_) =>
              ThemeProvider(storage: storage, initial: themeMode),
        ),
      ],
      child: GeckoApp(),
    ),
  );
}
