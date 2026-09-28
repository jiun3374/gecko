// lib/features/capture/ar_capture_screen.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../models/scan_status.dart';
import '../../services/local_storage_service.dart';
import '../home/home_provider.dart';
import 'ar_capture_intro_sheet.dart';
import 'ar_capture_provider.dart';
import 'widgets/ar_camera_preview.dart';
import 'widgets/capture_feedback_banner.dart';
import 'widgets/coverage_overlay.dart';
import 'widgets/guide_overlays.dart';
import '../../services/ar_capture/capture_plan.dart';
import 'widgets/trajectory_minimap.dart';

enum CameraPermissionResult { granted, denied, permanentlyDenied }

Future<CameraPermissionResult> _defaultPermission() async {
  final s = await Permission.camera.request();
  if (s.isGranted) return CameraPermissionResult.granted;
  if (s.isPermanentlyDenied) return CameraPermissionResult.permanentlyDenied;
  return CameraPermissionResult.denied;
}

/// ARCore 기반 사진 자동 촬영 화면. 세로 고정, 화면 꺼짐 방지.
class ArCaptureScreen extends StatefulWidget {
  const ArCaptureScreen({
    super.key,
    required this.scanId,
    this.previewBuilder,
    this.requestCameraPermission,
  });

  final String scanId;

  /// 테스트용 프리뷰 교체. null이면 ARCore PlatformView.
  final WidgetBuilder? previewBuilder;
  final Future<CameraPermissionResult> Function()? requestCameraPermission;

  @override
  State<ArCaptureScreen> createState() => _ArCaptureScreenState();
}

class _ArCaptureScreenState extends State<ArCaptureScreen>
    with WidgetsBindingObserver {
  final _storage = LocalStorageService();
  bool _permanentlyDenied = false;
  bool _initializing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _setWakelock(true);
    Future.microtask(_init);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const []);
    _setWakelock(false);
    super.dispose();
  }

  Future<void> _setWakelock(bool on) async {
    try {
      on ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {
      // 테스트·미지원 환경에서는 무시
    }
  }

  Future<void> _init() async {
    if (_initializing) return;
    _initializing = true;
    try {
      final provider = context.read<ArCaptureProvider>();
      final perm =
          await (widget.requestCameraPermission ?? _defaultPermission)();
      if (!mounted) return;
      if (perm != CameraPermissionResult.granted) {
        setState(() => _permanentlyDenied =
            perm == CameraPermissionResult.permanentlyDenied);
        provider.markPermissionDenied();
        return;
      }
      // 안내 시트를 볼 사람은 세션 시작 전에 자동 셔터를 멈춰 둔다
      // (시트 뒤에서 바닥·발을 찍는 것 방지).
      final showIntro = !await _storage.isArIntroSeen();
      if (!mounted) return;
      if (showIntro) provider.setSuspended(true);
      await provider.start(widget.scanId);
      if (!mounted) return;
      if (showIntro && provider.phase == ArCapturePhase.initializing) {
        final dontShow = await showArCaptureIntro(context);
        if (dontShow) await _storage.setArIntroSeen();
      }
      provider.setSuspended(false);
    } finally {
      _initializing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final provider = context.read<ArCaptureProvider>();
    // Play 스토어에서 ARCore 설치 후 돌아온 경우 재확인
    if (provider.phase == ArCapturePhase.needsInstall) {
      provider.start(widget.scanId);
    }
    // 설정 앱에서 카메라 권한을 주고 돌아온 경우 처음부터 다시
    if (provider.phase == ArCapturePhase.permissionDenied) {
      _init();
    }
  }

  Future<void> _saveProgress() async {
    final provider = context.read<ArCaptureProvider>();
    final home = context.read<HomeProvider>();
    if (provider.photoCount == 0) return;
    await home.updateSessionPhotos(
        widget.scanId, provider.photoCount, provider.photos.first.filePath);
  }

  Future<void> _confirmExit() async {
    final provider = context.read<ArCaptureProvider>();
    final navigator = Navigator.of(context);
    if (provider.photoCount == 0) {
      navigator.pop();
      return;
    }
    provider.setSuspended(true);
    final leave = await showGeckoDialog<bool>(
      context: context,
      builder: (ctx) => GeckoDialog(
        title: '촬영을 멈출까요?',
        icon: Icons.pause_circle_outline,
        message:
            '지금까지 찍은 ${provider.photoCount}장은 저장됩니다. 나중에 이어서 찍을 수 있어요.',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('계속 찍기'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('나가기'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (leave != true) {
      provider.setSuspended(false);
      return;
    }
    await _saveProgress();
    if (mounted) navigator.pop();
  }

  Future<void> _finish() async {
    final provider = context.read<ArCaptureProvider>();
    final home = context.read<HomeProvider>();
    if (!provider.hasCompletedLoop) {
      provider.setSuspended(true);
      final finish = await showGeckoDialog<bool>(
        context: context,
        builder: (ctx) => GeckoDialog(
          title: '아직 한 바퀴를 다 돌지 않았어요',
          icon: Icons.replay_outlined,
          message: '시작한 곳으로 돌아올 때까지 찍어야 방 전체가 3D로 만들어져요. '
              '그래도 끝낼까요?',
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('계속 찍기'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('끝내기'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      provider.setSuspended(false);
      if (finish != true) return;
    }
    await _saveProgress();
    await home.updateSessionStatus(widget.scanId, ScanStatus.readyToUpload);
    if (mounted) context.pushReplacement('/upload/${widget.scanId}');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ArCaptureProvider>();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        backgroundColor: GeckoColors.darkBackground,
        body: _body(p),
      ),
    );
  }

  Widget _body(ArCaptureProvider p) {
    switch (p.phase) {
      case ArCapturePhase.checking:
        return const Center(
            child: CircularProgressIndicator(color: GeckoColors.glassText));
      case ArCapturePhase.needsInstall:
        return _InfoState(
          icon: Icons.download_outlined,
          title: 'AR 구성요소 설치가 필요해요',
          message: '3D 사진 촬영에는 Google Play AR 서비스가 필요합니다.',
          primaryLabel: '설치하기',
          onPrimary: p.requestInstall,
          onBack: () => Navigator.of(context).pop(),
        );
      case ArCapturePhase.unsupported:
        return _InfoState(
          icon: Icons.phonelink_erase_outlined,
          title: '이 기기는 3D 사진 촬영을 지원하지 않아요',
          message: "공정 화면의 3D 스캔에서 '영상 촬영'을 선택해 주세요.",
          primaryLabel: '돌아가기',
          onPrimary: () => Navigator.of(context).pop(),
        );
      case ArCapturePhase.permissionDenied:
        return _InfoState(
          icon: Icons.no_photography_outlined,
          title: '카메라 권한이 필요해요',
          message: _permanentlyDenied
              ? '설정 앱에서 카메라 권한을 켠 뒤 돌아와 주세요.'
              : '3D 촬영을 위해 카메라 접근을 허용해 주세요.',
          primaryLabel: _permanentlyDenied ? '설정 열기' : '권한 허용하기',
          onPrimary: _permanentlyDenied ? openAppSettings : _init,
          onBack: () => Navigator.of(context).pop(),
        );
      case ArCapturePhase.error:
        return _InfoState(
          icon: Icons.error_outline,
          title: '촬영을 계속할 수 없어요',
          message: p.errorMessage ?? '알 수 없는 오류가 발생했어요.',
          primaryLabel: '다시 시도',
          onPrimary: () => p.start(widget.scanId),
          onBack: _confirmExit,
        );
      case ArCapturePhase.initializing:
      case ArCapturePhase.capturing:
        return _captureView(p);
    }
  }

  Widget _captureView(ArCaptureProvider p) {
    final initializing = p.phase == ArCapturePhase.initializing;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.previewBuilder?.call(context) ?? const ArCameraPreview(),
        if (p.stage == CaptureStage.scanning &&
            p.planes != null &&
            p.viewProj != null)
          SpaceOverlay(planes: p.planes!.planes, viewProj: p.viewProj!),
        if (p.stage != CaptureStage.scanning && p.coverageFrame != null)
          CoverageOverlay(frame: p.coverageFrame!, levels: p.coverageLevels),
        if (p.stage == CaptureStage.guided &&
            p.plan != null &&
            p.viewProj != null)
          GuideOverlay(
            plan: p.plan!,
            status: p.guideStatus,
            isDone: p.isTargetDone,
            viewProj: p.viewProj!,
            floorY: p.floorY ?? (p.cameraY - 1.4),
            cameraY: p.cameraY,
          ),
        _ShotFlash(tick: p.shotFlashTick),
        SafeArea(
          child: Column(
            children: [
              _TopBar(
                count: p.photoCount,
                fillPercent: p.coverageFrame == null ? null : p.fillPercent,
                onClose: _confirmExit,
                title: _topTitle(p),
                progress: _topProgress(p),
              ),
              const SizedBox(height: GeckoDimensions.sm),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: GeckoDimensions.md),
                child: CaptureFeedbackBanner(
                  feedback: p.feedback,
                  error: p.errorMessage,
                  message: _stageMessage(p),
                ),
              ),
              if (p.stage == CaptureStage.scanning && p.floorFound)
                Padding(
                  padding: const EdgeInsets.only(top: GeckoDimensions.sm),
                  child: _Chip(
                    icon: Icons.square_foot,
                    text: _roomInfo(p),
                  ),
                ),
              if (p.showLoopHint)
                Padding(
                  padding: const EdgeInsets.only(top: GeckoDimensions.sm),
                  child: _Chip(
                    icon: Icons.check_circle_outline,
                    text: '한 바퀴 완료! 폰 높이를 바꿔 한 바퀴 더 돌면 더 좋아요',
                  ),
                ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(
                    right: GeckoDimensions.md, bottom: GeckoDimensions.sm),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TrajectoryMinimap(
                    shots: p.trajectoryXZ,
                    current: p.currentXZ,
                    heading: p.headingXZ,
                    roomCorners: p.roomOutline?.corners(),
                    stations: _stations(p),
                    stationsDone: _stationsDone(p),
                  ),
                ),
              ),
              if (p.stage == CaptureStage.scanning)
                _ScanControls(
                  ready: p.roomReady,
                  enabled: !initializing,
                  onStart: p.startGuided,
                  onFree: p.switchToFree,
                )
              else
                _BottomControls(
                  paused: p.isPaused,
                  canShoot: !initializing && !p.hasReachedMax,
                  canFinish: p.canFinish,
                  count: p.photoCount,
                  onPause: initializing ? null : p.togglePause,
                  onShutter: p.manualCapture,
                  onFinish: _finish,
                  onSkip: p.stage == CaptureStage.guided ? p.skipTarget : null,
                ),
            ],
          ),
        ),
        if (initializing) const _InitializingOverlay(),
      ],
    );
  }
}

String? _stageMessage(ArCaptureProvider p) {
  switch (p.stage) {
    case CaptureStage.scanning:
      if (!p.floorFound) return '바닥을 천천히 비춰 주세요';
      if (!p.roomReady) {
        return '벽을 한 번씩 비춰 주세요. 흰 벽이면 벽과 바닥 경계를 비춰 주세요 (벽 ${p.wallSides}/4)';
      }
      return '공간 인식 완료! 촬영 시작을 눌러 주세요';
    case CaptureStage.guided:
      final s = p.guideStatus;
      if (s == null) return '표시된 바닥 원으로 이동하세요';
      switch (s.state) {
        case GuideState.moveTo:
          return '표시된 바닥 원으로 이동하세요 (${s.distance.toStringAsFixed(1)}m)';
        case GuideState.aim:
          return '노란 점을 가운데 원에 맞춰 주세요';
        case GuideState.hold:
          return '그대로 멈추세요';
        case GuideState.done:
          return '계획 촬영 완료!';
      }
    case CaptureStage.free:
      if (p.planComplete) return '계획 촬영 완료! 빨간 곳이 남아 있으면 비추며 보완하세요';
      return null;
  }
}

String _roomInfo(ArCaptureProvider p) {
  final o = p.roomOutline;
  final parts = <String>[];
  if (o != null) {
    parts.add('방 ${o.width.toStringAsFixed(1)}m × ${o.depth.toStringAsFixed(1)}m');
    parts.add('벽 ${o.wallSides}/4');
  }
  final f = p.floorSeconds;
  if (f != null) parts.add('바닥 ${f.toStringAsFixed(1)}초');
  final r = p.readySeconds;
  if (r != null) parts.add('완료 ${r.toStringAsFixed(1)}초');
  return parts.join(' · ');
}

String? _topTitle(ArCaptureProvider p) {
  switch (p.stage) {
    case CaptureStage.scanning:
      return '공간 인식 · ${p.scanSeconds.round()}초';
    case CaptureStage.guided:
      final fill = p.coverageFrame == null ? '' : ' · 채움 ${p.fillPercent}%';
      return '${p.guideDone} / ${p.guideTotal}$fill';
    case CaptureStage.free:
      return null;
  }
}

double? _topProgress(ArCaptureProvider p) {
  switch (p.stage) {
    case CaptureStage.scanning:
      if (!p.floorFound) return 0.1;
      if (p.roomReady) return 1;
      return 0.4 + 0.15 * p.wallSides;
    case CaptureStage.guided:
      return p.guideTotal == 0 ? 0 : p.guideDone / p.guideTotal;
    case CaptureStage.free:
      return null;
  }
}

List<List<double>> _stations(ArCaptureProvider p) {
  final plan = p.plan;
  if (plan == null) return const [];
  final out = <List<double>>[];
  var last = -1;
  for (final t in plan.targets) {
    if (t.station == last) continue;
    last = t.station;
    out.add(t.position);
  }
  return out;
}

List<bool> _stationsDone(ArCaptureProvider p) {
  final plan = p.plan;
  if (plan == null) return const [];
  final byStation = <int, bool>{};
  for (final t in plan.targets) {
    byStation[t.station] = (byStation[t.station] ?? true) && p.isTargetDone(t.id);
  }
  final keys = byStation.keys.toList()..sort();
  return [for (final k in keys) byStation[k]!];
}

/// 공간 인식 단계 하단: 촬영 시작 / 자유 촬영
class _ScanControls extends StatelessWidget {
  const _ScanControls({
    required this.ready,
    required this.enabled,
    required this.onStart,
    required this.onFree,
  });

  final bool ready;
  final bool enabled;
  final VoidCallback onStart;
  final VoidCallback onFree;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(GeckoDimensions.lg, GeckoDimensions.md,
          GeckoDimensions.lg, GeckoDimensions.lg),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            GeckoColors.darkBackground.withValues(alpha: 0.75),
            GeckoColors.darkBackground.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: Row(
        children: [
          TextButton(
            onPressed: enabled ? onFree : null,
            child: const Text('자유 촬영',
                style: TextStyle(color: GeckoColors.glassTextMuted)),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: enabled ? onStart : null,
            style: FilledButton.styleFrom(
              backgroundColor:
                  ready ? GeckoColors.secondary : GeckoColors.glassFillStrong,
              foregroundColor: GeckoColors.glassText,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            ),
            icon: Icon(ready ? Icons.play_arrow : Icons.arrow_forward),
            label: Text(ready ? '촬영 시작' : '이대로 시작'),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.count,
    this.fillPercent,
    required this.onClose,
    this.title,
    this.progress,
  });

  /// 단계별 제목·진행률(없으면 장수·채움 기준)
  final String? title;
  final double? progress;
  final int count;

  /// 비춘 표면 중 다각도로 찍힌 비율. 커버리지 정보가 없으면 null(표시 안 함).
  final int? fillPercent;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress ?? (fillPercent != null
        ? math.min(1.0, fillPercent! / 100)
        : math.min(1.0, count / ArCaptureProvider.recommendedPhotos));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          GeckoDimensions.xs, GeckoDimensions.xs, GeckoDimensions.md, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.close, color: GeckoColors.glassText),
            onPressed: onClose,
          ),
          const SizedBox(width: GeckoDimensions.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  title ?? (fillPercent == null
                      ? '$count장 / 권장 ${ArCaptureProvider.recommendedPhotos}'
                      : '$count장 · 채움 $fillPercent%'),
                  style: const TextStyle(
                    color: GeckoColors.glassText,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius:
                      BorderRadius.circular(GeckoDimensions.radiusFull),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    backgroundColor: GeckoColors.glassFillStrong,
                    color: progress >= 1
                        ? GeckoColors.success
                        : GeckoColors.secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomControls extends StatelessWidget {
  const _BottomControls({
    required this.paused,
    required this.canShoot,
    required this.canFinish,
    required this.count,
    required this.onPause,
    required this.onShutter,
    required this.onFinish,
    this.onSkip,
  });

  /// 계획 촬영이면 왼쪽 버튼이 '건너뛰기'가 된다.
  final VoidCallback? onSkip;
  final bool paused;
  final bool canShoot;
  final bool canFinish;
  final int count;
  final VoidCallback? onPause;
  final VoidCallback onShutter;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(GeckoDimensions.lg,
          GeckoDimensions.md, GeckoDimensions.lg, GeckoDimensions.lg),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            GeckoColors.darkBackground.withValues(alpha: 0.75),
            GeckoColors.darkBackground.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!canFinish)
            Padding(
              padding: const EdgeInsets.only(bottom: GeckoDimensions.sm),
              child: Text(
                '최소 ${ArCaptureProvider.minPhotos}장이 필요해요 ($count/${ArCaptureProvider.minPhotos})',
                style: const TextStyle(
                    color: GeckoColors.glassTextMuted, fontSize: 12),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              onSkip != null
                  ? _RoundAction(
                      icon: Icons.skip_next,
                      label: '건너뛰기',
                      onTap: onSkip,
                    )
                  : _RoundAction(
                      icon: paused ? Icons.play_arrow : Icons.pause,
                      label: paused ? '재개' : '일시정지',
                      onTap: onPause,
                    ),
              GestureDetector(
                onTap: canShoot ? onShutter : null,
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: GeckoColors.glassText
                          .withValues(alpha: canShoot ? 1 : 0.4),
                      width: 4,
                    ),
                  ),
                  child: Container(
                    margin: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: GeckoColors.glassText
                          .withValues(alpha: canShoot ? 0.9 : 0.3),
                    ),
                  ),
                ),
              ),
              _RoundAction(
                icon: Icons.check,
                label: '완료',
                highlighted: canFinish,
                onTap: canFinish ? onFinish : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fill = highlighted
        ? GeckoColors.secondary
        : GeckoColors.glassFillStrong;
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: Border.all(color: GeckoColors.glassBorderStrong),
              ),
              child: Icon(icon, color: GeckoColors.glassText),
            ),
            const SizedBox(height: 4),
            Text(label,
                style: const TextStyle(
                    color: GeckoColors.glassText, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: GeckoDimensions.md),
      padding: const EdgeInsets.symmetric(
          horizontal: GeckoDimensions.md, vertical: 8),
      decoration: BoxDecoration(
        color: GeckoColors.success.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: GeckoColors.glassText, size: 18),
        const SizedBox(width: 6),
        Flexible(
          child: Text(text,
              style: const TextStyle(
                  color: GeckoColors.glassText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

class _InitializingOverlay extends StatelessWidget {
  const _InitializingOverlay();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: Container(
          margin: const EdgeInsets.all(GeckoDimensions.xl),
          padding: const EdgeInsets.all(GeckoDimensions.lg),
          decoration: BoxDecoration(
            color: GeckoColors.darkBackground.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusXl),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.swap_horiz, color: GeckoColors.glassText, size: 44),
              SizedBox(height: GeckoDimensions.sm),
              Text(
                '폰을 좌우로 천천히 움직여\n공간을 인식시켜 주세요',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: GeckoColors.glassText,
                    fontSize: 15,
                    fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 샷이 저장될 때 가장자리가 잠깐 밝아진다.
class _ShotFlash extends StatelessWidget {
  const _ShotFlash({required this.tick});
  final int tick;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        key: ValueKey(tick),
        tween: Tween(begin: tick == 0 ? 0 : 0.7, end: 0),
        duration: const Duration(milliseconds: 280),
        builder: (_, v, __) => Container(
          decoration: BoxDecoration(
            border: Border.all(
                color: GeckoColors.glassText.withValues(alpha: v), width: 6),
          ),
        ),
      ),
    );
  }
}

class _InfoState extends StatelessWidget {
  const _InfoState({
    required this.icon,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    this.onBack,
  });

  final IconData icon;
  final String title;
  final String message;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(GeckoDimensions.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 56, color: GeckoColors.glassText),
            const SizedBox(height: GeckoDimensions.md),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: GeckoColors.glassText,
                    fontSize: 18,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: GeckoDimensions.sm),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: GeckoColors.glassTextMuted, fontSize: 14)),
            const SizedBox(height: GeckoDimensions.lg),
            FilledButton(onPressed: onPrimary, child: Text(primaryLabel)),
            if (onBack != null)
              TextButton(
                onPressed: onBack,
                child: const Text('돌아가기',
                    style: TextStyle(color: GeckoColors.glassTextMuted)),
              ),
          ],
        ),
      ),
    );
  }
}
