import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/capture_mode.dart';
import '../../models/project.dart';
import '../../models/project_status.dart';
import '../../models/scan_session.dart';
import '../../models/scan_status.dart';
import '../../services/local_storage_service.dart';
import '../home/home_provider.dart';
import 'project_provider.dart';

/// 홈 화면 = 현장(프로젝트) 목록. (인테리어 시공 기록 앱 전환)
class ProjectsHomeScreen extends StatelessWidget {
  const ProjectsHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final projects = provider.projects;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '현장',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
        ),
        automaticallyImplyLeading: false,
        actions: [
          if (kDebugMode)
            IconButton(
              icon: const Icon(Icons.science_outlined),
              tooltip: '샘플 3D 모델 (디버그)',
              onPressed: () => _loadSampleModel(context),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: GeckoBackdrop(
        child:
            provider.isLoading
                ? const Center(child: CircularProgressIndicator())
                : projects.isEmpty
                ? const _EmptyState()
                : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    GeckoDimensions.md,
                    GeckoDimensions.sm,
                    GeckoDimensions.md,
                    GeckoDimensions.xxl + GeckoDimensions.xl,
                  ),
                  itemCount: projects.length,
                  separatorBuilder:
                      (_, __) => const SizedBox(height: GeckoDimensions.md),
                  itemBuilder:
                      (context, i) => FadeSlideIn(
                        index: i,
                        child: _ProjectCard(
                          project: projects[i],
                          onTap:
                              () => context.push('/project/${projects[i].id}'),
                          onDelete: () => _confirmDelete(context, projects[i]),
                        ),
                      ),
                ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showNewProjectDialog(context),
        icon: const Icon(Icons.add),
        label: const Text(
          '새 현장',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  void _showNewProjectDialog(BuildContext context) {
    final nameController = TextEditingController();
    final clientController = TextEditingController();

    showGeckoDialog(
      context: context,
      builder:
          (ctx) => GeckoDialog(
            title: '새 현장',
            icon: Icons.add_home_work_outlined,
            iconColor: GeckoColors.roseGold,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '현장명',
                    hintText: '예: 강남 ㅇㅇ아파트 리모델링',
                  ),
                ),
                const SizedBox(height: GeckoDimensions.sm),
                TextField(
                  controller: clientController,
                  decoration: const InputDecoration(labelText: '고객명 (선택)'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () async {
                  final name = nameController.text.trim();
                  if (name.isEmpty) return;
                  final client = clientController.text.trim();
                  final id = await context
                      .read<ProjectProvider>()
                      .createProject(
                        name,
                        clientName: client.isEmpty ? null : client,
                      );
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (context.mounted) context.push('/project/$id');
                },
                child: const Text('만들기'),
              ),
            ],
          ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Project project) async {
    final ok = await showGeckoConfirm(
      context: context,
      title: '현장 삭제',
      message: '"${project.name}" 현장과 모든 공정·기록을 삭제하시겠습니까?',
      confirmText: '삭제',
      destructive: true,
    );
    if (ok && context.mounted) {
      context.read<ProjectProvider>().deleteProject(project.id);
    }
  }

  /// [디버그 전용] assets/sample 의 PLY+cameras.json 을 ScanSession으로 등록 후
  /// 뷰어로 직행 — 서버/촬영 없이 3D 뷰어 렌더를 단독 테스트하는 진입점.
  /// (기존 파이프라인 보존용. HomeProvider/ScanSession 그대로 사용)
  Future<void> _loadSampleModel(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final home = context.read<HomeProvider>();
    final router = GoRouter.of(context);
    try {
      final scanId = const Uuid().v4();
      final storage = LocalStorageService();
      final dir = await storage.getScanDirectory(scanId);
      if (!await dir.exists()) await dir.create(recursive: true);

      final modelPath = '${dir.path}/model.ply';
      final camerasPath = '${dir.path}/cameras.json';
      final ply = await rootBundle.load('assets/sample/model.ply');
      await File(modelPath).writeAsBytes(ply.buffer.asUint8List());
      final cams = await rootBundle.load('assets/sample/cameras.json');
      await File(camerasPath).writeAsBytes(cams.buffer.asUint8List());

      await home.addOrUpdateSession(
        ScanSession(
          id: scanId,
          name: '샘플 모델 (디버그)',
          createdAt: DateTime.now(),
          captureMode: CaptureMode.video,
          status: ScanStatus.completed,
          modelPath: modelPath,
          camerasPath: camerasPath,
        ),
      );
      router.push('/viewer/$scanId');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('샘플 로드 실패: $e')));
    }
  }
}

// ══════════════════════════════════════════════════════════════════════
// Empty state
// ══════════════════════════════════════════════════════════════════════

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GeckoDimensions.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 116,
              height: 116,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    GeckoColors.roseGold.withValues(alpha: 0.16),
                    GeckoColors.roseGold.withValues(alpha: 0.0),
                  ],
                ),
              ),
              child: Icon(
                Icons.home_work_outlined,
                size: 52,
                color: GeckoColors.roseGold.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: GeckoDimensions.lg),
            Text(
              '아직 등록된 현장이 없습니다',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: GeckoDimensions.sm),
            Text(
              '아래 + 버튼으로 첫 현장을 만들어\n시공 전·중·후 기록을 시작하세요.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: cs.onSurface.withValues(alpha: 0.55),
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Project card
// ══════════════════════════════════════════════════════════════════════

class _ProjectCard extends StatelessWidget {
  final Project project;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ProjectCard({
    required this.project,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final subtitle = [
      if (project.clientName != null && project.clientName!.isNotEmpty)
        project.clientName!,
      if (project.address != null && project.address!.isNotEmpty)
        project.address!,
    ].join(' · ');

    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(GeckoDimensions.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Thumbnail(path: project.thumbnailPath, color: cs.primary),
              const SizedBox(width: GeckoDimensions.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              _StatusChip(status: project.status),
              PopupMenuButton<String>(
                icon: Icon(
                  Icons.more_vert,
                  color: cs.onSurface.withValues(alpha: 0.5),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
                ),
                onSelected: (v) {
                  if (v == 'delete') onDelete();
                },
                itemBuilder:
                    (_) => const [
                      PopupMenuItem(value: 'delete', child: Text('삭제')),
                    ],
              ),
            ],
          ),
          const SizedBox(height: GeckoDimensions.md),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    GeckoDimensions.radiusFull,
                  ),
                  child: LinearProgressIndicator(
                    value: project.progress,
                    minHeight: 7,
                    backgroundColor: cs.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation(
                      project.status == ProjectStatus.completed
                          ? GeckoColors.success
                          : cs.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: GeckoDimensions.sm),
              Text(
                '${(project.progress * 100).round()}%',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          const SizedBox(height: GeckoDimensions.xs),
          Text(
            '공정 ${project.stages.length} · 기록 ${project.recordCount}',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: cs.onSurface.withValues(alpha: 0.55),
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final String? path;
  final Color color;

  const _Thumbnail({required this.path, required this.color});

  @override
  Widget build(BuildContext context) {
    const size = 52.0;
    if (path != null && File(path!).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        child: Image.file(
          File(path!),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0.18),
            color.withValues(alpha: 0.08),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
      ),
      child: Icon(Icons.home_work_outlined, color: color),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final ProjectStatus status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final Color color;
    switch (status) {
      case ProjectStatus.inProgress:
        color = GeckoColors.info;
      case ProjectStatus.completed:
        color = GeckoColors.success;
      case ProjectStatus.onHold:
        color = GeckoColors.warning;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
