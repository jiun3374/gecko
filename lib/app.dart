import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'features/capture/capture_provider.dart';
import 'features/capture/capture_screen.dart';
import 'features/capture/capture_guide_screen.dart';
import 'features/demo/demo_detail_screen.dart';
import 'features/home/home_screen.dart';
import 'features/live/live_processing_screen.dart';
import 'features/processing/processing_provider.dart';
import 'features/processing/processing_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/splash/splash_screen.dart';
import 'features/upload/upload_provider.dart';
import 'features/upload/upload_screen.dart';
import 'features/viewer/viewer_screen.dart';
import 'repositories/scan_repository.dart';
import 'services/api_service.dart';

class GeckoApp extends StatelessWidget {
  GeckoApp({super.key});

  final GoRouter _router = GoRouter(
    initialLocation: '/splash',
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/home',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/capture/:scanId',
        builder: (context, state) => ChangeNotifierProvider(
          create: (_) => CaptureProvider(),
          child: CaptureScreen(
            scanId: state.pathParameters['scanId']!,
          ),
        ),
        routes: [
          GoRoute(
            path: 'guide',
            builder: (context, state) => const CaptureGuideScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/upload/:scanId',
        builder: (context, state) => ChangeNotifierProvider(
          create: (ctx) => UploadProvider(
            repository: ScanRepository(api: ctx.read<ApiService>()),
          ),
          child: UploadScreen(
            scanId: state.pathParameters['scanId']!,
          ),
        ),
      ),
      GoRoute(
        path: '/processing/:id',
        builder: (context, state) => ChangeNotifierProvider(
          create: (ctx) => ProcessingProvider(
            repository: ScanRepository(api: ctx.read<ApiService>()),
          ),
          child: ProcessingScreen(
            scanId: state.pathParameters['id']!,
          ),
        ),
      ),
      GoRoute(
        path: '/viewer/:id',
        builder: (context, state) => ViewerScreen(
          scanId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/demo',
        builder: (context, state) => const DemoDetailScreen(),
      ),
      GoRoute(
        path: '/live',
        builder: (context, state) => const LiveProcessingScreen(),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Gecko',
      debugShowCheckedModeBanner: false,
      theme: GeckoTheme.dark,
      darkTheme: GeckoTheme.dark,
      themeMode: ThemeMode.dark,
      routerConfig: _router,
    );
  }
}
