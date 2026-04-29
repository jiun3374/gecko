import 'package:flutter/material.dart';
import 'package:flutter_unity_widget/flutter_unity_widget.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/constants/feature_flags.dart';
import '../../models/viewer_mode.dart';
import '../home/home_provider.dart';
import 'viewer_provider.dart';

class ViewerScreen extends StatelessWidget {
  final String scanId;

  const ViewerScreen({super.key, required this.scanId});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ViewerProvider(),
      child: _ViewerBody(scanId: scanId),
    );
  }
}

class _ViewerBody extends StatefulWidget {
  final String scanId;

  const _ViewerBody({required this.scanId});

  @override
  State<_ViewerBody> createState() => _ViewerBodyState();
}

class _ViewerBodyState extends State<_ViewerBody> {
  bool _autoRetried = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      final session =
          context.read<HomeProvider>().getSession(widget.scanId);
      context.read<ViewerProvider>().loadModel(
            session?.modelPath,
            camerasPath: session?.camerasPath,
          );
    });

    // 첫 진입 시 Unity 초기화 대기 후 자동 재진입
    Future.delayed(const Duration(seconds: 3), () {
      if (!mounted) return;
      final provider = context.read<ViewerProvider>();
      if (!provider.isUnityReady && !_autoRetried) {
        _autoRetried = true;
        provider.log('Unity 미응답 → 자동 재시도');
        context.pop();
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) {
            context.push('/viewer/${widget.scanId}');
          }
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ViewerProvider>();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('3D 뷰어'),
      ),
      body: Stack(
        children: [
          // 뷰어 영역
          FeatureFlags.unityViewerEnabled
              ? _buildUnityViewer(provider)
              : _buildPlaceholder(provider),

          // 디버그 상태 표시
          Positioned(
            top: 90,
            left: GeckoDimensions.md,
            right: GeckoDimensions.md,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius:
                    BorderRadius.circular(GeckoDimensions.radiusSm),
              ),
              child: Text(
                'Unity Ready: ${provider.isUnityReady}\n'
                'Model Loaded: ${provider.isModelLoaded}\n'
                'Error: ${provider.errorMessage ?? "없음"}\n'
                '--- Log ---\n'
                '${provider.debugLog.isEmpty ? "(아직 로그 없음)" : provider.debugLog}',
                style: const TextStyle(
                    color: Colors.white, fontSize: 11, height: 1.4),
              ),
            ),
          ),

          // 에러 메시지
          if (provider.errorMessage != null)
            Positioned(
              top: 100,
              left: GeckoDimensions.md,
              right: GeckoDimensions.md,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: GeckoColors.error.withValues(alpha: 0.9),
                  borderRadius:
                      BorderRadius.circular(GeckoDimensions.radiusSm),
                ),
                child: Text(
                  provider.errorMessage!,
                  style:
                      const TextStyle(color: Colors.white, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ),
            ),

          // 하단 컨트롤
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.only(
                left: GeckoDimensions.md,
                right: GeckoDimensions.md,
                top: GeckoDimensions.md,
                bottom: MediaQuery.of(context).padding.bottom +
                    GeckoDimensions.md,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.7),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildControlButton(
                    icon: Icons.threed_rotation,
                    label: '회전',
                    isActive: provider.viewerMode == ViewerMode.orbit,
                    onTap: () =>
                        provider.setViewerMode(ViewerMode.orbit),
                  ),
                  _buildControlButton(
                    icon: Icons.open_with,
                    label: '이동',
                    isActive: provider.viewerMode == ViewerMode.pan,
                    onTap: () =>
                        provider.setViewerMode(ViewerMode.pan),
                  ),
                  _buildControlButton(
                    icon: Icons.route,
                    label: '경로',
                    isActive: provider.viewerMode == ViewerMode.path,
                    onTap: () =>
                        provider.setViewerMode(ViewerMode.path),
                  ),
                  _buildControlButton(
                    icon: Icons.restart_alt,
                    label: '리셋',
                    isActive: false,
                    onTap: provider.resetCamera,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnityViewer(ViewerProvider provider) {
    return Stack(
      children: [
        UnityWidget(
          onUnityCreated: (controller) =>
              provider.onUnityCreated(controller),
          onUnityMessage: (message) => provider.onUnityMessage(message),
          onUnitySceneLoaded: (scene) =>
              provider.log('Scene loaded: $scene'),
          onUnityUnloaded: () => provider.log('Unity unloaded'),
          fullscreen: true,
          useAndroidViewSurface: false,
          runImmediately: true,
          printSetupLog: true,
        ),
        // Unity 초기화 중 로딩 오버레이
        if (!provider.isUnityReady)
          Container(
            color: const Color(0xFF1A1A2E),
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Colors.white),
                  SizedBox(height: 16),
                  Text(
                    'Unity 3D 뷰어 로딩 중...\n처음 실행 시 시간이 걸릴 수 있습니다',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPlaceholder(ViewerProvider provider) {
    return Container(
      color: const Color(0xFF1A1A2E),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.view_in_ar,
              size: 80,
              color: GeckoColors.primary.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              provider.modelPath != null
                  ? 'PLY 모델 준비됨\n(Unity 뷰어 연동 대기)'
                  : 'Unity 3D 뷰어\n(Unity export 후 활성화)',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.5),
                fontSize: 16,
              ),
            ),
            if (provider.modelPath != null) ...[
              const SizedBox(height: 8),
              Text(
                provider.modelPath!.split('/').last,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.3),
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required String label,
    bool isActive = false,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: isActive
                  ? GeckoColors.primary
                  : Colors.white.withValues(alpha: 0.15),
              borderRadius:
                  BorderRadius.circular(GeckoDimensions.radiusMd),
            ),
            child: Icon(
              icon,
              color: isActive
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.7),
              size: 24,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isActive
                  ? GeckoColors.primary
                  : Colors.white.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}
