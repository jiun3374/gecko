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
  int? features = 200,
}) => ArPoseEvent(
  tracking: tracking ? ArTracking.tracking : ArTracking.paused,
  position: pos,
  rotation: rot,
  lightIntensity: light,
  timestampNs: (tSec * _sec).round(),
  segment: segment,
  featureCount: features,
);

/// Y축 회전 쿼터니언 (도)
List<double> yaw(double deg) {
  final r = deg * math.pi / 180 / 2;
  return [0, math.sin(r), 0, math.cos(r)];
}

/// [from]초부터 0.3초 동안 30Hz로 같은 자세를 유지한다. 찍혔으면 기록하고 true.
bool holdStill(
  ShotTrigger t,
  double from, {
  List<double> pos = const [0, 0, 0],
  List<double> rot = const [0, 0, 0, 1],
  int? features = 200,
  int segment = 0,
}) {
  for (var i = 0; i <= 9; i++) {
    final e = ev(
      from + i / 30,
      pos: pos,
      rot: rot,
      features: features,
      segment: segment,
    );
    final d = t.evaluate(e);
    if (d.shoot) {
      t.recordShot(
        position: e.position,
        rotation: e.rotation,
        timestampNs: e.timestampNs,
      );
      return true;
    }
  }
  return false;
}

void main() {
  test('ArPoseEvent.fromMap (featureCount 포함)', () {
    final e = ArPoseEvent.fromMap({
      'type': 'pose',
      'tracking': 'tracking',
      'position': [1, 2, 3],
      'rotation': [0, 0, 0, 1],
      'lightIntensity': 0.4,
      'timestampNs': 42,
      'segment': 1,
      'featureCount': 87,
    });
    expect(e.isTracking, isTrue);
    expect(e.position, [1.0, 2.0, 3.0]);
    expect(e.featureCount, 87);
    expect(e.withSegment(5).segment, 5);
    expect(e.withSegment(5).featureCount, 87);
  });

  test('첫 샷도 멈춰야 찍힌다 — 멈추기 전엔 holdStill', () {
    final t = ShotTrigger();
    final d = t.evaluate(ev(0));
    expect(d.shoot, isFalse);
    expect(d.feedback, CaptureFeedback.holdStill);
    expect(holdStill(t, 0.05), isTrue);
  });

  test('천천히라도 움직이는 중(초당 10°)에는 찍지 않는다', () {
    final t = ShotTrigger();
    for (var i = 0; i < 30; i++) {
      final d = t.evaluate(ev(i / 30, rot: yaw(i / 3)));
      expect(d.shoot, isFalse, reason: 'i=$i');
    }
    expect(
      t.evaluate(ev(1.0, rot: yaw(10))).feedback,
      CaptureFeedback.holdStill,
    );
  });

  test('팔로 한 뼘(12cm) 옮기고 멈추면 찍고, 5cm면 멈춰도 안 찍는다', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    expect(holdStill(t, 1, pos: [0.05, 0, 0]), isFalse);
    expect(t.evaluate(ev(1.4, pos: [0.05, 0, 0])).feedback, CaptureFeedback.ok);
    expect(holdStill(t, 2, pos: [0.13, 0, 0]), isTrue);
  });

  test('좌우로 왔다 갔다 해도 이미 찍은 자리는 다시 안 찍는다', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    expect(holdStill(t, 1, pos: [0.13, 0, 0]), isTrue);
    expect(holdStill(t, 2, pos: [0.26, 0, 0]), isTrue);
    // 되돌아오면 첫 샷 자리 근처 → 안 찍음
    expect(holdStill(t, 3, pos: [0.14, 0, 0]), isFalse);
    expect(holdStill(t, 4, pos: [0.02, 0, 0]), isFalse);
    // 같은 자리라도 높이를 바꾸면 새 자리
    expect(holdStill(t, 5, pos: [0.02, -0.3, 0]), isTrue);
  });

  test('12° 돌리고 멈추면 찍는다', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    expect(holdStill(t, 1, rot: yaw(5)), isFalse);
    expect(holdStill(t, 2, rot: yaw(13)), isTrue);
  });

  test('흐림 탈락 직후 같은 자리에서는 0.4초 동안 다시 찍지 않는다', () {
    final t = ShotTrigger();
    for (var i = 0; i <= 9; i++) {
      final e = ev(i / 30);
      if (t.evaluate(e).shoot) {
        t.recordRejected(e.timestampNs);
        // 같은 자리에서 30Hz로 계속 들어올 때 첫 재시도 시점
        for (var k = 1; k <= 30; k++) {
          final r = ev(i / 30 + k / 30);
          if (t.evaluate(r).shoot) {
            expect(
              r.timestampNs - e.timestampNs,
              greaterThanOrEqualTo(400000000),
            );
            return;
          }
        }
        fail('0.4초 뒤에는 다시 찍혀야 함');
      }
    }
    fail('첫 샷이 나와야 함');
  });

  test('트래킹이 끊기면 trackingLost, 10초 넘으면 trackingLostLong', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    expect(
      t.evaluate(ev(1, tracking: false)).feedback,
      CaptureFeedback.trackingLost,
    );
    expect(
      t.evaluate(ev(11.5, tracking: false)).feedback,
      CaptureFeedback.trackingLostLong,
    );
  });

  test('어두우면 tooDark, 밝기 null은 통과', () {
    final t = ShotTrigger();
    expect(t.evaluate(ev(0, light: 0.05)).feedback, CaptureFeedback.tooDark);
    expect(
      t.evaluate(ev(0.1, light: null)).feedback,
      CaptureFeedback.holdStill,
    );
  });

  test('너무 빠르면 tooFast', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    // 직전 이벤트(0.3초, 원점)에서 0.2초 만에 0.2m = 1m/s
    final d = t.evaluate(ev(0.5, pos: [0.2, 0, 0]));
    expect(d.shoot, isFalse);
    expect(d.feedback, CaptureFeedback.tooFast);
  });

  test('제자리에서 돌며 찍으면 60°에서 rotatingInPlace로 막는다', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    var shots = 0;
    var time = 0.4;
    var angle = 0.0;
    CaptureFeedback? last;
    for (var k = 0; k < 8; k++) {
      // 0.6초 동안 초당 20°로 12° 회전
      for (var i = 1; i <= 18; i++) {
        angle += 12 / 18;
        time += 1 / 30;
        last = t.evaluate(ev(time, rot: yaw(angle))).feedback;
      }
      if (holdStill(t, time, rot: yaw(angle))) shots++;
      time += 0.35;
      last = t.evaluate(ev(time, rot: yaw(angle))).feedback;
    }
    expect(shots, lessThanOrEqualTo(5));
    expect(last, CaptureFeedback.rotatingInPlace);
    // 옆으로 20cm 걸으면 풀린다
    t.evaluate(ev(time + 0.5, pos: [0.1, 0, 0], rot: yaw(angle)));
    final d = t.evaluate(ev(time + 1.0, pos: [0.2, 0, 0], rot: yaw(angle)));
    expect(d.feedback, isNot(CaptureFeedback.rotatingInPlace));
  });

  test('흐림 탈락 후 blurry 피드백, 다음 성공 샷에서 해제', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    t.recordRejected((0.3 * _sec).round());
    expect(
      t.evaluate(ev(1.0, pos: [0.01, 0, 0])).feedback,
      CaptureFeedback.blurry,
    );
    expect(holdStill(t, 2, pos: [0.3, 0, 0]), isTrue);
    expect(t.evaluate(ev(3, pos: [0.31, 0, 0])).feedback, CaptureFeedback.ok);
  });

  test('3m 이상 돌고 시작점 50cm 안으로 오면 한 바퀴 완료 1회', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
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
      t.evaluate(ev(0.5 + 0.25 * i, pos: path[i]));
      if (t.consumeLoopCompleted()) completed++;
    }
    expect(completed, 1);
  });

  test('segment가 바뀌면 월드를 초기화하고 멈추면 첫 샷처럼 찍는다', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    expect(holdStill(t, 1, pos: [0.01, 0, 0], segment: 1), isTrue);
  });

  test('수동 셔터: 제자리여도 누르면 멈출 때 찍힌다', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0), isTrue);
    expect(holdStill(t, 1), isFalse);
    t.armManual();
    expect(holdStill(t, 2), isTrue);
    expect(holdStill(t, 3), isFalse);
  });

  test('autoTrigger=false(계획 촬영): 이동해도 스스로 찍지 않고, armManual일 때만 찍는다', () {
    final t = ShotTrigger()..autoTrigger = false;
    expect(holdStill(t, 0), isFalse, reason: '첫 샷도 자동으로 안 찍음');
    expect(holdStill(t, 1, pos: [0.5, 0, 0]), isFalse);
    t.armManual();
    expect(holdStill(t, 2, pos: [0.5, 0, 0]), isTrue);
  });

  test('disarmManual: 표적에서 벗어나면 예약된 셔터를 취소', () {
    final t = ShotTrigger()..autoTrigger = false;
    t.armManual();
    t.disarmManual();
    expect(holdStill(t, 0), isFalse);
  });

  test('특징점이 적으면 lowTexture 경고, 그래도 멈추면 찍는다', () {
    final t = ShotTrigger();
    expect(holdStill(t, 0, features: 10), isTrue);
    expect(
      t.evaluate(ev(1, features: 10)).feedback,
      CaptureFeedback.lowTexture,
    );
    expect(t.evaluate(ev(1.1, features: null)).feedback, CaptureFeedback.ok);
  });
}
