import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/theme/theme_provider.dart';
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
  final storage = LocalStorageService();
  final savedUrl = _migrateUrl(await storage.loadServerUrl());
  if (savedUrl != null) {
    await storage.saveServerUrl(savedUrl);
  }
  final themeMode = ThemeProvider.parse(await storage.loadThemeMode());
  runApp(
    MultiProvider(
      providers: [
        Provider(create: (_) => ApiService(baseUrl: savedUrl)),
        ChangeNotifierProvider(create: (_) => HomeProvider()..loadSessions()),
        ChangeNotifierProvider(
            create: (_) => ProjectProvider()..loadProjects()),
        ChangeNotifierProvider(
          create: (_) =>
              ThemeProvider(storage: storage, initial: themeMode),
        ),
      ],
      child: GeckoApp(),
    ),
  );
}
