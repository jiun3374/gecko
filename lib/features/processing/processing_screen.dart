import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/gecko_button.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/scan_session.dart';
import '../../models/scan_status.dart';
import '../../repositories/storage_repository.dart';
import '../home/home_provider.dart';
import '../projects/project_provider.dart';
import 'processing_provider.dart';

class ProcessingScreen extends StatefulWidget {
  final String scanId;

  const ProcessingScreen({super.key, required this.scanId});

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen>
    with WidgetsBindingObserver {
  String? _serverId;
  bool _noServerId = false;
  ProcessingProvider? _processingProvider;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() {
      if (!mounted) return;
      final session =
          context.read<HomeProvider>().getSession(widget.scanId);
      _serverId = session?.serverId;
      if (_serverId != null) {
        _processingProvider = context.read<ProcessingProvider>();
        _processingProvider!.addListener(_onProcessingChanged);
        _processingProvider!.startPolling(_serverId!, widget.scanId);
      } else {
        setState(() => _noServerId = true);
      }
    });
  }

  @override
  void dispose() {
    _processingProvider?.removeListener(_onProcessingChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 처리 완료/실패 시 홈 화면 세션 상태를 자동 갱신.
  /// 사용자가 "3D 모델 보기" 버튼을 누르지 않고 뒤로 가도 홈에 "완료"가 표시되도록.
  void _onProcessingChanged() {
    if (!mounted) return;
    final provider = _processingProvider!;
    final homeProvider = context.read<HomeProvider>();
    final session = homeProvider.getSession(widget.scanId);
    if (session == null) return;

    if (provider.isCompleted &&
        session.status != ScanStatus.completed) {
      homeProvider.updateSessionStatus(
          widget.scanId, ScanStatus.completed);
      if (provider.modelPath != null) {
        homeProvider.updateSessionModelPath(
            widget.scanId, provider.modelPath!);
      }
      if (provider.camerasPath != null) {
        homeProvider.updateSessionCamerasPath(
            widget.scanId, provider.camerasPath!);
      }
      // 현장에서 시작된 스캔이면: 그 공정의 3D 기록으로 자동 등록 + 현장 복귀.
      // (modelPath/camerasPath는 위에서 같은 세션 객체에 이미 반영됨)
      if (session.isProjectScan) {
        _finishProjectScan(session);
      }
    } else if (provider.isFailed &&
        session.status != ScanStatus.failed) {
      homeProvider.updateSessionStatus(
          widget.scanId, ScanStatus.failed);
    }
  }

  /// 현장 스캔 완료 처리: 기록 등록 → 홈/현장 복귀 → 모델을 Storage에 업로드
  /// (업로드 완료 시 기록에 URL이 저장돼 고객도 다운로드해서 볼 수 있음).
  Future<void> _finishProjectScan(ScanSession session) async {
    final projectProvider = context.read<ProjectProvider>();
    await projectProvider.importScan(session);
    if (mounted) {
      // 홈(셸)을 스택 루트로 두고 그 위에 현장 상세를 push → 뒤로가기 정상.
      context.go('/shell');
      context.push('/project/${session.projectId}');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('3D 스캔이 현장에 추가되었습니다. 모델 업로드 중…')),
      );
    }
    // 모델/카메라를 클라우드에 업로드(백그라운드) → 고객 공유.
    final projectId = session.projectId;
    final modelPath = session.modelPath;
    if (projectId == null || modelPath == null) return;
    try {
      final storage = StorageRepository();
      final modelUrl =
          await storage.uploadModel(projectId, session.id, File(modelPath));
      String? camerasUrl;
      final cp = session.camerasPath;
      if (cp != null && File(cp).existsSync()) {
        camerasUrl =
            await storage.uploadCameras(projectId, session.id, File(cp));
      }
      await projectProvider.setRecordModelUrls(projectId, session.id,
          modelUrl: modelUrl, camerasUrl: camerasUrl);
    } catch (e) {
      debugPrint('모델 클라우드 업로드 실패: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final provider = context.read<ProcessingProvider>();
    if (state == AppLifecycleState.paused) {
      provider.stopPolling();
    } else if (state == AppLifecycleState.resumed && _serverId != null) {
      provider.startPolling(_serverId!, widget.scanId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProcessingProvider>();

    if (_noServerId) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('처리 중'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => context.go('/shell'),
          ),
        ),
        body: SafeArea(top: false, child: GeckoBackdrop(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(GeckoDimensions.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          GeckoColors.error.withValues(alpha: 0.16),
                          GeckoColors.error.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                    child: Icon(
                      Icons.cloud_off_outlined,
                      size: 44,
                      color: GeckoColors.error.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: GeckoDimensions.lg),
                  Text(
                    '서버 ID를 찾을 수 없습니다',
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: GeckoDimensions.sm),
                  Text(
                    '업로드가 정상적으로 완료되었는지 확인해주세요.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: GeckoColors.textSecondary,
                          height: 1.5,
                        ),
                  ),
                ],
              ),
            ),
          ),
        )),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('처리 중'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.go('/shell'),
        ),
      ),
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: Padding(
          padding: const EdgeInsets.all(GeckoDimensions.lg),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 학습 미리보기(서버가 스냅샷을 주면) 또는 진행률 원형
              if (provider.snapshotUrl != null && !provider.isFailed)
                _SnapshotCard(
                  url: provider.snapshotUrl!,
                  iteration: provider.snapshotIteration,
                  progress: provider.progress,
                )
              else
                _ProgressHalo(
                  progress: provider.progress,
                  isFailed: provider.isFailed,
                  isProcessing: !provider.isCompleted && !provider.isFailed,
                ),
              const SizedBox(height: GeckoDimensions.xl),

              Text(
                provider.isCompleted
                    ? '3D 모델 생성 완료!'
                    : provider.isFailed
                        ? '처리 실패'
                        : '3D 모델 생성 중',
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (!provider.isCompleted && !provider.isFailed)
                Text(
                  provider.stageLabel,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: GeckoColors.textSecondary,
                      ),
                ),
              if (!provider.isCompleted &&
                  !provider.isFailed &&
                  provider.serverMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    provider.serverMessage!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: GeckoColors.warning,
                        ),
                    textAlign: TextAlign.center,
                  ),
                ),
              if (provider.isFailed && provider.errorMessage != null)
                Text(
                  provider.errorMessage!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: GeckoColors.error,
                      ),
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: GeckoDimensions.lg),

              // 처리 단계 목록 (queued 제외)
              FadeSlideIn(
                index: 1,
                child: SoftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: GeckoDimensions.md,
                    vertical: GeckoDimensions.sm,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 1;
                          i < ProcessingProvider.stages.length;
                          i++)
                        _buildStep(
                          context,
                          ProcessingProvider.stageLabels[
                                  ProcessingProvider.stages[i]] ??
                              ProcessingProvider.stages[i],
                          provider.isStageCompleted(i),
                          isCurrent: provider.isCurrentStage(i),
                        ),
                    ],
                  ),
                ),
              ),

              const Spacer(),

              if (provider.isCompleted && provider.modelPath != null)
                _DownloadInfoCard(
                  modelPath: provider.modelPath!,
                  camerasPath: provider.camerasPath,
                ),

              if (provider.isCompleted)
                GeckoPrimaryButton(
                  text: '3D 모델 보기',
                  icon: Icons.view_in_ar,
                  onPressed: () {
                    // 다운로드 경로들을 세션에 저장
                    if (provider.modelPath != null) {
                      context.read<HomeProvider>().updateSessionModelPath(
                            widget.scanId,
                            provider.modelPath!,
                          );
                    }
                    if (provider.camerasPath != null) {
                      context.read<HomeProvider>().updateSessionCamerasPath(
                            widget.scanId,
                            provider.camerasPath!,
                          );
                    }
                    context.push('/viewer/${widget.scanId}');
                  },
                )
              else if (provider.isFailed)
                GeckoPrimaryButton(
                  text: '재시도',
                  icon: Icons.refresh,
                  onPressed: _serverId != null
                      ? () => provider.retry(_serverId!, widget.scanId)
                      : null,
                )
              else ...[
                Text(
                  '처리가 완료되면 알려드릴게요.\n앱을 닫아도 서버에서 계속 처리됩니다.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: GeckoColors.textSecondary,
                        height: 1.5,
                      ),
                ),
              ],
            ],
          ),
        ),
      )),
    );
  }

  Widget _buildStep(BuildContext context, String label, bool completed,
      {bool isCurrent = false}) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            completed
                ? Icons.check_circle
                : isCurrent
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
            size: 20,
            color: completed
                ? GeckoColors.success
                : isCurrent
                    ? GeckoColors.primary
                    : cs.onSurface.withValues(alpha: 0.25),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w400,
                  color: completed || isCurrent
                      ? null
                      : cs.onSurface.withValues(alpha: 0.45),
                ),
          ),
          if (isCurrent) ...[
            const SizedBox(width: 8),
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ],
        ],
      ),
    );
  }
}

/// 진행률 원형 + 은은한 컬러 헤일로(글로우). 처리 중에는 글로우가 살짝 강해진다.
class _ProgressHalo extends StatelessWidget {
  final double progress;
  final bool isFailed;
  final bool isProcessing;

  const _ProgressHalo({
    required this.progress,
    required this.isFailed,
    required this.isProcessing,
  });

  @override
  Widget build(BuildContext context) {
    final accent = isFailed ? GeckoColors.error : GeckoColors.primary;
    final glowAlpha = isProcessing ? 0.32 : 0.18;

    return SizedBox(
      width: 200,
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 뒤에 깔리는 헤일로(글로우 링)
          AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            width: 176,
            height: 176,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  GeckoColors.roseGold.withValues(alpha: glowAlpha * 0.5),
                  accent.withValues(alpha: glowAlpha),
                  accent.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.7, 1.0],
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: glowAlpha * 0.6),
                  blurRadius: isProcessing ? 36 : 22,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
          SizedBox(
            width: 160,
            height: 160,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 8,
              strokeCap: StrokeCap.round,
              backgroundColor: GeckoColors.primary.withValues(alpha: 0.15),
              color: accent,
            ),
          ),
          Text(
            '${(progress * 100).toInt()}%',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
          ),
        ],
      ),
    );
  }
}

class _DownloadInfoCard extends StatelessWidget {
  final String modelPath;
  final String? camerasPath;

  const _DownloadInfoCard({
    required this.modelPath,
    this.camerasPath,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: GeckoDimensions.md),
      padding: const EdgeInsets.all(GeckoDimensions.md),
      decoration: BoxDecoration(
        color: GeckoColors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
        border: Border.all(color: GeckoColors.success.withValues(alpha: 0.3)),
        boxShadow: GeckoColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFileRow('3D 모델', modelPath),
          if (camerasPath != null) ...[
            const SizedBox(height: 8),
            _buildFileRow('카메라 메타', camerasPath!),
          ],
        ],
      ),
    );
  }

  Widget _buildFileRow(String label, String path) {
    return FutureBuilder<int>(
      future: File(path).length(),
      builder: (context, snapshot) {
        final ok = snapshot.hasData;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              ok ? Icons.check_circle : Icons.error_outline,
              size: 16,
              color: ok ? GeckoColors.success : GeckoColors.error,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (ok)
                        Text(
                          _formatSize(snapshot.data!),
                          style: const TextStyle(
                            fontSize: 12,
                            color: GeckoColors.textSecondary,
                          ),
                        )
                      else if (snapshot.connectionState ==
                          ConnectionState.waiting)
                        const Text(
                          '확인 중...',
                          style: TextStyle(
                            fontSize: 12,
                            color: GeckoColors.textSecondary,
                          ),
                        )
                      else
                        const Text(
                          '파일 없음',
                          style: TextStyle(
                            fontSize: 12,
                            color: GeckoColors.error,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    path,
                    style: const TextStyle(
                      fontSize: 10,
                      color: GeckoColors.textSecondary,
                      fontFamily: 'monospace',
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

/// 학습 중 스냅샷: 새 이미지가 오면 부드럽게 바뀌고, 아래에 학습 횟수·진행률.
class _SnapshotCard extends StatelessWidget {
  const _SnapshotCard({required this.url, this.iteration, required this.progress});

  final String url;
  final int? iteration;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
        border: Border.all(color: dark ? GeckoColors.darkDivider : GeckoColors.border),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AspectRatio(
          aspectRatio: 4 / 3,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            child: Image.network(
              url,
              key: ValueKey(url),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => const Center(
                child: Icon(Icons.image_not_supported_outlined, color: GeckoColors.textSecondary),
              ),
            ),
          ),
        ),
        LinearProgressIndicator(
          value: progress.clamp(0.0, 1.0),
          minHeight: 4,
          color: GeckoColors.secondary,
          backgroundColor: GeckoColors.secondary.withValues(alpha: 0.15),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: GeckoDimensions.md, vertical: GeckoDimensions.sm),
          child: Row(children: [
            const Icon(Icons.auto_awesome, size: 16, color: GeckoColors.secondary),
            const SizedBox(width: 6),
            Text(
              iteration == null ? '학습 미리보기' : '학습 미리보기 · ${iteration!}회',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Text('${(progress * 100).round()}%',
                style: const TextStyle(fontSize: 13, color: GeckoColors.textSecondary)),
          ]),
        ),
      ]),
    );
  }
}
