// test/services/shot_trigger_test.dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/ar_capture/shot_trigger.dart';

const _sec = 1000000000;

ArPoseEvent ev(
  double tSec, {
  List<double> pos = const [0, 0, 0],
  List<double> rot = const [0, 0, 0, 1],
  bool tracking = true,
  double? light = 0.5,
  int segment = 0,
}) =>
    ArPoseEvent(
      tracking: tracking ? ArTracking.tracking : ArTracking.paused,
      position: pos,
      rotation: rot,
      lightIntensity: light,
      timestampNs: (tSec * _sec).round(),
      segment: segment,
    );

/// Y축 회전 쿼터니언 (도)
List<double> yaw(double deg) {
  final r = deg * math.pi / 180 / 2;
  return [0, math.sin(r), 0, math.cos(r)];
}

void shoot(ShotTrigger t, ArPoseEvent e) {
  final d = t.evaluate(e);
  expect(d.shoot, isTrue, reason: '${e.timestampNs}에서 촬영돼야 함 (${d.feedback})');
  t.recordShot(
      position: e.position, rotation: e.rotation, timestampNs: e.timestampNs);
}

void main() {
  test('ArPoseEvent.fromMap', () {
    final e = ArPoseEvent.fromMap({
      'type': 'pose',
      'tracking': 'tracking',
      'failureReason': 'none',
      'position': [1, 2, 3],
      'rotation': [0, 0, 0, 1],
      'lightIntensity': 0.4,
      'timestampNs': 42,
      'segment': 1,
    });
    expect(e.isTracking, isTrue);
    expect(e.position, [1.0, 2.0, 3.0]);
    expect(e.lightIntensity, 0.4);
    expect(e.segment, 1);
    expect(e.withSegment(5).segment, 5);
  });

  test('첫 샷은 트래킹만 되면 바로 찍는다', () {
    final t = ShotTrigger();
    expect(t.evaluate(ev(0)).shoot, isTrue);
  });

  test('25cm 이동하면 찍고 5cm면 안 찍는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    expect(t.evaluate(ev(0.5, pos: [0.05, 0, 0])).shoot, isFalse);
    shoot(t, ev(1.0, pos: [0.26, 0, 0]));
  });

  test('12° 회전하면 찍는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    expect(t.evaluate(ev(0.5, rot: yaw(5))).shoot, isFalse);
    shoot(t, ev(1.0, rot: yaw(13)));
  });

  test('최소 간격 0.4초 안에는 안 찍는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    // 0.1초 뒤 0.03m — 속도 0.3m/s라 통과하지만 간격 미달
    expect(t.evaluate(ev(0.1, pos: [0.03, 0, 0])).shoot, isFalse);
  });

  test('트래킹이 끊기면 trackingLost, 10초 넘으면 trackingLostLong', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    expect(t.evaluate(ev(1, tracking: false)).feedback,
        CaptureFeedback.trackingLost);
    expect(t.evaluate(ev(11.5, tracking: false)).feedback,
        CaptureFeedback.trackingLostLong);
    expect(t.manualAllowed, isFalse);
  });

  test('어두우면 tooDark, 밝기 null은 통과', () {
    final t = ShotTrigger();
    expect(t.evaluate(ev(0, light: 0.05)).feedback, CaptureFeedback.tooDark);
    expect(t.evaluate(ev(0.5, light: null)).shoot, isTrue);
  });

  test('너무 빠르면 tooFast', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    // 0.1초에 0.2m = 2m/s
    final d = t.evaluate(ev(0.1, pos: [0.2, 0, 0]));
    expect(d.shoot, isFalse);
    expect(d.feedback, CaptureFeedback.tooFast);
    expect(t.manualAllowed, isFalse);
  });

  test('제자리에서 60° 넘게 돌면 rotatingInPlace로 막는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    var shots = 0;
    CaptureFeedback? last;
    // 초당 20°로 5초 회전 (0.1초 간격, 각속도 20°/s < 45°/s)
    for (var i = 1; i <= 50; i++) {
      final e = ev(i * 0.1, rot: yaw(i * 2.0));
      final d = t.evaluate(e);
      last = d.feedback;
      if (d.shoot) {
        shots++;
        t.recordShot(
            position: e.position, rotation: e.rotation, timestampNs: e.timestampNs);
      }
    }
    expect(last, CaptureFeedback.rotatingInPlace);
    expect(shots, lessThanOrEqualTo(5));
    // 옆으로 20cm 걸으면 풀린다
    final d = t.evaluate(ev(5.6, pos: [0.2, 0, 0], rot: yaw(100)));
    expect(d.feedback, isNot(CaptureFeedback.rotatingInPlace));
  });

  test('흐림 탈락 후에는 blurry 피드백, 다음 성공 샷에서 해제', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    t.recordRejected(0);
    expect(t.evaluate(ev(0.5, pos: [0.01, 0, 0])).feedback,
        CaptureFeedback.blurry);
    shoot(t, ev(1.0, pos: [0.3, 0, 0]));
    expect(t.evaluate(ev(1.5, pos: [0.31, 0, 0])).feedback,
        CaptureFeedback.ok);
  });

  test('흐림 탈락 직후 재시도도 최소 간격(0.4초)을 지킨다', () {
    final t = ShotTrigger();
    // 첫 샷 시도 → 탈락
    expect(t.evaluate(ev(0)).shoot, isTrue);
    t.recordRejected(0);
    expect(t.evaluate(ev(0.1)).shoot, isFalse);
    expect(t.evaluate(ev(0.2)).shoot, isFalse);
    expect(t.evaluate(ev(0.5)).shoot, isTrue);
  });

  test('3m 이상 돌고 시작점 50cm 안으로 오면 한 바퀴 완료 1회', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    // 1m x 1m 사각형을 0.1m씩, 0.25초 간격(0.4m/s)으로 한 바퀴
    final path = <List<double>>[];
    for (var i = 1; i <= 10; i++) {
      path.add([i * 0.1, 0, 0]);
    }
    for (var i = 1; i <= 10; i++) {
      path.add([1, 0, i * 0.1]);
    }
    for (var i = 9; i >= 0; i--) {
      path.add([i * 0.1, 0, 1]);
    }
    for (var i = 9; i >= 0; i--) {
      path.add([0, 0, i * 0.1]);
    }
    var completed = 0;
    for (var i = 0; i < path.length; i++) {
      final e = ev(0.25 * (i + 1), pos: path[i]);
      final d = t.evaluate(e);
      if (d.shoot) {
        t.recordShot(
            position: e.position, rotation: e.rotation, timestampNs: e.timestampNs);
      }
      if (t.consumeLoopCompleted()) completed++;
    }
    expect(completed, 1);
  });

  test('segment가 바뀌면 월드를 초기화하고 첫 샷처럼 찍는다', () {
    final t = ShotTrigger();
    shoot(t, ev(0));
    expect(t.evaluate(ev(1, pos: [0.01, 0, 0], segment: 1)).shoot, isTrue);
  });
}
