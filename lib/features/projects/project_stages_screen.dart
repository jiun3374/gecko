import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/import_progress.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/capture_mode.dart';
import '../../models/project.dart';
import '../../models/project_status.dart';
import '../../models/record_phase.dart';
import '../../models/record_type.dart';
import '../../models/scan_session.dart';
import '../../models/scan_status.dart';
import '../../models/site_record.dart';
import '../../models/stage.dart';
import '../../models/photo.dart';
import '../../models/video.dart';
import '../../repositories/scan_repository.dart';
import '../../services/api_service.dart';
import '../../services/local_storage_service.dart';
import '../../services/scan_resume_service.dart';
import '../capture/ar_capture_provider.dart';
import '../home/home_provider.dart';
import 'project_provider.dart';

/// 공정·기록 화면 — 공정(Stage)별로 기록(SiteRecord)을 모아 보여준다.
/// 사진 기록 추가는 서버 없이 동작. 영상/3D 스캔 기록은 파이프라인 연결(작업 #3).
class ProjectStagesScreen extends StatelessWidget {
  final String projectId;

  const ProjectStagesScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final project = provider.getProject(projectId);

    if (project == null) {
      return Scaffold(
        appBar: const GeckoAppBar(title: '현장'),
        body: SafeArea(top: false, child: const Center(child: Text('현장을 찾을 수 없습니다'))),
      );
    }

    return Scaffold(
      appBar: GeckoAppBar(
        title: '공정·기록',
        actions: [
          IconButton(
            icon: const Icon(Icons.compare_outlined),
            tooltip: '전/후 비교',
            onPressed: () => context.push('/compare/$projectId'),
          ),
          PopupMenuButton<ProjectStatus>(
            icon: const Icon(Icons.flag_outlined),
            tooltip: '상태 변경',
            onSelected: (s) =>
                context.read<ProjectProvider>().updateProjectStatus(
                      projectId,
                      s,
                    ),
            itemBuilder: (_) => [
              for (final s in ProjectStatus.values)
                PopupMenuItem(value: s, child: Text(s.label)),
            ],
          ),
        ],
      ),
      body: SafeArea(top: false, child: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.md,
            GeckoDimensions.xxl + GeckoDimensions.lg,
          ),
          children: [
            // 처리 중 화면을 나간 스캔이 서버에서 완료됐으면 자동으로 이어붙임.
            _ResumeOnEnter(projectId: projectId),
            _Header(project: project),
            const SizedBox(height: GeckoDimensions.lg),
            Row(
              children: [
                Text(
                  '공정',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                Text(
                  '${project.stages.length}개',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: GeckoDimensions.sm),
            if (project.stages.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: GeckoDimensions.xl),
                child: Center(
                  child: Text('아직 공정이 없습니다.\n공정을 추가해 기록을 시작하세요.',
                      textAlign: TextAlign.center),
                ),
              )
            else
              for (final (i, stage) in project.stages.indexed)
                FadeSlideIn(
                  index: i,
                  child: _StageSection(
                    projectId: projectId,
                    stage: stage,
                  ),
                ),
          ],
        ),
      )),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddStageDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('공정 추가'),
      ),
    );
  }

  void _showAddStageDialog(BuildContext context) {
    final controller = TextEditingController();
    showGeckoDialog(
      context: context,
      builder: (ctx) => GeckoDialog(
        title: '공정 추가',
        icon: Icons.layers_outlined,
        iconColor: GeckoColors.roseGold,
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '공정명',
            hintText: '예: 철거, 목공, 도배',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isEmpty) return;
              context.read<ProjectProvider>().addStage(projectId, name);
              Navigator.pop(ctx);
            },
            child: const Text('추가'),
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Header
// ══════════════════════════════════════════════════════════════════════

class _Header extends StatelessWidget {
  final Project project;
  const _Header({required this.project});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final info = [
      if (project.clientName?.isNotEmpty ?? false) project.clientName!,
      if (project.address?.isNotEmpty ?? false) project.address!,
    ].join('  ·  ');

    return SoftCard(
      padding: const EdgeInsets.all(GeckoDimensions.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  project.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: GeckoDimensions.sm),
              _StatusChip(status: project.status),
            ],
          ),
          if (info.isNotEmpty) ...[
            const SizedBox(height: GeckoDimensions.sm),
            Text(
              info,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: cs.onSurface.withValues(alpha: 0.7),
                  ),
            ),
          ],
          const SizedBox(height: GeckoDimensions.md),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius:
                      BorderRadius.circular(GeckoDimensions.radiusFull),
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
                '${(project.progress * 100).round()}% 완료',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface.withValues(alpha: 0.7),
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Stage section
// ══════════════════════════════════════════════════════════════════════

class _StageSection extends StatelessWidget {
  final String projectId;
  final Stage stage;

  const _StageSection({required this.projectId, required this.stage});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: GeckoDimensions.md),
      child: SoftCard(
        padding: EdgeInsets.zero,
        radius: GeckoDimensions.radiusLg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          // 공정 헤더
          Padding(
            padding: const EdgeInsets.fromLTRB(
                GeckoDimensions.md, GeckoDimensions.sm, GeckoDimensions.xs,
                GeckoDimensions.sm),
            child: Row(
              children: [
                Icon(
                  stage.isCompleted
                      ? Icons.check_circle
                      : Icons.layers_outlined,
                  size: 20,
                  color: stage.isCompleted ? GeckoColors.success : cs.primary,
                ),
                const SizedBox(width: GeckoDimensions.sm),
                Expanded(
                  child: Text(
                    stage.name,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '기록 ${stage.recordCount}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (v) => _onStageAction(context, v),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'complete',
                      child: Text(stage.isCompleted ? '완료 해제' : '완료 처리'),
                    ),
                    const PopupMenuItem(value: 'rename', child: Text('이름 변경')),
                    const PopupMenuItem(value: 'delete', child: Text('삭제')),
                  ],
                ),
              ],
            ),
          ),
          // 기록 그리드
          if (stage.records.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, 0,
                  GeckoDimensions.md, GeckoDimensions.sm),
              child: _RecordGrid(records: stage.records, projectId: projectId),
            ),
          // 진행 중인 3D 스캔(업로드 대기·업로드 중·처리 중·실패) — 나갔다 와도 여기서 다시 진행 화면으로
          _PendingScans(projectId: projectId, stageId: stage.id),
          // 이 공정의 3D 모델 바로 보기 (스캔 결과가 있으면)
          Builder(builder: (context) {
            final models = stage.records
                .where((r) =>
                    r.type == RecordType.scan3d && r.hasViewableModel)
                .toList()
              ..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
            if (models.isEmpty) return const SizedBox.shrink();
            final latest = models.first;
            return Padding(
              padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, 0,
                  GeckoDimensions.md, GeckoDimensions.xs),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => context
                      .push('/record-view/$projectId/${latest.id}'),
                  icon: const Icon(Icons.view_in_ar_outlined, size: 18),
                  label: Text(models.length > 1
                      ? '3D 모델 보기 (최신 · 총 ${models.length})'
                      : '3D 모델 보기'),
                ),
              ),
            );
          }),
          // 기록 추가
          Padding(
            padding: const EdgeInsets.fromLTRB(GeckoDimensions.sm, 0,
                GeckoDimensions.sm, GeckoDimensions.xs),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _addRecord(context),
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: const Text('기록 추가'),
              ),
            ),
          ),
          ],
        ),
      ),
    );
  }

  void _onStageAction(BuildContext context, String action) {
    final provider = context.read<ProjectProvider>();
    switch (action) {
      case 'complete':
        provider.setStageCompleted(projectId, stage.id, !stage.isCompleted);
      case 'rename':
        _renameStage(context);
      case 'delete':
        _confirmDeleteStage(context);
    }
  }

  Future<void> _confirmDeleteStage(BuildContext context) async {
    final provider = context.read<ProjectProvider>();
    final ok = await showGeckoConfirm(
      context: context,
      title: '공정 삭제',
      message: '"${stage.name}" 공정과 모든 기록을 삭제하시겠습니까?',
      confirmText: '삭제',
      destructive: true,
    );
    if (ok) {
      provider.deleteStage(projectId, stage.id);
    }
  }

  void _renameStage(BuildContext context) {
    final controller = TextEditingController(text: stage.name);
    showGeckoDialog(
      context: context,
      builder: (ctx) => GeckoDialog(
        title: '공정 이름 변경',
        icon: Icons.edit_outlined,
        iconColor: GeckoColors.roseGold,
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                context
                    .read<ProjectProvider>()
                    .renameStage(projectId, stage.id, name);
              }
              Navigator.pop(ctx);
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }

  /// 기록 종류 선택 시트 → 사진은 즉시, 영상/3D는 안내(작업 #3).
  void _addRecord(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: GeckoDimensions.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const _SheetLeading(icon: Icons.photo_library_outlined),
                title: const Text('사진'),
                subtitle: const Text('갤러리에서 선택'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickPhotos(context);
                },
              ),
              ListTile(
                leading: const _SheetLeading(icon: Icons.view_in_ar_outlined),
                title: const Text('3D 스캔'),
                subtitle: const Text('영상 → 서버에서 3D 모델 생성'),
                onTap: () {
                  Navigator.pop(ctx);
                  _start3dScan(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickPhotos(BuildContext context) async {
    final phase = await _choosePhase(context);
    if (phase == null) return;
    if (!context.mounted) return;

    final provider = context.read<ProjectProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final storage = LocalStorageService();

    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: true,
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('사진 선택 실패: $e')));
      return;
    }
    if (result == null || result.files.isEmpty) return;

    final projectDir = await storage.getProjectDirectory(projectId);
    final recordsDir = Directory('${projectDir.path}/records');
    if (!await recordsDir.exists()) {
      await recordsDir.create(recursive: true);
    }

    const uuid = Uuid();
    String? firstPath;
    for (final f in result.files) {
      final src = f.path;
      if (src == null) continue;
      final ext = f.extension ?? 'jpg';
      final id = uuid.v4();
      final destPath = '${recordsDir.path}/$id.$ext';
      try {
        await File(src).copy(destPath);
      } catch (_) {
        continue;
      }
      firstPath ??= destPath;
      await provider.addRecord(
        projectId,
        stage.id,
        SiteRecord(
          id: id,
          type: RecordType.photo,
          phase: phase,
          capturedAt: DateTime.now(),
          filePath: destPath,
          thumbnailPath: destPath,
        ),
      );
    }
    if (firstPath != null) {
      await provider.setThumbnailIfEmpty(projectId, firstPath);
    }
  }

  /// 3D 스캔 시작: 시점 선택 → 입력 방식(촬영/갤러리) → 기존 파이프라인 진입.
  /// 세션에 현장/공정/시점 태그를 달아두면, 처리 완료 시 자동으로 이 공정의
  /// 3D 기록으로 등록되고 현장으로 복귀한다(processing_screen 훅).
  Future<void> _start3dScan(BuildContext context) async {
    final phase = await _choosePhase(context);
    if (phase == null || !context.mounted) return;

    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: GeckoDimensions.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const _SheetLeading(icon: Icons.camera_alt_outlined),
                title: const Text('사진 촬영 (권장)'),
                subtitle: const Text('걸어 다니면 자동으로 찍어요'),
                onTap: () => Navigator.pop(ctx, 'photo'),
              ),
              ListTile(
                leading: const _SheetLeading(icon: Icons.videocam_outlined),
                title: const Text('영상 촬영'),
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
              ListTile(
                leading: const _SheetLeading(icon: Icons.photo_library_outlined),
                title: const Text('갤러리 사진'),
                subtitle: const Text('찍어 둔 사진 여러 장 선택 (30장 이상 권장)'),
                onTap: () => Navigator.pop(ctx, 'gallery_photos'),
              ),
              ListTile(
                leading: const _SheetLeading(icon: Icons.video_library_outlined),
                title: const Text('갤러리 영상'),
                onTap: () => Navigator.pop(ctx, 'gallery'),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !context.mounted) return;

    final home = context.read<HomeProvider>();
    final scanName = '${stage.name} 3D 스캔';

    if (source == 'photo') {
      final scanId = await home.createSession(
        scanName,
        CaptureMode.photo,
        projectId: projectId,
        stageId: stage.id,
        recordPhase: phase.name,
      );
      if (context.mounted) context.push('/capture/$scanId');
      return;
    }

    if (source == 'camera') {
      final scanId = await home.createSession(
        scanName,
        CaptureMode.video,
        projectId: projectId,
        stageId: stage.id,
        recordPhase: phase.name,
      );
      if (context.mounted) context.push('/capture/$scanId');
      return;
    }

    if (source == 'gallery_photos') {
      await _importGalleryPhotos(context, home, scanName, phase);
      return;
    }

    // 갤러리 영상 → 업로드 화면 직행 (촬영 단계 생략)
    final messenger = ScaffoldMessenger.of(context);
    final storage = LocalStorageService();
    FilePickerResult? result;
    ImportProgress? progress;
    void showProgress(String msg) {
      if (progress == null && context.mounted) {
        progress = ImportProgress.show(context, message: msg);
      } else {
        progress?.update(msg);
      }
    }

    try {
      // 고른 뒤 앱으로 가져오는(캐시 복사) 동안에도 진행 창을 띄운다
      result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        onFileLoading: (s) {
          if (s == FilePickerStatus.picking) showProgress('영상 불러오는 중...');
        },
      );
    } catch (e) {
      progress?.close();
      messenger.showSnackBar(SnackBar(content: Text('영상 선택 실패: $e')));
      return;
    }
    if (result == null || result.files.isEmpty) {
      progress?.close();
      return;
    }
    final picked = result.files.first.path;
    if (picked == null) {
      progress?.close();
      messenger.showSnackBar(
        const SnackBar(content: Text('선택한 영상 경로를 읽을 수 없습니다')),
      );
      return;
    }
    showProgress('영상 준비 중...');

    final scanId = await home.createSession(
      scanName,
      CaptureMode.video,
      projectId: projectId,
      stageId: stage.id,
      recordPhase: phase.name,
    );
    final dir = await storage.getScanDirectory(scanId);
    if (!await dir.exists()) await dir.create(recursive: true);
    final destPath = '${dir.path}/video.mp4';
    try {
      await File(picked).copy(destPath);
    } catch (e) {
      progress?.close();
      messenger.showSnackBar(SnackBar(content: Text('영상 복사 실패: $e')));
      return;
    }
    final video = Video(
      id: const Uuid().v4(),
      scanId: scanId,
      filePath: destPath,
      capturedAt: DateTime.now(),
    );
    await storage.saveVideo(scanId, video);
    await home.updateSessionVideoPath(scanId, destPath);
    await home.updateSessionStatus(scanId, ScanStatus.readyToUpload);
    progress?.close();
    if (context.mounted) context.push('/upload/$scanId');
  }

  /// 갤러리 사진 여러 장 → 사진 세션으로 복사 → 업로드 화면 직행.
  /// 위치 정보(pose)는 없으므로 서버가 COLMAP으로 계산한다.
  Future<void> _importGalleryPhotos(
    BuildContext context,
    HomeProvider home,
    String scanName,
    RecordPhase phase,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    FilePickerResult? result;
    ImportProgress? progress;
    void showProgress(String msg, {double? value}) {
      if (progress == null && context.mounted) {
        progress = ImportProgress.show(context, message: msg);
      }
      progress?.update(msg, value: value);
    }

    try {
      // 여러 장을 고르면 앱으로 가져오는(캐시 복사) 데 몇 초 걸린다 → 그동안 진행 창
      result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: true,
        onFileLoading: (s) {
          if (s == FilePickerStatus.picking) showProgress('사진 불러오는 중...');
        },
      );
    } catch (e) {
      progress?.close();
      messenger.showSnackBar(SnackBar(content: Text('사진 선택 실패: $e')));
      return;
    }
    if (result == null || result.files.isEmpty) {
      progress?.close();
      return;
    }
    final paths = result.files.map((f) => f.path).whereType<String>().toList();
    if (paths.length < 3) {
      progress?.close();
      messenger.showSnackBar(
        const SnackBar(content: Text('사진은 3장 이상 골라 주세요 (30장 이상 권장)')),
      );
      return;
    }

    final scanId = await home.createSession(
      scanName,
      CaptureMode.photo,
      projectId: projectId,
      stageId: stage.id,
      recordPhase: phase.name,
    );
    final storage = LocalStorageService();
    final dir = await storage.getScanDirectory(scanId);
    if (!await dir.exists()) await dir.create(recursive: true);
    final photos = <Photo>[];
    for (var i = 0; i < paths.length; i++) {
      showProgress('사진 정리 중 ${i + 1} / ${paths.length}', value: (i + 1) / paths.length);
      final ext = paths[i].toLowerCase().endsWith('.png') ? 'png' : 'jpg';
      final dest = '${dir.path}/photo_${(i + 1).toString().padLeft(3, '0')}.$ext';
      try {
        await File(paths[i]).copy(dest);
      } catch (e) {
        progress?.close();
        messenger.showSnackBar(SnackBar(content: Text('사진 복사 실패: $e')));
        return;
      }
      photos.add(Photo(
        id: const Uuid().v4(),
        scanId: scanId,
        filePath: dest,
        capturedAt: DateTime.now(),
      ));
    }
    await storage.savePhotos(scanId, photos);
    await home.updateSessionStatus(scanId, ScanStatus.readyToUpload);
    progress?.close();
    if (context.mounted) context.push('/upload/$scanId');
  }

  Future<RecordPhase?> _choosePhase(BuildContext context) {
    return showGeckoDialog<RecordPhase>(
      context: context,
      builder: (ctx) => GeckoDialog(
        title: '시공 시점',
        icon: Icons.schedule_outlined,
        iconColor: GeckoColors.roseGold,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in RecordPhase.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.circular(GeckoDimensions.radiusMd),
                ),
                title: Text(p.label),
                onTap: () => Navigator.pop(ctx, p),
              ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Record grid
// ══════════════════════════════════════════════════════════════════════

class _RecordGrid extends StatelessWidget {
  final List<SiteRecord> records;
  final String projectId;
  const _RecordGrid({required this.records, required this.projectId});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: GeckoDimensions.xs,
        mainAxisSpacing: GeckoDimensions.xs,
      ),
      itemCount: records.length,
      itemBuilder: (context, i) =>
          _RecordTile(record: records[i], projectId: projectId),
    );
  }
}

class _RecordTile extends StatelessWidget {
  final SiteRecord record;
  final String projectId;
  const _RecordTile({required this.record, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasImage = record.type == RecordType.photo &&
        record.thumbnailPath != null &&
        File(record.thumbnailPath!).existsSync();
    final isScan = record.type == RecordType.scan3d;

    return GestureDetector(
      onTap: hasImage
          ? () => _showPhoto(context)
          : (isScan && record.hasViewableModel)
              ? () => context.push('/record-view/$projectId/${record.id}')
              : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasImage)
              Image.file(File(record.thumbnailPath!), fit: BoxFit.cover)
            else
              Container(
                color: cs.surfaceContainerHighest,
                child: Icon(
                  record.type == RecordType.video
                      ? Icons.videocam
                      : Icons.view_in_ar,
                  color: cs.onSurfaceVariant,
                ),
              ),
            // phase 태그
            Positioned(
              left: 4,
              top: 4,
              child: _PhaseTag(phase: record.phase.label),
            ),
          ],
        ),
      ),
    );
  }

  void _showPhoto(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(GeckoDimensions.md),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(child: Image.file(File(record.filePath!))),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
            if (record.caption != null && record.caption!.isNotEmpty)
              Positioned(
                left: 12,
                bottom: 12,
                child: Text(
                  record.caption!,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 바텀시트 ListTile 의 leading — 부드러운 원형 틴트 배경의 아이콘.
class _SheetLeading extends StatelessWidget {
  final IconData icon;
  const _SheetLeading({required this.icon});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: GeckoColors.roseGold.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 20, color: cs.primary),
    );
  }
}

class _PhaseTag extends StatelessWidget {
  final String phase;
  const _PhaseTag({required this.phase});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: Text(
        phase,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Status chip (상세 헤더용)
// ══════════════════════════════════════════════════════════════════════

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

// ══════════════════════════════════════════════════════════════════════
// 현장 진입 시 처리 중이던 스캔 자동 이어붙이기 (렌더 없음)
// ══════════════════════════════════════════════════════════════════════

/// 이 공정에서 아직 끝나지 않은 3D 스캔 목록. 누르면 처리 화면(진행 상황·미리보기) 또는 업로드 화면으로.
class _PendingScans extends StatelessWidget {
  const _PendingScans({required this.projectId, required this.stageId});

  final String projectId;
  final String stageId;

  @override
  Widget build(BuildContext context) {
    final sessions = context
        .watch<HomeProvider>()
        .sessions
        .where((s) =>
            s.projectId == projectId &&
            s.stageId == stageId &&
            (s.status == ScanStatus.processing ||
                s.status == ScanStatus.uploading ||
                s.status == ScanStatus.readyToUpload ||
                s.status == ScanStatus.failed ||
                // 찍다가 나간 스캔(사진이 남아 있음) — 이어 찍기·업로드
                ((s.status == ScanStatus.capturing || s.status == ScanStatus.created) &&
                    s.photoCount > 0)))
        .toList();
    if (sessions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          GeckoDimensions.md, 0, GeckoDimensions.md, GeckoDimensions.sm),
      child: Column(children: [
        for (final s in sessions) _PendingScanTile(session: s),
      ]),
    );
  }
}

class _PendingScanTile extends StatelessWidget {
  const _PendingScanTile({required this.session});

  final ScanSession session;

  bool get _capturing =>
      session.status == ScanStatus.capturing || session.status == ScanStatus.created;

  Future<void> _uploadNow(BuildContext context) async {
    await context.read<HomeProvider>().updateSessionStatus(session.id, ScanStatus.readyToUpload);
    if (context.mounted) context.push('/upload/${session.id}');
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showGeckoConfirm(
      context: context,
      title: '찍어 둔 사진을 지울까요?',
      message: '${session.photoCount}장이 삭제되고 되돌릴 수 없어요.',
      confirmText: '삭제',
      destructive: true,
    );
    if (ok == true && context.mounted) {
      await context.read<HomeProvider>().deleteSession(session.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final processing = session.status == ScanStatus.processing;
    if (_capturing) {
      final min = ArCaptureProvider.minPhotos;
      final enough = session.photoCount >= min;
      const color = GeckoColors.secondary;
      return Container(
        key: ValueKey('resume-scan-${session.id}'),
        margin: const EdgeInsets.only(top: GeckoDimensions.xs),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.sm,
              GeckoDimensions.xs, GeckoDimensions.sm),
          child: Row(children: [
            const Icon(Icons.camera_alt_outlined, color: color),
            const SizedBox(width: GeckoDimensions.sm),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('촬영 중이던 스캔 · ${session.photoCount}장',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  enough ? '이어 찍거나 지금 업로드할 수 있어요' : '업로드는 $min장부터 · ${min - session.photoCount}장 더',
                  style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6)),
                ),
              ]),
            ),
            IconButton(
              tooltip: '이어 찍기',
              icon: const Icon(Icons.add_a_photo_outlined, color: color),
              onPressed: () => context.push('/capture/${session.id}'),
            ),
            IconButton(
              tooltip: '업로드',
              icon: Icon(Icons.cloud_upload_outlined,
                  color: enough ? color : GeckoColors.textSecondary),
              onPressed: enough ? () => _uploadNow(context) : null,
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (v) {
                if (v == 'delete') _delete(context);
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('사진 삭제'))],
            ),
          ]),
        ),
      );
    }
    final (IconData icon, Color color, String title, String sub) = switch (session.status) {
      ScanStatus.processing => (Icons.auto_awesome, GeckoColors.secondary, '3D 모델 만드는 중', '눌러서 진행 상황·미리보기 보기'),
      ScanStatus.uploading => (Icons.cloud_upload_outlined, GeckoColors.secondary, '업로드 중이던 스캔', '눌러서 이어서 올리기'),
      ScanStatus.failed => (Icons.error_outline, GeckoColors.error, '3D 처리 실패', '눌러서 다시 올리기'),
      _ => (Icons.cloud_upload_outlined, GeckoColors.warning, '업로드 전 스캔', '눌러서 업로드하기'),
    };
    return Container(
      margin: const EdgeInsets.only(top: GeckoDimensions.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: ListTile(
        dense: true,
        leading: processing
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: color),
              )
            : Icon(icon, color: color),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(
            processing ? '/processing/${session.id}' : '/upload/${session.id}'),
      ),
    );
  }
}

class _ResumeOnEnter extends StatefulWidget {
  final String projectId;
  const _ResumeOnEnter({required this.projectId});

  @override
  State<_ResumeOnEnter> createState() => _ResumeOnEnterState();
}

class _ResumeOnEnterState extends State<_ResumeOnEnter> {
  @override
  void initState() {
    super.initState();
    Future.microtask(_resume);
  }

  Future<void> _resume() async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final n = await resumePendingProjectScans(
      projectId: widget.projectId,
      home: context.read<HomeProvider>(),
      projects: context.read<ProjectProvider>(),
      scanRepo: ScanRepository(api: context.read<ApiService>()),
    );
    if (n > 0 && mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text('처리 완료된 3D 스캔 $n건을 불러왔습니다')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
