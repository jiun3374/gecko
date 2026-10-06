import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/capture_mode.dart';
import '../../models/scan_session.dart';
import '../../models/scan_status.dart';
import '../../services/local_storage_service.dart';
import '../home/home_provider.dart';

/// 기기에 다운로드한 .ply를 골라 앱 뷰어로 연다.
/// (팀원이 보낸 PLY를 받아 반복적으로 보는 용도 — 재빌드 불필요)
Future<void> openLocalPly(BuildContext context) async {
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
    messenger.showSnackBar(const SnackBar(content: Text('.ply 파일을 선택해주세요')));
    return;
  }
  try {
    final id = const Uuid().v4();
    final dir = await LocalStorageService().getScanDirectory(id);
    if (!await dir.exists()) await dir.create(recursive: true);
    final dest = '${dir.path}/model.ply';
    await File(src).copy(dest);
    await home.addOrUpdateSession(
      ScanSession(
        id: id,
        name: '불러온 모델',
        createdAt: DateTime.now(),
        captureMode: CaptureMode.video,
        status: ScanStatus.completed,
        modelPath: dest,
      ),
    );
    router.push('/viewer/$id');
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('모델 열기 실패: $e')));
  }
}
