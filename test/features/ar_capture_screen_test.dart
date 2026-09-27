// test/features/ar_capture_screen_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/capture/ar_capture_provider.dart';
import 'package:gecko/features/capture/ar_capture_screen.dart';
import 'package:gecko/features/home/home_provider.dart';
import 'package:gecko/models/photo.dart';
import 'package:gecko/services/ar_capture/ar_capture_channel.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/local_storage_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestStorage extends LocalStorageService {
  TestStorage(this.root);
  final Directory root;
  @override
  Future<Directory> getScanDirectory(String scanId) async =>
      Directory('${root.path}/$scanId');
}

class FakeArApi implements ArCaptureApi {
  final poses = StreamController<ArPoseEvent>.broadcast();
  @override
  Future<ArAvailability> checkAvailability() async => ArAvailability.supported;
  @override
  Future<bool> requestInstall() async => true;
  @override
  Stream<ArPoseEvent> get poseEvents => poses.stream;
  @override
  Stream<String> get sessionErrors => const Stream.empty();
  @override
  Future<ArCaptureResult> capture(String path) =>
      Completer<ArCaptureResult>().future; // 테스트에서는 촬영 완료 안 함
}

void main() {
  late Directory root;
  late FakeArApi api;
  late ArCaptureProvider provider;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'ar_capture_intro_seen': true});
    root = Directory.systemTemp.createTempSync('arscreen');
    api = FakeArApi();
    provider = ArCaptureProvider(api: api, storage: TestStorage(root));
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => HomeProvider()),
        ChangeNotifierProvider.value(value: provider),
      ],
      child: MaterialApp(
        home: ArCaptureScreen(
          scanId: 's1',
          previewBuilder: (_) => const SizedBox.expand(),
          requestCameraPermission: () async => CameraPermissionResult.granted,
        ),
      ),
    ));
    // start()는 저장 폴더 확인(실제 파일 IO)을 거친다 — 준비 단계를 벗어날 때까지 기다린다.
    // 실제 IO 완료(runAsync)와 테스트 영역 마이크로태스크 진행(pump)을 번갈아 한다.
    for (var i = 0;
        i < 200 && provider.phase == ArCapturePhase.checking;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
  }

  Future<void> emit(WidgetTester tester, {double? light = 0.5}) async {
    api.poses.add(ArPoseEvent(
      tracking: ArTracking.tracking,
      position: const [0, 0, 0],
      rotation: const [0, 0, 0, 1],
      lightIntensity: light,
      timestampNs: 1,
    ));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();
  }

  testWidgets('공간 인식 안내가 먼저 보인다', (tester) async {
    await pumpScreen(tester);
    // 배너와 가운데 안내 카드 두 곳에 뜬다
    expect(find.textContaining('공간을 인식'), findsWidgets);
  });

  testWidgets('어두우면 조명 안내 배너', (tester) async {
    await pumpScreen(tester);
    await emit(tester, light: 0.05);
    expect(find.textContaining('너무 어두워요'), findsOneWidget);
  });

  testWidgets('30장 미만이면 최소 장수 안내', (tester) async {
    await pumpScreen(tester);
    await emit(tester, light: 0.05);
    expect(find.textContaining('최소 30장'), findsOneWidget);
  });

  testWidgets('사진이 있으면 뒤로가기 시 확인 다이얼로그', (tester) async {
    await tester.runAsync(() async {
      Directory('${root.path}/s1').createSync(recursive: true);
      await TestStorage(root).savePhotos('s1', [
        Photo(
            id: 'a',
            scanId: 's1',
            filePath: '${root.path}/s1/photo_001.jpg',
            capturedAt: DateTime(2026)),
      ]);
    });
    await pumpScreen(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('1장은 저장됩니다'), findsOneWidget);
    await tester.tap(find.text('계속 찍기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1장은 저장됩니다'), findsNothing);
  });
}
