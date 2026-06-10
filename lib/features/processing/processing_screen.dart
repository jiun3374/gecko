import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_button.dart';
import '../../models/scan_status.dart';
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
        context.read<ProjectProvider>().importScan(session);
        if (mounted) context.go('/project/${session.projectId}');
      }
    } else if (provider.isFailed &&
        session.status != ScanStatus.failed) {
      homeProvider.updateSessionStatus(
          widget.scanId, ScanStatus.failed);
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
            onPressed: () => context.go('/home'),
          ),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              '서버 ID를 찾을 수 없습니다.\n업로드가 정상적으로 완료되었는지 확인해주세요.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: GeckoColors.textSecondary),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('처리 중'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.go('/home'),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(GeckoDimensions.lg),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // 진행률 원형
            SizedBox(
              width: 160,
              height: 160,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 160,
                    height: 160,
                    child: CircularProgressIndicator(
                      value: provider.progress,
                      strokeWidth: 8,
                      backgroundColor:
                          GeckoColors.primary.withValues(alpha: 0.15),
                      color: provider.isFailed
                          ? GeckoColors.error
                          : GeckoColors.primary,
                    ),
                  ),
                  Text(
                    '${(provider.progress * 100).toInt()}%',
                    style: TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w700,
                      color: provider.isFailed
                          ? GeckoColors.error
                          : GeckoColors.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: GeckoDimensions.xl),

            Text(
              provider.isCompleted
                  ? '3D 모델 생성 완료!'
                  : provider.isFailed
                      ? '처리 실패'
                      : '3D 모델 생성 중',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (!provider.isCompleted && !provider.isFailed)
              Text(
                provider.stageLabel,
                style: const TextStyle(
                  fontSize: 14,
                  color: GeckoColors.textSecondary,
                ),
              ),
            if (provider.isFailed && provider.errorMessage != null)
              Text(
                provider.errorMessage!,
                style: const TextStyle(
                  fontSize: 14,
                  color: GeckoColors.error,
                ),
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: GeckoDimensions.lg),

            // 처리 단계 목록 (queued 제외)
            for (int i = 1;
                i < ProcessingProvider.stages.length;
                i++)
              _buildStep(
                ProcessingProvider.stageLabels[
                        ProcessingProvider.stages[i]] ??
                    ProcessingProvider.stages[i],
                provider.isStageCompleted(i),
                isCurrent: provider.isCurrentStage(i),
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
                style: TextStyle(
                  fontSize: 13,
                  color: GeckoColors.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStep(String label, bool completed,
      {bool isCurrent = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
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
                    : GeckoColors.textSecondary.withValues(alpha: 0.3),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
              color: completed || isCurrent
                  ? null
                  : GeckoColors.textSecondary.withValues(alpha: 0.5),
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
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        border: Border.all(color: GeckoColors.success.withValues(alpha: 0.3)),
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
