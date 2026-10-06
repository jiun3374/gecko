import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/capture/widgets/trajectory_minimap.dart';
import 'package:gecko/services/ar_capture/room_model.dart';

void main() {
  test('바닥 평면은 XZ 다각형, 벽 평면은 위에서 본 선분', () {
    final floor = ArPlane(
      id: 1,
      kind: 'floor',
      center: const [0, 0, 0],
      normal: const [0, 1, 0],
      polygon: Float32List.fromList([0, 0, 0, 2, 0, 0, 2, 0, 3, 0, 0, 3]),
    );
    // z = -1 에 있는 벽, x 0~2, 높이 0.5~1.5
    final wall = ArPlane(
      id: 2,
      kind: 'wall',
      center: const [1, 1, -1],
      normal: const [0, 0, 1],
      polygon: Float32List.fromList([0, 0.5, -1, 2, 0.5, -1, 2, 1.5, -1, 0, 1.5, -1]),
    );
    final floors = TrajectoryMinimap.floorPolygons([floor, wall]);
    expect(floors.single, [
      [0.0, 0.0], [2.0, 0.0], [2.0, 3.0], [0.0, 3.0],
    ]);
    final seg = TrajectoryMinimap.wallSegments([floor, wall]).single;
    final xs = [seg[0][0], seg[1][0]]..sort();
    expect(xs[0], closeTo(0, 1e-6));
    expect(xs[1], closeTo(2, 1e-6));
    expect(seg[0][1], closeTo(-1, 1e-6));
    expect(seg[1][1], closeTo(-1, 1e-6));
  });
}
