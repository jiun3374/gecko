// test/services/pose_math_test.dart
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/capture_pose.dart';
import 'package:gecko/services/ar_capture/pose_math.dart';

void main() {
  final s = math.sqrt(0.5);
  final identity = [0.0, 0.0, 0.0, 1.0];
  final yaw90 = [0.0, s, 0.0, s]; // Y축 90°

  test('distance3', () {
    expect(distance3([0, 0, 0], [3, 4, 0]), closeTo(5, 1e-9));
  });

  test('quatAngleDeg: 같은 회전 0°, Y축 90°', () {
    expect(quatAngleDeg(identity, identity), closeTo(0, 1e-6));
    expect(quatAngleDeg(identity, yaw90), closeTo(90, 1e-6));
    // q와 -q는 같은 회전
    expect(
      quatAngleDeg(yaw90, yaw90.map((v) => -v).toList()),
      closeTo(0, 1e-6),
    );
  });

  test('quatToMatrix: Y축 90°', () {
    final m = quatToMatrix(yaw90);
    final expected = [
      [0.0, 0.0, 1.0],
      [0.0, 1.0, 0.0],
      [-1.0, 0.0, 0.0],
    ];
    for (var r = 0; r < 3; r++) {
      for (var c = 0; c < 3; c++) {
        expect(m[r][c], closeTo(expected[r][c], 1e-9), reason: 'r$r c$c');
      }
    }
  });

  test('glToCvRotation: 2,3열 부호 반전', () {
    final cv = glToCvRotation(quatToMatrix(identity));
    expect(cv, [
      [1.0, -0.0, -0.0],
      [0.0, -1.0, -0.0],
      [0.0, -0.0, -1.0],
    ]);
  });

  test('forwardXZ: 기본 자세는 -Z를 본다', () {
    final f = forwardXZ(identity);
    expect(f[0], closeTo(0, 1e-9));
    expect(f[1], closeTo(-1, 1e-9));
  });

  test('CapturePose JSON 왕복', () {
    const p = CapturePose(
      position: [1, 2, 3],
      rotation: [0, 0, 0, 1],
      width: 1920,
      height: 1080,
      fx: 1450.5,
      fy: 1451.0,
      cx: 960,
      cy: 540,
      segment: 2,
      timestampNs: 123456789,
    );
    final back = CapturePose.fromJson(p.toJson());
    expect(back.position, [1, 2, 3]);
    expect(back.rotation, [0, 0, 0, 1]);
    expect(back.width, 1920);
    expect(back.fx, 1450.5);
    expect(back.segment, 2);
    expect(back.timestampNs, 123456789);
  });
}
