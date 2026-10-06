import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/ar_capture/ar_pose_event.dart';
import 'package:gecko/services/ar_capture/projection.dart';
import 'package:gecko/services/ar_capture/room_model.dart';

void main() {
  // 단위 행렬 투영: ndc = (x, y)
  final identity = Float32List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
  const size = Size(200, 100);

  test('projectToScreen: ndc(−1..1) → 화면 픽셀, y는 아래로', () {
    expect(projectToScreen(const [0, 0, 0], identity, size), const Offset(100, 50));
    expect(projectToScreen(const [1, 1, 0], identity, size), const Offset(200, 0));
    expect(projectToScreen(const [-1, -1, 0], identity, size), const Offset(0, 100));
  });

  test('projectToScreen: w ≤ 0(카메라 뒤)면 null', () {
    final behind = Float32List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, -1]);
    expect(projectToScreen(const [0, 0, 0], behind, size), isNull);
  });

  test('ArPoseEvent.fromMap: viewProj', () {
    final e = ArPoseEvent.fromMap({
      'tracking': 'tracking',
      'position': [0, 0, 0],
      'rotation': [0, 0, 0, 1],
      'timestampNs': 1,
      'viewProj': identity,
    });
    expect(e.viewProj!.length, 16);
    expect(e.withSegment(3).viewProj, isNotNull);
  });

  test('ArPlaneSet.fromMap', () {
    final s = ArPlaneSet.fromMap({
      'type': 'planes',
      'planes': [
        {
          'id': 7,
          'kind': 'floor',
          'center': [0, 0, 0],
          'normal': [0, 1, 0],
          'polygon': Float32List.fromList([0, 0, 0, 1, 0, 0, 1, 0, 1]),
        },
      ],
      'timestampNs': 5,
      'segment': 1,
    });
    expect(s.planes.single.kind, 'floor');
    expect(s.planes.single.horizontalArea, closeTo(0.5, 1e-6));
    expect(s.segment, 1);
  });
}
