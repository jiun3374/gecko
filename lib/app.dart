import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/auth/auth_landing_screen.dart';
import 'features/auth/auth_provider.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/signup_screen.dart';
import 'features/capture/ar_capture_provider.dart';
import 'features/capture/ar_capture_screen.dart';
import 'features/capture/capture_provider.dart';
import 'features/chat/chat_room_screen.dart';
import 'features/chat/file_vault_screen.dart';
import 'features/capture/capture_screen.dart';
import 'features/capture/capture_guide_screen.dart';
import 'features/demo/demo_detail_screen.dart';
import 'features/home/home_provider.dart';
import 'features/home/home_screen.dart';
import 'features/annotations/annotation_screen.dart';
import 'features/live/live_processing_screen.dart';
import 'features/management/budget_screen.dart';
import 'features/management/project_manage_hub.dart';
import 'features/management/schedule_screen.dart';
import 'features/models/model_timeline_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/reports/report_detail_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/shell/main_shell.dart';
import 'features/processing/processing_provider.dart';
import 'features/processing/processing_screen.dart';
import 'features/projects/project_compare_screen.dart';
import 'features/projects/project_detail_screen.dart';
import 'features/projects/project_list_screen.dart';
import 'features/projects/project_stages_screen.dart';
import 'features/projects/projects_home_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/splash/splash_screen.dart';
import 'features/upload/upload_provider.dart';
import 'features/upload/upload_screen.dart';
import 'features/viewer/record_viewer_loader_screen.dart';
import 'features/viewer/viewer_screen.dart';
import 'models/capture_mode.dart';
import 'repositories/scan_repository.dart';
import 'services/api_service.dart';

class GeckoApp extends StatelessWidget {
  GeckoApp({super.key});

  final GoRouter _router = GoRouter(
    initialLocation: '/splash',
    // 인증 게이트: 스플래시가 최초 분기를 담당하고, 그 외 화면은
    // 미로그인 시 /auth 로, 로그인 상태에서 인증영역 접근 시 /shell 로 보낸다.
    redirect: (context, state) {
      final loc = state.matchedLocation;
      if (loc == '/splash') return null;
      final authed = context.read<AuthProvider>().isAuthenticated;
      final inAuthArea = loc == '/onboarding' || loc.startsWith('/auth');
      if (!authed && !inAuthArea) return '/auth';
      if (authed && inAuthArea) return '/shell';
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/auth',
        builder: (context, state) => const AuthLandingScreen(),
        routes: [
          GoRoute(
            path: 'login',
            builder: (context, state) => const LoginScreen(),
          ),
          GoRoute(
            path: 'signup',
            builder: (context, state) => const SignupScreen(),
          ),
        ],
      ),
      GoRoute(path: '/shell', builder: (context, state) => const MainShell()),
      GoRoute(
        path: '/home',
        builder: (context, state) => const ProjectsHomeScreen(),
      ),
      GoRoute(
        path: '/projects',
        builder: (context, state) => const ProjectListScreen(),
      ),
      GoRoute(
        path: '/project/:id',
        builder:
            (context, state) =>
                ProjectDetailScreen(projectId: state.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'stages',
            builder:
                (context, state) =>
                    ProjectStagesScreen(projectId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'timeline',
            builder:
                (context, state) =>
                    ModelTimelineScreen(projectId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'annotations',
            builder:
                (context, state) =>
                    AnnotationScreen(projectId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'manage',
            builder:
                (context, state) =>
                    ProjectManageHub(projectId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'budget',
            builder:
                (context, state) =>
                    BudgetScreen(projectId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'schedule',
            builder:
                (context, state) =>
                    ScheduleScreen(projectId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'reports',
            builder:
                (context, state) =>
                    ReportsScreen(projectId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'report/:rid',
            builder:
                (context, state) => ReportDetailScreen(
                  projectId: state.pathParameters['id']!,
                  reportId: state.pathParameters['rid']!,
                ),
          ),
          GoRoute(
            path: 'chat',
            builder:
                (context, state) =>
                    ChatRoomScreen(projectId: state.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/files',
        builder: (context, state) => const FileVaultScreen(),
      ),
      GoRoute(
        path: '/compare/:id',
        builder:
            (context, state) =>
                ProjectCompareScreen(projectId: state.pathParameters['id']!),
      ),
      // 구 스캔 목록 홈 (전환 전 백업 — 파이프라인 직접 진입용, 임시 보존)
      GoRoute(
        path: '/home-legacy',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/capture/:scanId',
        builder: (context, state) {
          final scanId = state.pathParameters['scanId']!;
          final mode =
              context.read<HomeProvider>().getSession(scanId)?.captureMode ??
              CaptureMode.photo;
          if (mode == CaptureMode.photo) {
            return ChangeNotifierProvider(
              create: (_) => ArCaptureProvider(),
              child: ArCaptureScreen(scanId: scanId),
            );
          }
          return ChangeNotifierProvider(
            create: (_) => CaptureProvider(),
            child: CaptureScreen(scanId: scanId),
          );
        },
        routes: [
          GoRoute(
            path: 'guide',
            builder: (context, state) => const CaptureGuideScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/upload/:scanId',
        builder:
            (context, state) => ChangeNotifierProvider(
              create:
                  (ctx) => UploadProvider(
                    repository: ScanRepository(api: ctx.read<ApiService>()),
                  ),
              child: UploadScreen(scanId: state.pathParameters['scanId']!),
            ),
      ),
      GoRoute(
        path: '/processing/:id',
        builder:
            (context, state) => ChangeNotifierProvider(
              create:
                  (ctx) => ProcessingProvider(
                    repository: ScanRepository(api: ctx.read<ApiService>()),
                  ),
              child: ProcessingScreen(scanId: state.pathParameters['id']!),
            ),
      ),
      GoRoute(
        path: '/viewer/:id',
        builder:
            (context, state) =>
                ViewerScreen(scanId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/record-view/:pid/:rid',
        builder:
            (context, state) => RecordViewerLoaderScreen(
              projectId: state.pathParameters['pid']!,
              recordId: state.pathParameters['rid']!,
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
    final themeMode = context.watch<ThemeProvider>().mode;
    return MaterialApp.router(
      title: 'Gecko',
      debugShowCheckedModeBanner: false,
      theme: GeckoTheme.light,
      darkTheme: GeckoTheme.dark,
      themeMode: themeMode,
      routerConfig: _router,
    );
  }
}
