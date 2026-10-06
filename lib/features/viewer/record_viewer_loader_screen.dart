import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../models/capture_mode.dart';
import '../../models/record_type.dart';
import '../../models/scan_session.dart';
import '../../models/scan_status.dart';
import '../../models/site_record.dart';
import '../../repositories/storage_repository.dart';
import '../../services/local_storage_service.dart';
import '../home/home_provider.dart';
import '../projects/project_provider.dart';

/// 3D 기록 뷰어 진입 준비 화면.
/// - 로컬 모델 파일이 있으면(스캔한 기기) 바로 뷰어로.
/// - 없고 클라우드 URL이 있으면(고객) 다운로드 후 뷰어로.
/// 준비가 끝나면 기존 [ViewerScreen](/viewer/:id)으로 교체 이동한다.
class RecordViewerLoaderScreen extends StatefulWidget {
  final String projectId;
  final String recordId;
  const RecordViewerLoaderScreen({
    super.key,
    required this.projectId,
    required this.recordId,
  });

  @override
  State<RecordViewerLoaderScreen> createState() =>
      _RecordViewerLoaderScreenState();
}

class _RecordViewerLoaderScreenState extends State<RecordViewerLoaderScreen> {
  String _status = '모델을 준비하고 있어요…';
  bool _error = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_prepare);
  }

  SiteRecord? _findRecord() {
    final project = context.read<ProjectProvider>().getProject(
      widget.projectId,
    );
    if (project == null) return null;
    for (final s in project.stages) {
      for (final r in s.records) {
        if (r.id == widget.recordId) return r;
      }
    }
    return null;
  }

  Future<void> _prepare() async {
    final record = _findRecord();
    if (record == null || record.type != RecordType.scan3d) {
      return _fail('기록을 찾을 수 없습니다.');
    }

    // 1) 로컬 파일이 이미 있으면 그대로 사용(스캔한 기기).
    final localModel = record.modelPath;
    if (localModel != null && File(localModel).existsSync()) {
      await _registerSession(record, localModel, record.camerasPath);
      return _goViewer();
    }

    // 2) 클라우드 URL이 있으면 다운로드.
    if (record.modelUrl == null) {
      return _fail('모델이 아직 준비되지 않았습니다.\n(시공사 측에서 업로드 중일 수 있어요)');
    }
    try {
      final storage = StorageRepository();
      final dir = await LocalStorageService().getScanDirectory(widget.recordId);
      if (!await dir.exists()) await dir.create(recursive: true);

      if (mounted) setState(() => _status = '3D 모델 다운로드 중…');
      final modelFile = await storage.downloadToFile(
        record.modelUrl!,
        File('${dir.path}/model.ply'),
      );

      String? camerasPath;
      if (record.camerasUrl != null) {
        final cf = await storage.downloadToFile(
          record.camerasUrl!,
          File('${dir.path}/cameras.json'),
        );
        camerasPath = cf.path;
      }
      await _registerSession(record, modelFile.path, camerasPath);
      _goViewer();
    } catch (e) {
      _fail('모델 다운로드 실패: $e');
    }
  }

  /// 뷰어가 읽는 HomeProvider 세션을 이 기기에 등록.
  Future<void> _registerSession(
    SiteRecord record,
    String modelPath,
    String? camerasPath,
  ) async {
    await context.read<HomeProvider>().addOrUpdateSession(
      ScanSession(
        id: widget.recordId,
        name: record.caption ?? '3D 스캔',
        createdAt: record.capturedAt,
        captureMode: CaptureMode.video,
        status: ScanStatus.completed,
        modelPath: modelPath,
        camerasPath: camerasPath,
      ),
    );
  }

  void _goViewer() {
    if (mounted) context.pushReplacement('/viewer/${widget.recordId}');
  }

  void _fail(String msg) {
    if (mounted) {
      setState(() {
        _status = msg;
        _error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('3D 모델')),
      body: SafeArea(top: false, child: Center(
        child: Padding(
          padding: const EdgeInsets.all(GeckoDimensions.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_error)
                const CircularProgressIndicator()
              else
                Icon(
                  Icons.cloud_off_outlined,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
              const SizedBox(height: GeckoDimensions.md),
              Text(
                _status,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.7),
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      )),
    );
  }
}
