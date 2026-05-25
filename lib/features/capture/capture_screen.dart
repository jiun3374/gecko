import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../home/home_provider.dart';
import 'capture_provider.dart';
import 'widgets/camera_overlay.dart';
import 'widgets/capture_button.dart';
import 'widgets/photo_counter.dart';
import 'widgets/shutter_mode_toggle.dart';

class CaptureScreen extends StatefulWidget {
  final String scanId;

  const CaptureScreen({super.key, required this.scanId});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _requestPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final provider = context.read<CaptureProvider>();
    if (state == AppLifecycleState.inactive) {
      provider.disposeCamera();
    } else if (state == AppLifecycleState.resumed) {
      provider.initialize(widget.scanId);
    }
  }

  Future<void> _requestPermissions() async {
    final cameraStatus = await Permission.camera.request();
    if (!mounted) return;

    if (cameraStatus.isGranted) {
      context.read<CaptureProvider>().initialize(widget.scanId);
    } else if (cameraStatus.isPermanentlyDenied) {
      _showPermissionDeniedDialog();
    }
  }

  void _showPermissionDeniedDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => AlertDialog(
            title: const Text('카메라 권한 필요'),
            content: const Text(
              '3D 스캔을 위해 카메라 접근이 필요합니다.\n설정에서 카메라 권한을 허용해주세요.',
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  context.pop();
                },
                child: const Text('돌아가기'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  openAppSettings();
                },
                child: const Text('설정으로 이동'),
              ),
            ],
          ),
    );
  }

  void _onNextPressed() {
    final provider = context.read<CaptureProvider>();
    final homeProvider = context.read<HomeProvider>();
    homeProvider.updateSessionPhotos(
      widget.scanId,
      provider.photoCount,
      provider.lastPhotoPath,
    );
    context.push('/upload/${widget.scanId}');
  }

  void _onClosePressed() {
    final provider = context.read<CaptureProvider>();
    if (provider.photoCount > 0) {
      context.read<HomeProvider>().updateSessionPhotos(
        widget.scanId,
        provider.photoCount,
        provider.lastPhotoPath,
      );
    }
    context.pop();
  }

  void _onCapturePressed() {
    final provider = context.read<CaptureProvider>();
    if (provider.isAutoMode) return;
    provider.capturePhoto();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<CaptureProvider>();

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildCameraPreview(provider),
            if (provider.isInitialized)
              const CameraOverlay(
                isRecording: false,
                ghostImageBytes: null,
                showGhost: false,
              ),
            _buildTopBar(provider),
            _buildBottomControls(provider),
            if (provider.hasReachedMax)
              Positioned(
                top: 100,
                left: GeckoDimensions.md,
                right: GeckoDimensions.md,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: GeckoColors.warning.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(
                      GeckoDimensions.radiusSm,
                    ),
                  ),
                  child: Text(
                    '최대 ${CaptureProvider.maxPhotos}장에 도달했습니다. 다음 단계로 이동하세요.',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraPreview(CaptureProvider provider) {
    if (provider.errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 48,
                color: GeckoColors.error,
              ),
              const SizedBox(height: 16),
              Text(
                provider.errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => provider.initialize(widget.scanId),
                icon: const Icon(Icons.refresh),
                label: const Text('재시도'),
              ),
            ],
          ),
        ),
      );
    }

    if (!provider.isInitialized || provider.controller == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    return Center(child: CameraPreview(provider.controller!));
  }

  Widget _buildTopBar(CaptureProvider provider) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.all(GeckoDimensions.md),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black.withValues(alpha: 0.6), Colors.transparent],
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: _onClosePressed,
            ),
            PhotoCounter(
              count: provider.photoCount,
              min: CaptureProvider.minPhotos,
              max: CaptureProvider.maxPhotos,
            ),
            IconButton(
              icon: const Icon(Icons.help_outline, color: Colors.white),
              onPressed:
                  () => context.push('/capture/${widget.scanId}/guide'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomControls(CaptureProvider provider) {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: const EdgeInsets.all(GeckoDimensions.lg),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black.withValues(alpha: 0.6), Colors.transparent],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 자동/수동 토글
            ShutterModeToggle(
              mode: provider.shutterMode,
              enabled: provider.isInitialized && !provider.hasReachedMax,
              onChanged: provider.setShutterMode,
            ),
            const SizedBox(height: 10),

            // 자동 모드 힌트
            if (provider.isAutoMode && !provider.hasReachedMax)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '폰을 천천히 돌리면 자동으로 촬영됩니다',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 12,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),

            // 최소 매수 안내
            if (!provider.hasReachedMin)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '업로드하려면 최소 ${CaptureProvider.minPhotos}장이 필요합니다 (${provider.photoCount}/${CaptureProvider.minPhotos})',
                  style: const TextStyle(
                    color: GeckoColors.warning,
                    fontSize: 12,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildThumbnail(provider),
                CaptureButton(
                  enabled: provider.canCapture,
                  autoMode: provider.isAutoMode,
                  onPressed: _onCapturePressed,
                ),
                GestureDetector(
                  onTap: provider.canProceed ? _onNextPressed : null,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: provider.canProceed
                          ? GeckoColors.primary
                          : Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(
                        GeckoDimensions.radiusFull,
                      ),
                    ),
                    child:
                        const Icon(Icons.arrow_forward, color: Colors.white),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnail(CaptureProvider provider) {
    final path = provider.lastPhotoPath;
    if (path != null && File(path).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.file(
          File(path),
          width: 48,
          height: 48,
          fit: BoxFit.cover,
          cacheWidth: 96,
          errorBuilder:
              (_, __, ___) => Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.white.withValues(alpha: 0.1),
                ),
                child: const Icon(
                  Icons.broken_image,
                  color: Colors.white54,
                  size: 24,
                ),
              ),
        ),
      );
    }

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.3),
          width: 2,
        ),
      ),
    );
  }
}
