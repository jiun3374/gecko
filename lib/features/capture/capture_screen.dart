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
    final cameraPerm = await Permission.camera.request();
    if (!mounted) return;
    await Permission.microphone.request();
    if (!mounted) return;

    if (cameraPerm.isGranted) {
      context.read<CaptureProvider>().initialize(widget.scanId);
    } else if (cameraPerm.isPermanentlyDenied) {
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
    if (!provider.hasVideo) return;
    context
        .read<HomeProvider>()
        .updateSessionVideoPath(widget.scanId, provider.video!.filePath);
    context.push('/upload/${widget.scanId}');
  }

  void _onClosePressed() => context.pop();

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
              CameraOverlay(
                isRecording: provider.isRecording,
                ghostImageBytes: null,
                showGhost: false,
              ),
            _buildTopBar(provider),
            _buildBottomControls(provider),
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
            const Text(
              '영상 촬영',
              style: TextStyle(
                color: GeckoColors.glassText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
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
        padding: EdgeInsets.fromLTRB(GeckoDimensions.lg, GeckoDimensions.lg,
            GeckoDimensions.lg,
            GeckoDimensions.lg + MediaQuery.of(context).padding.bottom),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black.withValues(alpha: 0.6), Colors.transparent],
          ),
        ),
        child: _buildVideoControls(provider),
      ),
    );
  }

  Widget _buildVideoControls(CaptureProvider provider) {
    final recording = provider.isRecording;
    final hasVideo = provider.hasVideo;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (recording)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _formatDuration(provider.recordingElapsed),
              style: const TextStyle(
                color: GeckoColors.error,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          )
        else if (!hasVideo)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '버튼을 눌러 녹화를 시작하세요',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.75),
                fontSize: 12,
              ),
              textAlign: TextAlign.center,
            ),
          )
        else
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              '녹화 완료. 다음 단계로 진행하세요.',
              style: TextStyle(color: GeckoColors.success, fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            const SizedBox(width: 48),
            GestureDetector(
              onTap: () {
                if (recording) {
                  provider.stopVideoRecording();
                } else {
                  provider.startVideoRecording();
                }
              },
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                ),
                child: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: GeckoColors.error,
                    shape: recording ? BoxShape.rectangle : BoxShape.circle,
                    borderRadius: recording ? BorderRadius.circular(6) : null,
                  ),
                ),
              ),
            ),
            _buildNextButton(hasVideo && !recording),
          ],
        ),
      ],
    );
  }

  Widget _buildNextButton(bool enabled) {
    return GestureDetector(
      onTap: enabled ? _onNextPressed : null,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: enabled
              ? GeckoColors.primary
              : Colors.white.withValues(alpha: 0.2),
          borderRadius:
              BorderRadius.circular(GeckoDimensions.radiusFull),
        ),
        child: const Icon(Icons.arrow_forward, color: Colors.white),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '● $m:$s';
  }
}
