import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/ar_capture/coverage_event.dart';
import 'package:gecko/services/ar_capture/room_model.dart';

/// 수평 평면(사각형) — 월드 xyz 꼭짓점
ArPlane horizontal(
  int id,
  double y,
  double x0,
  double z0,
  double x1,
  double z1, {
  String kind = 'floor',
}) => ArPlane(
  id: id,
  kind: kind,
  center: [(x0 + x1) / 2, y, (z0 + z1) / 2],
  normal: const [0, 1, 0],
  polygon: Float32List.fromList([x0, y, z0, x1, y, z0, x1, y, z1, x0, y, z1]),
);

/// 수직 평면: 바닥에 선 [a]→[b] 선분, 높이 0~2
ArPlane wall(int id, List<double> a, List<double> b, List<double> normal) =>
    ArPlane(
      id: id,
      kind: 'wall',
      center: [(a[0] + b[0]) / 2, 1, (a[1] + b[1]) / 2],
      normal: normal,
      polygon: Float32List.fromList([
        a[0],
        0,
        a[1],
        b[0],
        0,
        b[1],
        b[0],
        2,
        b[1],
        a[0],
        2,
        a[1],
      ]),
    );

/// 방(바닥 y=0, x∈[-2,2], z∈[-1.5,1.5])의 네 벽을 따라 1m 높이에 점 [n]개씩
CoverageFrame wallPoints({double angle = 0, int n = 40}) {
  final pts = <double>[];
  void add(double x, double z) {
    final c = math.cos(angle), s = math.sin(angle);
    for (final y in const [0.4, 1.0, 1.7]) {
      pts.addAll([x * c - z * s, y, x * s + z * c]);
    }
  }

  for (var i = 0; i < n; i++) {
    final t = -1 + 2 * i / (n - 1);
    add(2 * t, -1.5);
    add(2 * t, 1.5);
    add(-2, 1.5 * t);
    add(2, 1.5 * t);
  }
  return CoverageFrame(
    mode: 'depth',
    cols: pts.length ~/ 3,
    rows: 1,
    world: Float32List.fromList(pts),
    screen: Float32List(pts.length ~/ 3 * 2),
    position: const [0, 1.4, 0],
    rotation: const [0, 0, 0, 1],
    timestampNs: 1,
    segment: 0,
  );
}

void main() {
  test('바닥: 넓은 수평면 중 가장 낮은 것 (탁자·작은 조각 제외)', () {
    final m =
        RoomModel()..updatePlanes([
          horizontal(1, 0.75, -0.5, -0.4, 0.5, 0.4), // 탁자 0.64㎡
          horizontal(2, -0.3, 0, 0, 0.2, 0.2), // 0.04㎡ 조각 — 무시
          horizontal(3, 0.0, -1.5, -1, 1.5, 1), // 바닥 6㎡
        ]);
    expect(m.floorY, closeTo(0.0, 1e-9));
  });

  test('바닥이 없으면 floorY null, 준비 안 됨', () {
    final m =
        RoomModel()..updatePlanes([
          wall(1, [-2, -1.5], [2, -1.5], [0, 0, 1]),
        ]);
    expect(m.floorY, isNull);
    expect(m.ready, isFalse);
  });

  test('벽 점으로 방 크기·중심·네 변 인식', () {
    final m =
        RoomModel()
          ..updatePlanes([horizontal(1, 0, -1, -1, 1, 1)])
          ..addDepthPoints(wallPoints());
    final o = m.outline!;
    expect(o.width, closeTo(4, 0.15));
    expect(o.depth, closeTo(3, 0.15));
    expect(o.center[0], closeTo(0, 0.1));
    expect(o.center[1], closeTo(0, 0.1));
    expect(o.wallSides, 4);
    expect(m.ready, isTrue);
  });

  test('벽 평면 법선으로 방향(30° 돌아간 방)을 찾는다', () {
    final a = math.pi / 6;
    final m =
        RoomModel()
          ..updatePlanes([
            horizontal(1, 0, -1, -1, 1, 1),
            wall(2, [0, 0], [1, 0], [-math.sin(a), 0, math.cos(a)]),
          ])
          ..addDepthPoints(wallPoints(angle: a));
    final o = m.outline!;
    // 직사각형 방은 90° 대칭이므로 방향은 90°로 나눈 나머지로 비교
    final diff = ((o.angle - a) % (math.pi / 2) + math.pi / 2) % (math.pi / 2);
    expect(math.min(diff, math.pi / 2 - diff), lessThan(0.05));
    expect(o.area, closeTo(12, 0.8));
  });

  test('벽 평면이 없으면 벽 점 분포로 방향을 찾는다', () {
    final a = 0.4;
    final m =
        RoomModel()
          ..updatePlanes([horizontal(1, 0, -1, -1, 1, 1)])
          ..addDepthPoints(wallPoints(angle: a));
    final diff =
        ((m.outline!.angle - a) % (math.pi / 2) + math.pi / 2) % (math.pi / 2);
    expect(math.min(diff, math.pi / 2 - diff), lessThan(0.08));
  });

  test('벽 점이 부족하면 바닥 평면 범위로 크기를 잡고, 벽 변 0이라 준비 안 됨', () {
    final m = RoomModel()..updatePlanes([horizontal(1, 0, -1.5, -1, 1.5, 1)]);
    final o = m.outline!;
    expect(o.width * o.depth, closeTo(6, 0.3));
    expect(o.wallSides, 0);
    expect(m.ready, isFalse);
  });

  test('바닥 높이 밖(바닥 근처·천장)의 깊이 점은 벽 점으로 쓰지 않는다', () {
    final pts = Float32List.fromList([
      0.5, 0.05, 0.5, // 바닥 근처
      0.5, 2.5, 0.5, // 천장
    ]);
    final m =
        RoomModel()
          ..updatePlanes([horizontal(1, 0, -1, -1, 1, 1)])
          ..addDepthPoints(
            CoverageFrame(
              mode: 'depth',
              cols: 2,
              rows: 1,
              world: pts,
              screen: Float32List(4),
              position: const [0, 1.4, 0],
              rotation: const [0, 0, 0, 1],
              timestampNs: 1,
              segment: 0,
            ),
          );
    expect(m.wallCellCount, 0);
  });

  test('corners: 네 꼭짓점(XZ)', () {
    final m =
        RoomModel()
          ..updatePlanes([horizontal(1, 0, -1, -1, 1, 1)])
          ..addDepthPoints(wallPoints());
    final cs = m.outline!.corners();
    expect(cs.length, 4);
    for (final c in cs) {
      expect(c[0].abs(), closeTo(2, 0.15));
      expect(c[1].abs(), closeTo(1.5, 0.15));
    }
  });

  test('room.json: 바닥 높이 + 인식된 벽 선분 + 방 윤곽 네 변', () {
    final m = RoomModel();
    expect(m.toRoomJson(0), isNull, reason: '바닥 전엔 없음');
    m.updatePlanes([
      horizontal(1, 0, -2, -1.5, 2, 1.5),
      wall(2, [-2, -1.5], [2, -1.5], [0, 0, 1]),
    ]);
    m.addDepthPoints(wallPoints());
    final j = m.toRoomJson(3)!;
    expect(j['segment'], 3);
    expect(j['floor_y'], 0);
    final walls = (j['walls'] as List).cast<List<double>>();
    // 인식된 벽 1개 + 윤곽 4변
    expect(walls.length, 5);
    expect(j['wall_sources'], ['ar', 'outline', 'outline', 'outline', 'outline']);
    expect(walls.first[1], closeTo(-1.5, 1e-6));
    expect(walls.first[3], closeTo(-1.5, 1e-6));
  });

  test('청사진: 깊이로 본 바닥 칸과 벽 칸 (바닥 인식 전엔 바닥 칸 없음)', () {
    final m = RoomModel();
    final floorPts = <double>[];
    // 방 전체 바닥(벽 바로 앞까지)
    for (var i = 0; i <= 40; i++) {
      for (var j = 0; j <= 30; j++) {
        floorPts.addAll([-2 + i * 0.1, 0.02, -1.5 + j * 0.1]);
      }
    }
    m.addDepthPoints(CoverageFrame(
      mode: 'depth',
      cols: floorPts.length ~/ 3,
      rows: 1,
      world: Float32List.fromList(floorPts),
      screen: Float32List(floorPts.length ~/ 3 * 2),
      position: const [0, 1.4, 0],
      rotation: const [0, 0, 0, 1],
      timestampNs: 1,
      segment: 0,
    ));
    expect(m.floorCellsXZ, isEmpty);
    m.updatePlanes([horizontal(1, 0, -1, -1, 1, 1)]);
    m.addDepthPoints(wallPoints());
    expect(m.floorCellsXZ.length, greaterThanOrEqualTo(120)); // 200점 → 10cm 칸(경계 반올림으로 일부 겹침)
    expect(m.wallCellsXZ, isNotEmpty);
    // 얇은 벽선: 벽 칸은 모두 본 바닥과 맞닿아 있다(두께 1~2칸)
    expect(m.wallCellsXZ.length, lessThan(m.floorCellsXZ.length));
    expect(identical(m.floorCellsXZ, m.floorCellsXZ), isTrue, reason: '바뀌기 전엔 같은 목록(다시 그리기 줄임)');
  });

  test('벽 판정(높이 기둥): 가구(1m 이하)는 벽이 아니고, 키 작은 세로 평면도 벽 선이 아니다', () {
    final pts = <double>[];
    // 책상: (0.5, 0.5) 근처, 높이 0.1~0.8m
    for (final y in const [0.1, 0.4, 0.8]) {
      pts.addAll([0.52, y, 0.52]);
    }
    // 벽: (1.95, 0.05), 높이 0.3~1.9m
    for (final y in const [0.3, 1.0, 1.9]) {
      pts.addAll([1.95, y, 0.05]);
    }
    final m = RoomModel()
      ..updatePlanes([
        horizontal(1, 0, -2, -2, 2, 2),
        wall(2, [0, 1], [0.6, 1], [0, 0, -1]), // 정상 벽(높이 0~2)
        ArPlane(
          id: 3,
          kind: 'wall',
          center: const [0.5, 0.3, 0.8],
          normal: const [0, 0, -1],
          polygon: Float32List.fromList([0.2, 0, 0.8, 0.8, 0, 0.8, 0.8, 0.6, 0.8, 0.2, 0.6, 0.8]), // 서랍장 앞면
        ),
      ])
      ..addDepthPoints(CoverageFrame(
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
    final walls = m.wallCellsXZ;
    expect(walls.where((c) => (c[0] - 0.55).abs() < 0.1 && (c[1] - 0.55).abs() < 0.1), isEmpty, reason: '책상');
    expect(walls.where((c) => (c[0] - 1.95).abs() < 0.1 && (c[1] - 0.05).abs() < 0.1), hasLength(1), reason: '벽');
    expect(wallSegmentsOf(m.planes), hasLength(1), reason: '서랍장 앞면 제외');
  });

  test('찍은 모서리: 벽 선분·방향·윤곽, room.json 은 찍은 벽만', () {
    final m = RoomModel()..updatePlanes([horizontal(1, 0, -3, -3, 3, 3)]);
    expect(m.addCorner([0, 0]), isTrue);
    expect(m.addCorner([0.1, 0.1]), isFalse, reason: '30cm 안 중복');
    expect(m.addCorner([4, 0]), isTrue);
    expect(m.manualWalls, [[0, 0, 4, 0]]);
    expect(m.manualAngle, closeTo(0, 1e-9));
    expect(m.ready, isFalse);
    m.addCorner([4, 3]);
    m.addCorner([0, 3]);
    expect(m.ready, isTrue);
    expect(m.manualWalls.length, 4);
    final o = m.outline!;
    expect(o.width, closeTo(4, 1e-6));
    expect(o.depth, closeTo(3, 1e-6));
    final walls = (m.toRoomJson(0)!['walls'] as List);
    expect(walls.length, 4);
    expect(m.toRoomJson(0)!['wall_sources'], ['manual', 'manual', 'manual', 'manual']);
    m.removeLastCorner();
    expect(m.manualWalls.length, 3);
    m.clearCorners();
    expect(m.hasManualRoom, isFalse);
  });
}
