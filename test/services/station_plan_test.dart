import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/ar_capture/station_plan.dart';

/// GL 카메라가 월드 XZ 에서 각도 a(atan2(z,x)) 방향을 보게 하는 쿼터니언.
/// yaw 0 = −z 를 봄 → 각도 −π/2. 각도 a 를 보려면 yaw = −π/2 − a.
List<double> lookAt(double a) {
  final yaw = -math.pi / 2 - a;
  return [0, math.sin(yaw / 2), 0, math.cos(yaw / 2)];
}

void main() {
  // 4×3 방(시계 방향 모서리)
  final corners = [
    [-2.0, -1.5],
    [2.0, -1.5],
    [2.0, 1.5],
    [-2.0, 1.5],
  ];
  StationPlan plan() => StationPlan.fromCorners(corners, 0)!;

  test('자리: 모서리 4곳 + 벽(2.6m 이상) 가운데 4곳 = 8, 모두 방 안쪽, 안쪽을 본다', () {
    final p = plan();
    expect(p.total, 8);
    expect(p.stations.where((s) => s.kind == 'corner').length, 4);
    for (final s in p.stations) {
      expect(s.position[0].abs(), lessThan(2));
      expect(s.position[1].abs(), lessThan(1.5));
      // 가운데 방향으로 1m 가면 더 안쪽(중심에 가까움)
      final d0 = math.sqrt(math.pow(s.position[0], 2) + math.pow(s.position[1], 2));
      final nx = s.position[0] + math.cos(s.yawCenter), nz = s.position[1] + math.sin(s.yawCenter);
      expect(math.sqrt(nx * nx + nz * nz), lessThan(d0));
    }
    expect(p.targetPhotos, 80);
  });

  test('모서리 수가 달라도 된다: 5각형 방이면 모서리 자리 5개', () {
    final penta = [for (var i = 0; i < 5; i++) [3 * math.cos(i * 2 * math.pi / 5), 3 * math.sin(i * 2 * math.pi / 5)]];
    final p = StationPlan.fromCorners(penta, 0)!;
    expect(p.stations.where((s) => s.kind == 'corner').length, 5);
    expect(StationPlan.fromCorners(const [[0, 0], [1, 0]], 0), isNull);
  });

  test('자리 반경 안에서 안쪽 5방향 × 2높이를 채우면 자리 완료', () {
    final p = plan();
    final s = p.stations.first; // 모서리 (−2,−1.5) 자리
    for (var k = 0; k < 5; k++) {
      for (final y in [0.8, 1.4]) {
        final r = p.addPhoto([s.position[0], y, s.position[1]], lookAt(s.direction(k)));
        expect(r?.station, s.id, reason: 'dir $k y $y');
      }
    }
    expect(p.isComplete(s.id), isTrue);
    expect(p.progress, closeTo(10 / 80, 1e-9));
    // 벽 쪽(뒤)을 보고 찍으면 안 센다
    expect(p.addPhoto([s.position[0], 1.4, s.position[1]], lookAt(s.yawCenter + math.pi)), isNull);
    // 자리에서 2m 떨어지면 안 센다
    expect(p.addPhoto([s.position[0] + 2, 1.4, s.position[1] + 1], lookAt(s.yawCenter)), isNull);
  });

  test('안내: 자리 밖이면 가장 가까운 미완료 자리로, 안이면 돌릴 방향·높이', () {
    final p = plan();
    final st = p.evaluate([0, 1.4, 0], lookAt(0))!;
    expect(st.inPlace, isFalse);
    expect(st.message, contains('로 이동'));
    final s = p.stations.first;
    final here = p.evaluate([s.position[0], 1.4, s.position[1]], lookAt(s.direction(2)))!;
    expect(here.inPlace, isTrue);
    expect(here.message, contains('멈추면'));
    // 가운데 눈높이 찍고 나면 옆 방향으로 돌리라고
    p.addPhoto([s.position[0], 1.4, s.position[1]], lookAt(s.direction(2)));
    final next = p.evaluate([s.position[0], 1.4, s.position[1]], lookAt(s.direction(2)))!;
    expect(next.message, anyOf(contains('왼쪽으로'), contains('오른쪽으로')));
    // 눈높이 5방향 다 찍으면 허리로 내리라고
    for (var k = 0; k < 5; k++) {
      p.addPhoto([s.position[0], 1.4, s.position[1]], lookAt(s.direction(k)));
    }
    final low = p.evaluate([s.position[0], 1.4, s.position[1]], lookAt(s.direction(2)))!;
    expect(low.message, contains('허리 높이로'));
    // 건너뛰면 다음 자리로
    p.skip(s.id);
    final after = p.evaluate([s.position[0], 1.4, s.position[1]], lookAt(s.direction(2)))!;
    expect(after.inPlace, isFalse);
    expect(after.station.id, isNot(s.id));
  });
}
