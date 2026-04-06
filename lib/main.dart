import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'features/home/home_provider.dart';
import 'services/api_service.dart';
import 'services/local_storage_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = LocalStorageService();
  final savedUrl = await storage.loadServerUrl();
  runApp(
    MultiProvider(
      providers: [
        Provider(create: (_) => ApiService(baseUrl: savedUrl)),
        ChangeNotifierProvider(create: (_) => HomeProvider()..loadSessions()),
      ],
      child: GeckoApp(),
    ),
  );
}
