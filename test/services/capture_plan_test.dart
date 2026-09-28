import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/ar_capture/capture_plan.dart';
import 'package:gecko/services/ar_capture/room_model.dart';

const room = RoomOutline(center: [0, 0], angle: 0, halfU: 2, halfV: 1.5, wallSides: 4);

/// yaw(+y축 회전), pitch(카메라 x축 회전) → GL 카메라 쿼터니언 [x,y,z,w]
List<double> quat(double yaw, double pitch) {
  final cy = math.cos(yaw / 2), sy = math.sin(yaw / 2);
  final cp = math.cos(pitch / 2), sp = math.sin(pitch / 2);
  // q = q_yaw * q_pitch
  return [cy * sp, sy * cp, -sy * sp, cy * cp];
}

ArPoseEvent at(List<double> xz, double yaw, double pitch, {double y = 1.4}) => ArPoseEvent(
      tracking: ArTracking.tracking,
      position: [xz[0], y, xz[1]],
      rotation: quat(yaw, pitch),
      timestampNs: 0,
    );

void main() {
  test('방 둘레(벽에서 0.8m 안)를 0.4m 간격으로, 지점마다 아래·위 2장 + 중앙 6장', () {
    final plan = CapturePlan.build(room);
    final perimeter = plan.targets.where((t) => t.group == 'perimeter').toList();
    final center = plan.targets.where((t) => t.group == 'center').toList();
    // 안쪽 사각형 2.4×1.4 → 둘레 7.6m / 0.4 = 19지점 × 2
    expect(perimeter.length, 38);
    expect(center.length, 6);
    for (final t in perimeter) {
      final l = room.toLocal(t.position);
      expect(2 - l[0].abs() >= 0.79 || 1.5 - l[1].abs() >= 0.79, isTrue);
      expect(l[0].abs(), lessThanOrEqualTo(1.2 + 1e-9));
      expect(l[1].abs(), lessThanOrEqualTo(0.7 + 1e-9));
    }
    // 같은 지점의 두 장은 연달아, 아래(−15°) 다음 위(+15°)
    expect(perimeter[0].position, perimeter[1].position);
    expect(perimeter[0].pitch, closeTo(-15 * math.pi / 180, 1e-9));
    expect(perimeter[1].pitch, closeTo(15 * math.pi / 180, 1e-9));
    // 인접 지점 간격 ≈ 0.4m
    final d = math.sqrt(math.pow(perimeter[2].position[0] - perimeter[0].position[0], 2) +
        math.pow(perimeter[2].position[1] - perimeter[0].position[1], 2));
    expect(d, closeTo(0.4, 0.05));
  });

  test('둘레 지점은 방 안쪽(맞은편 벽)을 향한다', () {
    final plan = CapturePlan.build(room);
    for (final t in plan.targets.where((t) => t.group == 'perimeter')) {
      final f = t.forwardXZ;
      final toCenter = [-t.position[0], -t.position[1]];
      expect(f[0] * toCenter[0] + f[1] * toCenter[1], greaterThan(0));
    }
  });

  test('현재 위치에서 가장 가까운 둘레 지점부터 시작한다', () {
    final plan = CapturePlan.build(room, start: const [1.2, 0.7]);
    final p = plan.targets.first.position;
    expect(p[0], closeTo(1.2, 0.25));
    expect(p[1], closeTo(0.7, 0.25));
  });

  test('아주 작은 방도 최소 지점을 만든다', () {
    const tiny = RoomOutline(center: [0, 0], angle: 0, halfU: 0.8, halfV: 0.8, wallSides: 4);
    final plan = CapturePlan.build(tiny);
    expect(plan.targets.where((t) => t.group == 'perimeter').length, greaterThanOrEqualTo(8));
  });

  group('PlanGuide', () {
    final plan = CapturePlan.build(room, centerViews: 0);
    final first = plan.targets.first;

    test('멀리 있으면 moveTo(거리 안내)', () {
      final g = PlanGuide(plan);
      final s = g.evaluate(at([first.position[0] + 1.0, first.position[1]], first.yaw, 0));
      expect(s.state, GuideState.moveTo);
      expect(s.distance, closeTo(1.0, 1e-6));
      expect(s.target!.id, first.id);
    });

    test('자리에 섰지만 방향이 다르면 aim, 맞으면 hold', () {
      final g = PlanGuide(plan);
      final wrong = g.evaluate(at(first.position, first.yaw + 0.5, first.pitch));
      expect(wrong.state, GuideState.aim);
      expect(wrong.angleErrorDeg, greaterThan(20));
      final right = g.evaluate(at(first.position, first.yaw + 0.05, first.pitch));
      expect(right.state, GuideState.hold);
    });

    test('찍으면 다음 표적, 건너뛰기, 다 찍으면 done', () {
      final g = PlanGuide(plan);
      g.markDone(first.id);
      expect(g.current!.id, plan.targets[1].id);
      g.skip();
      expect(g.current!.id, plan.targets[2].id);
      for (final t in plan.targets) {
        g.markDone(t.id);
      }
      expect(g.current, isNull);
      expect(g.evaluate(at(const [0, 0], 0, 0)).state, GuideState.done);
      expect(g.doneCount, plan.targets.length);
    });
  });
}
