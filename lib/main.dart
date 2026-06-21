import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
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
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  final storage = LocalStorageService();
  final savedUrl = _migrateUrl(await storage.loadServerUrl());
  if (savedUrl != null) {
    await storage.saveServerUrl(savedUrl);
  }
  final themeMode = ThemeProvider.parse(await storage.loadThemeMode());

  // 저장된 세션이 있으면 사용자 복원 (로그아웃 상태면 null 유지)
  final auth = AuthProvider(storage: storage);
  await auth.loadFromStorage();

  runApp(
    MultiProvider(
      providers: [
        Provider(create: (_) => ApiService(baseUrl: savedUrl)),
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider(create: (_) => HomeProvider()..loadSessions()),
        ChangeNotifierProvider(
            create: (_) => ProjectProvider()..loadProjects()),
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
