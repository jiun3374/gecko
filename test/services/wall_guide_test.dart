import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/ar_capture/wall_guide.dart';

/// yaw(라디안)로 +z 반대(−z)를 기준으로 도는 GL 카메라 쿼터니언. yaw 0 = −z 방향을 봄
List<double> yaw(double a) => [0, math.sin(a / 2), 0, math.cos(a / 2)];

void main() {
  // 4×3 방: 모서리 (−2,−1.5) (2,−1.5) (2,1.5) (−2,1.5). 벽 0 = z=−1.5 (앞쪽 벽)
  final corners = [
    [-2.0, -1.5],
    [2.0, -1.5],
    [2.0, 1.5],
    [-2.0, 1.5],
  ];
  WallGuide guide() => WallGuide(corners: corners, floorY: 0);

  test('보는 벽: 방 가운데서 −z 를 보면 벽 0, +x 를 보면 벽 1', () {
    final g = guide();
    expect(g.facingWall([0, 0], [0, -1]), 0);
    expect(g.facingWall([0, 0], [1, 0]), 1);
    expect(g.facingWall([0, 0], [0, 1]), 2);
    expect(g.facingWall([0, 0], [-1, 0]), 3);
  });

  test('칸: 벽을 따라 3등분 × 높이 2단', () {
    final g = guide();
    expect(g.sectorOf(0, [-1.5, 1.4, 0]), 1, reason: '왼쪽 구역, 눈높이');
    expect(g.sectorOf(0, [0, 0.8, 0]), 2, reason: '가운데, 허리');
    expect(g.sectorOf(0, [1.9, 1.4, 0]), 5);
  });

  test('사진이 쌓이면 벽별 진행이 오르고, 6칸이면 완료', () {
    final g = guide();
    for (final x in [-1.5, 0.0, 1.5]) {
      for (final y in [0.8, 1.4]) {
        expect(g.addPhoto([x, y, 0], yaw(0))?.wall, 0);
      }
    }
    expect(g.doneCount(0), 6);
    expect(g.progress, closeTo(6 / 24, 1e-9));
    expect(g.hint([0, 1.4, 0], yaw(0))!.message, contains('다 찍었어요'));
  });

  test('안내: 왼쪽 구역이 비었으면 왼쪽으로 가라고, 허리 높이가 비었으면 내리라고', () {
    final g = guide();
    // 가운데·오른쪽 구역의 눈높이만 찍음 (벽 0 을 −z 로 봄: +x 가 사용자 오른쪽)
    g.addPhoto([0, 1.4, 0], yaw(0));
    g.addPhoto([1.5, 1.4, 0], yaw(0));
    final h = g.hint([0, 1.4, 0], yaw(0))!;
    expect(h.wall, 0);
    // 같은 구역의 허리 높이가 가장 가깝다
    expect(h.message, contains('허리 높이로 내려서'));
    g.addPhoto([0, 0.8, 0], yaw(0));
    final h2 = g.hint([0, 1.4, 0], yaw(0))!;
    expect(h2.message, contains('왼쪽으로'));
    expect(h2.message, contains('m'));
  });

  test('벽을 안 보면(천장 등) 안내 없음, 모서리 3개 미만이면 벽 없음', () {
    final g = guide();
    // 위로 80° 올려 봄(x축 회전): 천장
    final up80 = [math.sin(math.pi * 80 / 360), 0.0, 0.0, math.cos(math.pi * 80 / 360)];
    expect(g.hint([0, 1.4, 0], up80), isNull);
    expect(WallGuide(corners: const [[0, 0], [1, 0]], floorY: 0).wallCount, 0);
  });
}
