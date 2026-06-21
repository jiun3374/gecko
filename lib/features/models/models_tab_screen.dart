import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/capture_mode.dart';
import '../../models/scan_session.dart';
import '../../models/scan_status.dart';
import '../../services/local_storage_service.dart';
import '../home/home_provider.dart';
import '../projects/project_provider.dart';

/// 3D 모델 탭 — 프로젝트 선택 → 해당 프로젝트의 3D 타임라인.
/// AppBar의 '파일 열기'로 기기에 있는 임의의 .ply도 바로 볼 수 있다(테스트/외부 모델).
class ModelsTabScreen extends StatelessWidget {
  const ModelsTabScreen({super.key});

  /// 기기에서 .ply를 골라 앱 뷰어로 연다.
  Future<void> _openLocalPly(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final home = context.read<HomeProvider>();
    final router = GoRouter.of(context);
    FilePickerResult? res;
    try {
      // .ply 확장자 필터는 안드로이드에서 파일을 못 보여주는 경우가 많아
      // 모든 파일에서 고르게 한 뒤 확장자를 확인한다.
      res = await FilePicker.platform.pickFiles(type: FileType.any);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('파일 선택 실패: $e')));
      return;
    }
    final src = res?.files.first.path;
    if (src == null) return;
    if (!src.toLowerCase().endsWith('.ply')) {
      messenger.showSnackBar(
        const SnackBar(content: Text('.ply 파일을 선택해주세요')),
      );
      return;
    }
    try {
      final id = const Uuid().v4();
      final dir = await LocalStorageService().getScanDirectory(id);
      if (!await dir.exists()) await dir.create(recursive: true);
      final dest = '${dir.path}/model.ply';
      await File(src).copy(dest);
      await home.addOrUpdateSession(ScanSession(
        id: id,
        name: '불러온 모델',
        createdAt: DateTime.now(),
        captureMode: CaptureMode.video,
        status: ScanStatus.completed,
        modelPath: dest,
      ));
      router.push('/viewer/$id');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('모델 열기 실패: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>().projects;
    return Scaffold(
      appBar: AppBar(title: const Text('3D 모델'), actions: [
        IconButton(
          icon: const Icon(Icons.file_open_outlined),
          tooltip: '기기에서 PLY 열기',
          onPressed: () => _openLocalPly(context),
        ),
        const SizedBox(width: 4),
      ]),
      body: GeckoBackdrop(
        child: projects.isEmpty
            ? const Center(child: Text('프로젝트가 없습니다'))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(GeckoDimensions.md,
                    GeckoDimensions.md, GeckoDimensions.md, GeckoDimensions.xxl),
                itemCount: projects.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: GeckoDimensions.sm),
                itemBuilder: (context, i) {
                  final p = projects[i];
                  final cs = Theme.of(context).colorScheme;
                  final scanCount = p.allRecords.where((r) => r.isScan).length;
                  return FadeSlideIn(
                    index: i,
                    child: SoftCard(
                      onTap: () => context.push('/project/${p.id}/timeline'),
                      child: Row(children: [
                        Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: cs.primary.withValues(alpha: 0.12)),
                            child: Icon(Icons.view_in_ar_outlined,
                                color: cs.primary)),
                        const SizedBox(width: GeckoDimensions.md),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15)),
                              const SizedBox(height: 2),
                              Text('3D 스캔 $scanCount개',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: cs.onSurface
                                          .withValues(alpha: 0.55))),
                            ])),
                        Icon(Icons.chevron_right,
                            color: cs.onSurface.withValues(alpha: 0.4)),
                      ]),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
