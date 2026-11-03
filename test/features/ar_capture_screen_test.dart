// test/features/ar_capture_screen_test.dart
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/capture/ar_capture_provider.dart';
import 'package:gecko/features/capture/ar_capture_screen.dart';
import 'package:gecko/features/home/home_provider.dart';
import 'package:gecko/models/photo.dart';
import 'package:gecko/services/ar_capture/ar_capture_channel.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/ar_capture/coverage_event.dart';
import 'package:gecko/services/ar_capture/room_model.dart';
import 'package:gecko/services/ar_capture/paint_event.dart';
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
  final coverage = StreamController<CoverageFrame>.broadcast();
  @override
  Stream<CoverageFrame> get coverageEvents => coverage.stream;
  final planes = StreamController<ArPlaneSet>.broadcast();
  @override
  Stream<ArPlaneSet> get planeEvents => planes.stream;
  final paint = StreamController<PaintStats>.broadcast();
  final paintModes = <PaintMode>[];
  @override
  Stream<PaintStats> get paintEvents => paint.stream;
  @override
  Future<void> setPaint(PaintMode mode) async => paintModes.add(mode);
  ArHit? nextHit;
  final rooms = <List<List<double>>>[];
  @override
  Future<ArHit?> hitTest(double x, double y) async => nextHit;
  @override
  Future<void> setRoom(double angle, List<List<double>> walls) async => rooms.add(walls);
  int captureCalls = 0;
  @override
  Future<ArCaptureResult> capture(String path, {int burst = 3}) {
    captureCalls++;
    return Completer<ArCaptureResult>().future; // 테스트에서는 촬영 완료 안 함
  }
}

void main() {
  late Directory root;
  late FakeArApi api;
  late ArCaptureProvider provider;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'ar_capture_intro_seen': true});
    root = Directory.systemTemp.createTempSync('arscreen');
    api = FakeArApi();
    // 기존 테스트는 자유 촬영 화면 기준. 계획 촬영은 아래 그룹에서 따로.
    provider = ArCaptureProvider(
      api: api,
      storage: TestStorage(root),
      scanFirst: false,
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> pumpScreen(
    WidgetTester tester, {
    Future<CameraPermissionResult> Function()? permission,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => HomeProvider()),
          ChangeNotifierProvider.value(value: provider),
        ],
        child: MaterialApp(
          home: ArCaptureScreen(
            scanId: 's1',
            previewBuilder: (_) => const SizedBox.expand(),
            requestCameraPermission:
                permission ?? () async => CameraPermissionResult.granted,
          ),
        ),
      ),
    );
    // start()는 저장 폴더 확인(실제 파일 IO)을 거친다 — 준비 단계를 벗어날 때까지 기다린다.
    // 실제 IO 완료(runAsync)와 테스트 영역 마이크로태스크 진행(pump)을 번갈아 한다.
    for (var i = 0; i < 200 && provider.phase == ArCapturePhase.checking; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pump();
  }

  var clockNs = 0;

  /// 0.3초 동안 30Hz로 같은 자세를 보낸다(멈춰 있는 사람).
  Future<void> emit(WidgetTester tester, {double? light = 0.5}) async {
    for (var i = 0; i <= 9; i++) {
      clockNs += 33333333;
      api.poses.add(
        ArPoseEvent(
          tracking: ArTracking.tracking,
          position: const [0, 0, 0],
          rotation: const [0, 0, 0, 1],
          lightIntensity: light,
          timestampNs: clockNs,
          featureCount: 200,
        ),
      );
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();
    }
  }

  Future<void> waitPhase(WidgetTester tester, ArCapturePhase from) async {
    for (var i = 0; i < 200 && provider.phase == from; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  testWidgets('사전 안내 시트가 떠 있는 동안에는 촬영하지 않는다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpScreen(tester);
    await tester.pumpAndSettle();
    expect(find.text('촬영 전에 확인해 주세요'), findsOneWidget);
    await emit(tester);
    expect(api.captureCalls, 0);
    await tester.tap(find.text('시작하기'));
    await tester.pumpAndSettle();
    await emit(tester);
    expect(api.captureCalls, 1);
  });

  testWidgets('영구 거부가 아니면 다시 요청 버튼을 보여준다', (tester) async {
    await pumpScreen(
      tester,
      permission: () async => CameraPermissionResult.denied,
    );
    expect(find.text('카메라 권한이 필요해요'), findsOneWidget);
    expect(find.text('권한 허용하기'), findsOneWidget);
  });

  testWidgets('설정에서 권한을 준 뒤 돌아오면 촬영 준비로 넘어간다', (tester) async {
    var granted = false;
    await pumpScreen(
      tester,
      permission:
          () async =>
              granted
                  ? CameraPermissionResult.granted
                  : CameraPermissionResult.permanentlyDenied,
    );
    expect(find.text('설정 열기'), findsOneWidget);
    granted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await waitPhase(tester, ArCapturePhase.permissionDenied);
    await waitPhase(tester, ArCapturePhase.checking);
    expect(provider.phase, ArCapturePhase.initializing);
  });

  testWidgets('한 바퀴를 안 돌고 완료하면 한 번 더 확인한다', (tester) async {
    await tester.runAsync(() async {
      Directory('${root.path}/s1').createSync(recursive: true);
      await TestStorage(root).savePhotos('s1', [
        for (var i = 1; i <= 60; i++)
          Photo(
            id: 'p$i',
            scanId: 's1',
            filePath:
                '${root.path}/s1/photo_${i.toString().padLeft(3, '0')}.jpg',
            capturedAt: DateTime(2026),
          ),
      ]);
    });
    await pumpScreen(tester);
    await emit(tester);
    await tester.tap(find.text('완료'));
    await tester.pumpAndSettle();
    expect(find.textContaining('아직 한 바퀴'), findsOneWidget);
    await tester.tap(find.text('계속 찍기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('아직 한 바퀴'), findsNothing);
  });

  testWidgets('커버리지: 채움 %를 보여주고, 칠하기 칸이 오면 그 기준으로 바꾼다', (tester) async {
    await pumpScreen(tester);
    await emit(tester, light: 0.05); // 어두워서 촬영 없음
    api.coverage.add(
      CoverageFrame(
        mode: 'depth',
        cols: 2,
        rows: 1,
        world: Float32List.fromList([0, 0, -2, 0.5, 0, -2]),
        screen: Float32List.fromList([0.25, 0.5, 0.75, 0.5]),
        position: const [0, 0, 0],
        rotation: const [0, 0, 0, 1],
        timestampNs: 1,
        segment: 0,
      ),
    );
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();
    expect(find.textContaining('채움 0%'), findsOneWidget);
    expect(provider.coverageLevels, [0, 0]);
    // 칠하기(네이티브)는 화면에 직접 그리고, 칸 수만 보내 온다.
    expect(api.paintModes, [PaintMode.coverage]);
    api.paint.add(const PaintStats(10, 4, 0));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();
    expect(find.textContaining('채움 40%'), findsOneWidget);
  });

  testWidgets('공간 인식 안내 → 이대로 시작 → 팔로 옮겨 찍기 안내', (tester) async {
    provider = ArCaptureProvider(api: api, storage: TestStorage(root));
    await pumpScreen(tester);
    await emit(tester);
    expect(find.textContaining('바닥을 천천히 비춰 주세요'), findsOneWidget);
    expect(find.textContaining('공간 인식'), findsWidgets);
    expect(find.text('자유 촬영'), findsNothing);
    await tester.tap(find.text('이대로 시작'));
    await tester.pump();
    expect(provider.stage, CaptureStage.free);
    expect(find.text('건너뛰기'), findsNothing);
    api.paint.add(const PaintStats(10, 0, 0));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pump();
    expect(find.textContaining('옆으로 한 뼘씩'), findsOneWidget);
  });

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
          capturedAt: DateTime(2026),
        ),
      ]);
    });
    await pumpScreen(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('1장은 저장돼요'), findsOneWidget);
    expect(find.text('나중에 이어 찍기'), findsOneWidget);
    expect(find.text('지금 업로드'), findsNothing, reason: '30장 미만');
    await tester.tap(find.text('계속 찍기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1장은 저장돼요'), findsNothing);
  });
}
