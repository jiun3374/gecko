// test/features/ar_capture_provider_test.dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/capture/ar_capture_provider.dart';
import 'package:gecko/models/capture_pose.dart';
import 'package:gecko/models/photo.dart';
import 'dart:typed_data';

import 'package:gecko/services/ar_capture/ar_capture_channel.dart';
import 'package:gecko/services/ar_capture/coverage_event.dart';
import 'package:gecko/services/ar_capture/room_model.dart';
import 'package:gecko/services/ar_capture/paint_event.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/ar_capture/shot_trigger.dart';
import 'package:gecko/services/local_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestStorage extends LocalStorageService {
  TestStorage(this.root);
  final Directory root;
  @override
  Future<Directory> getScanDirectory(String scanId) async =>
      Directory('${root.path}/$scanId');
}

class FakeArApi implements ArCaptureApi {
  ArAvailability availability = ArAvailability.supported;
  double sharpness = 150;
  String? errorCode;
  final poses = StreamController<ArPoseEvent>.broadcast();
  final errors = StreamController<String>.broadcast();
  final coverage = StreamController<CoverageFrame>.broadcast();
  final capturedPaths = <String>[];
  final bursts = <int>[];
  ArPoseEvent? current;

  @override
  Future<ArAvailability> checkAvailability() async => availability;
  @override
  Future<bool> requestInstall() async => true;
  @override
  Stream<ArPoseEvent> get poseEvents => poses.stream;
  @override
  Stream<String> get sessionErrors => errors.stream;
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

  @override
  Future<ArCaptureResult> capture(String path, {int burst = 3}) async {
    if (errorCode != null) throw ArCaptureException(errorCode!);
    capturedPaths.add(path);
    bursts.add(burst);
    // 동기 생성 — 촬영 경로가 마이크로태스크만으로 끝나 테스트가 시간에 의존하지 않는다.
    File(path).createSync(recursive: true);
    final e = current!;
    return ArCaptureResult(
      path: path,
      width: 1920,
      height: 1080,
      fx: 1450,
      fy: 1450,
      cx: 960,
      cy: 540,
      position: e.position,
      rotation: e.rotation,
      sharpness: sharpness,
      timestampNs: e.timestampNs,
      segment: e.segment,
    );
  }

  /// [tSec]부터 0.3초 동안 30Hz로 같은 자세를 보낸다(멈춰 있는 사람).
  Future<void> emit(double tSec,
      {List<double> pos = const [0, 0, 0],
      List<double> rot = const [0, 0, 0, 1],
      bool tracking = true}) async {
    for (var i = 0; i <= 9; i++) {
      current = ArPoseEvent(
        tracking: tracking ? ArTracking.tracking : ArTracking.paused,
        position: pos,
        rotation: rot,
        lightIntensity: 0.5,
        timestampNs: ((tSec + i / 30) * 1e9).round(),
        featureCount: 200,
      );
      poses.add(current!);
      await settle();
    }
  }

  static Future<void> settle() => pumpEventQueue(times: 50);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late TestStorage storage;
  late FakeArApi api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('arcap');
    storage = TestStorage(root);
    api = FakeArApi();
  });
  tearDown(() => root.delete(recursive: true));

  /// 기존 동작(자유 촬영) 테스트용
  ArCaptureProvider make() => ArCaptureProvider(
      api: api, storage: storage, trigger: ShotTrigger(), scanFirst: false);

  ArCaptureProvider makeGuided() =>
      ArCaptureProvider(api: api, storage: storage, trigger: ShotTrigger());

  /// 바닥(y=0) 4×3m 방 + 벽 점
  Future<void> scanRoom() async {
    api.planes.add(ArPlaneSet([
      ArPlane(
        id: 1,
        kind: 'floor',
        center: const [0, 0, 0],
        normal: const [0, 1, 0],
        polygon: Float32List.fromList([-1, 0, -1, 1, 0, -1, 1, 0, 1, -1, 0, 1]),
      ),
    ], 1, 0));
    final pts = <double>[];
    for (var i = 0; i < 40; i++) {
      final s = -1 + 2 * i / 39;
      // 벽은 바닥 근처부터 위까지 이어진다(높이 기둥 규칙)
      for (final y in const [0.4, 1.0, 1.7]) {
        pts..addAll([2 * s, y, -1.5])..addAll([2 * s, y, 1.5])..addAll([-2, y, 1.5 * s])..addAll([2, y, 1.5 * s]);
      }
    }
    api.coverage.add(CoverageFrame(
      mode: 'depth',
      cols: pts.length ~/ 3,
      rows: 1,
      world: Float32List.fromList(pts),
      screen: Float32List(pts.length ~/ 3 * 2),
      position: const [0, 1.4, 0],
      rotation: const [0, 0, 0, 1],
      timestampNs: 1,
      segment: 0,
    ));
    await FakeArApi.settle();
  }

  group('계획 촬영', () {
    test('공간 인식 단계에서는 멈춰 있어도 찍지 않는다', () async {
      final p = makeGuided();
      await p.start('s1');
      await api.emit(0);
      await api.emit(1, pos: [0.5, 0, 0]);
      expect(p.stage, CaptureStage.scanning);
      expect(p.photoCount, 0);
    });

    test('바닥·벽을 인식하면 방 크기와 준비 완료', () async {
      final p = makeGuided();
      await p.start('s1');
      await api.emit(0, pos: [0, 1.4, 0]);
      expect(p.floorFound, isFalse);
      await scanRoom();
      expect(p.floorFound, isTrue);
      expect(p.roomReady, isTrue);
      expect(p.roomOutline!.width, closeTo(4, 0.2));
      expect(p.roomOutline!.depth, closeTo(3, 0.2));
    });

    test('촬영 시작 → 서 있는 자리에서 팔로 한 뼘 옮기고 멈추면 찍힌다', () async {
      final p = makeGuided();
      await p.start('s1');
      await api.emit(0, pos: [0, 1.4, 0]);
      await scanRoom();
      p.startCapture();
      expect(p.stage, CaptureStage.free);
      await api.emit(1, pos: [0, 1.4, 0]);
      expect(p.photoCount, 1);
      await api.emit(2, pos: [0.13, 1.4, 0]);
      expect(p.photoCount, 2, reason: '걷지 않고 팔로 13cm');
      await api.emit(3, pos: [0.02, 1.4, 0]);
      expect(p.photoCount, 2, reason: '이미 찍은 자리로 돌아옴');
    });

    test('벽·바닥을 70% 채우면 완료 확인을 건너뛴다', () async {
      final p = makeGuided();
      await p.start('s1');
      await api.emit(0, pos: [0, 1.4, 0]);
      p.startCapture();
      expect(p.hasCompletedLoop, isFalse);
      api.paint.add(const PaintStats(100, 75, 0));
      await FakeArApi.settle();
      expect(p.hasCompletedLoop, isTrue);
    });

    test('칠하기: 공간 인식은 scan, 촬영은 coverage, 채움 %는 칠하기 칸 기준', () async {
      final p = makeGuided();
      await p.start('s1');
      expect(api.paintModes, [PaintMode.scan]);
      await api.emit(0, pos: [0, 1.4, 0]);
      expect(p.hasFillData, isFalse);
      api.paint.add(const PaintStats(200, 50, 0));
      await FakeArApi.settle();
      expect(p.hasFillData, isTrue);
      expect(p.fillPercent, 25);
      p.startCapture();
      expect(api.paintModes, [PaintMode.scan, PaintMode.coverage]);
      p.dispose();
      expect(api.paintModes.last, PaintMode.off);
    });

    test('모서리 찍기: 바닥 찾은 뒤 가운데 지점을 모서리로, 3개부터 준비 완료·벽을 칠하기에 전달', () async {
      final p = makeGuided();
      await p.start('s1');
      await api.emit(0, pos: [0, 1.4, 0]);
      api.nextHit = const ArHit([2, 0, -1.5], 'floor');
      expect(await p.addCornerAtCenter(), isFalse, reason: '바닥 전');
      api.planes.add(ArPlaneSet([
        ArPlane(
          id: 1,
          kind: 'floor',
          center: const [0, 0, 0],
          normal: const [0, 1, 0],
          polygon: Float32List.fromList([-2, 0, -1.5, 2, 0, -1.5, 2, 0, 1.5, -2, 0, 1.5]),
        ),
      ], 1, 0));
      await FakeArApi.settle();
      expect(await p.addCornerAtCenter(), isTrue);
      expect(await p.addCornerAtCenter(), isFalse, reason: '같은 자리 중복');
      api.nextHit = const ArHit([2, 0.3, 1.5], 'wall');
      expect(await p.addCornerAtCenter(), isTrue);
      expect(p.roomReady, isFalse);
      api.nextHit = const ArHit([-2, 0, 1.5], 'depth');
      expect(await p.addCornerAtCenter(), isTrue);
      expect(p.corners.length, 3);
      expect(p.roomReady, isTrue);
      expect(api.rooms.last.length, 3, reason: '닫힌 벽 3변');
      await p.undoCorner();
      expect(p.corners.length, 2);
      expect(api.rooms.last.length, 1, reason: '2개면 한 변');
    });

    test('모서리를 찍고 촬영을 시작하면 둘레 자리 계획이 켜지고, 자리에서 찍은 사진이 칸을 채운다', () async {
      final p = makeGuided();
      await p.start('s1');
      await api.emit(0, pos: [0, 1.4, 0]);
      api.planes.add(ArPlaneSet([
        ArPlane(
          id: 1,
          kind: 'floor',
          center: const [0, 0, 0],
          normal: const [0, 1, 0],
          polygon: Float32List.fromList([-2, 0, -1.5, 2, 0, -1.5, 2, 0, 1.5, -2, 0, 1.5]),
        ),
      ], 1, 0));
      await FakeArApi.settle();
      for (final c in [[-2.0, -1.5], [2.0, -1.5], [2.0, 1.5], [-2.0, 1.5]]) {
        api.nextHit = ArHit([c[0], 0, c[1]], 'floor');
        expect(await p.addCornerAtCenter(), isTrue);
      }
      p.startCapture();
      final plan = p.stationPlan!;
      expect(plan.total, 8);
      // 자리 밖(방 가운데): 이동 안내
      await api.emit(1, pos: [0, 1.4, 0]);
      expect(p.stationStatus!.inPlace, isFalse);
      expect(p.stationStatus!.message, contains('이동'));
      // 첫 자리에 서서 가운데 방향을 보고 멈춤 → 찍힘 → 칸 1
      final s = plan.stations.first;
      final yaw = -math.pi / 2 - s.direction(2);
      await api.emit(2, pos: [s.position[0], 1.4, s.position[1]], rot: [0, math.sin(yaw / 2), 0, math.cos(yaw / 2)]);
      expect(p.photoCount, greaterThanOrEqualTo(1));
      expect(plan.doneSlots(s.id), greaterThanOrEqualTo(1));
      expect(p.stationStatus!.inPlace, isTrue);
      // 건너뛰기 → 다른 자리로
      p.skipStation();
      expect(plan.isSkipped(s.id), isTrue);
      expect(p.stationStatus!.station.id, isNot(s.id));
    });

    test('방을 못 찾아도 바로 촬영 시작 가능', () async {
      final p = makeGuided();
      await p.start('s1');
      await api.emit(0, pos: [0, 1.4, 0]);
      p.startCapture();
      expect(p.stage, CaptureStage.free);
    });
  });

  test('미지원 기기면 unsupported', () async {
    api.availability = ArAvailability.unsupported;
    final p = make();
    await p.start('s1');
    expect(p.phase, ArCapturePhase.unsupported);
  });

  test('설치 필요면 needsInstall', () async {
    api.availability = ArAvailability.needsInstall;
    final p = make();
    await p.start('s1');
    expect(p.phase, ArCapturePhase.needsInstall);
  });

  test('트래킹 확보 → capturing, 첫 샷 저장 + 포즈 기록', () async {
    final p = make();
    await p.start('s1');
    expect(p.phase, ArCapturePhase.initializing);
    await api.emit(0, tracking: false);
    expect(p.phase, ArCapturePhase.initializing);
    await api.emit(0.1);
    expect(p.phase, ArCapturePhase.capturing);
    expect(p.photoCount, 1);
    expect(p.photos.first.filePath, endsWith('photo_001.jpg'));
    expect(p.photos.first.pose!.width, 1920);
    final saved = await storage.loadPhotos('s1');
    expect(saved.length, 1);
    expect(saved.first.pose, isNotNull);
  });

  test('25cm 걸으면 두 번째 샷, 조금 움직이면 안 찍힘', () async {
    final p = make();
    await p.start('s1');
    await api.emit(0);
    await api.emit(1, pos: [0.05, 0, 0]);
    expect(p.photoCount, 1);
    await api.emit(2, pos: [0.3, 0, 0]);
    expect(p.photoCount, 2);
    expect(p.trajectoryXZ.length, 2);
  });

  test('흐린 사진은 지우고 기록하지 않는다', () async {
    api.sharpness = 10;
    final p = make();
    await p.start('s1');
    await api.emit(0);
    expect(p.photoCount, 0);
    // 흐린 사진 삭제는 실제 파일 IO라 잠깐 기다린다.
    final deleted = File(api.capturedPaths.first);
    for (var i = 0; i < 100 && deleted.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(deleted.existsSync(), isFalse);
    await api.emit(0.2, pos: [0.01, 0, 0]);
    expect(p.feedback, CaptureFeedback.blurry);
  });

  test('일시정지 중에는 안 찍는다', () async {
    final p = make();
    await p.start('s1');
    await api.emit(0);
    p.togglePause();
    await api.emit(1, pos: [0.5, 0, 0]);
    expect(p.photoCount, 1);
    expect(p.feedback, CaptureFeedback.paused);
    p.togglePause();
    await api.emit(2, pos: [0.6, 0, 0]);
    expect(p.photoCount, 2);
  });

  test('이어 찍기: 번호는 기존 최대+1, segment는 기존 최대+1', () async {
    const pose = CapturePose(
      position: [0, 0, 0],
      rotation: [0, 0, 0, 1],
      width: 1920,
      height: 1080,
      fx: 1,
      fy: 1,
      cx: 1,
      cy: 1,
      segment: 2,
      timestampNs: 1,
    );
    await storage.savePhotos('s1', [
      Photo(
          id: 'a',
          scanId: 's1',
          filePath: '${root.path}/s1/photo_001.jpg',
          capturedAt: DateTime(2026),
          pose: pose),
      Photo(
          id: 'b',
          scanId: 's1',
          filePath: '${root.path}/s1/photo_005.jpg',
          capturedAt: DateTime(2026),
          pose: pose),
    ]);
    final p = make();
    await p.start('s1');
    await api.emit(0);
    expect(p.photoCount, 3);
    expect(p.photos.last.filePath, endsWith('photo_006.jpg'));
    expect(p.photos.last.pose!.segment, 3);
  });

  test('안내창·확인창이 떠 있는 동안(suspended)에는 안 찍는다', () async {
    final p = make();
    p.setSuspended(true);
    await p.start('s1');
    await api.emit(0);
    expect(p.phase, ArCapturePhase.capturing);
    expect(p.photoCount, 0);
    p.setSuspended(false);
    await api.emit(0.5);
    expect(p.photoCount, 1);
  });

  test('폴더에 남은 파일 번호와도 겹치지 않는다', () async {
    final dir = Directory('${root.path}/s1')..createSync(recursive: true);
    File('${dir.path}/photo_009.jpg').writeAsBytesSync([1, 2, 3]);
    final p = make();
    await p.start('s1');
    await api.emit(0);
    expect(p.photos.last.filePath, endsWith('photo_010.jpg'));
    expect(File('${dir.path}/photo_009.jpg').lengthSync(), 3);
  });

  test('WRITE_FAILED면 error 단계', () async {
    api.errorCode = 'WRITE_FAILED';
    final p = make();
    await p.start('s1');
    await api.emit(0);
    expect(p.phase, ArCapturePhase.error);
    expect(p.errorMessage, contains('저장 공간'));
  });

  test('세션 오류 이벤트면 error 단계', () async {
    final p = make();
    await p.start('s1');
    api.errors.add('camera busy');
    await FakeArApi.settle();
    expect(p.phase, ArCapturePhase.error);
  });

  test('커버리지: 정면 점은 찍기 전 빨강(0), 찍은 뒤 노랑(1), 채움 % 갱신', () async {
    final p = make();
    await p.start('s1');
    CoverageFrame wall(int ts) => CoverageFrame(
          mode: 'depth',
          cols: 1,
          rows: 1,
          world: Float32List.fromList([0, 0, -2]),
          screen: Float32List.fromList([0.5, 0.5]),
          position: const [0, 0, 0],
          rotation: const [0, 0, 0, 1],
          timestampNs: ts,
          segment: 0,
        );
    await api.emit(0, tracking: false); // 아직 트래킹 전 — 촬영 없음
    api.coverage.add(wall(1));
    await FakeArApi.settle();
    expect(p.coverageLevels, [0]);
    expect(p.fillPercent, 0);
    await api.emit(1); // 멈춰 있어 1장 찍힘
    expect(p.photoCount, 1);
    api.coverage.add(wall(2000000000));
    await FakeArApi.settle();
    expect(p.coverageLevels, [1]);
    expect(p.coverageFrame, isNotNull);
  });

  test('canFinish는 30장부터', () async {
    final p = make();
    await p.start('s1');
    for (var i = 0; i < 29; i++) {
      await api.emit(i.toDouble(), pos: [i * 0.3, 0, 0]);
    }
    expect(p.photoCount, 29);
    expect(p.canFinish, isFalse);
    await api.emit(29, pos: [29 * 0.3, 0, 0]);
    expect(p.canFinish, isTrue);
  });

  test('촬영은 3장 연속으로 요청한다(가장 선명한 1장 선택)', () async {
    final p = make();
    await p.start('s1');
    await api.emit(0);
    expect(api.bursts, [3]);
  });

  test('수동 셔터: 제자리여도 누르고 멈추면 한 장 찍힌다', () async {
    final p = make();
    await p.start('s1');
    await api.emit(0);
    await api.emit(1);
    expect(p.photoCount, 1);
    await p.manualCapture();
    await api.emit(2);
    expect(p.photoCount, 2);
  });

  test('방을 한 바퀴 돌면 hasCompletedLoop', () async {
    final p = make();
    await p.start('s1');
    final square = <List<double>>[
      for (var i = 0; i < 4; i++) [i * 0.25, 0, 0],
      for (var i = 0; i < 4; i++) [1, 0, i * 0.25],
      for (var i = 4; i > 0; i--) [i * 0.25, 0, 1],
      for (var i = 4; i >= 0; i--) [0, 0, i * 0.25],
    ];
    expect(p.hasCompletedLoop, isFalse);
    for (var i = 0; i < square.length; i++) {
      await api.emit(i.toDouble(), pos: square[i]);
      if (i == 8) expect(p.hasCompletedLoop, isFalse);
    }
    expect(p.hasCompletedLoop, isTrue);
  });
}
