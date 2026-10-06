import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/ar_capture/coverage_event.dart';
import 'package:gecko/services/ar_capture/coverage_model.dart';

const identity = [0.0, 0.0, 0.0, 1.0];

/// 원점에서 −z를 보는 100×100 사진 (GL 카메라: +y 위, −z 전방)
CoverageView view({
  List<double> position = const [0, 0, 0],
  List<double> rotation = identity,
  DepthGrid? depth,
  int segment = 0,
}) =>
    CoverageView(
      position: position,
      rotation: rotation,
      fx: 100,
      fy: 100,
      cx: 50,
      cy: 50,
      width: 100,
      height: 100,
      depth: depth,
      segment: segment,
    );

DepthGrid flatDepth(double meters) => DepthGrid(
      fx: 10,
      fy: 10,
      cx: 5,
      cy: 5,
      cols: 10,
      rows: 10,
      meters: Float32List(100)..fillRange(0, 100, meters),
    );

CoverageFrame frameOf(List<List<double>?> points, {int segment = 0}) {
  final world = Float32List(points.length * 3);
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    for (var k = 0; k < 3; k++) {
      world[i * 3 + k] = p == null ? double.nan : p[k];
    }
  }
  return CoverageFrame(
    mode: 'depth',
    cols: points.length,
    rows: 1,
    world: world,
    screen: Float32List(points.length * 2),
    position: const [0, 0, 0],
    rotation: identity,
    timestampNs: 1,
    segment: segment,
  );
}

void main() {
  test('사진 안에 들어오고 적당한 거리면 찍힌 것으로 센다', () {
    final m = CoverageModel()..addView(view());
    expect(m.observations([0, 0, -2], 0), 1);
    expect(m.observations([0, 0, 2], 0), 0, reason: '카메라 뒤');
    expect(m.observations([3, 0, -2], 0), 0, reason: '사진 밖');
    expect(m.observations([0, 0, -6], 0), 0, reason: '5m보다 멂');
    expect(m.observations([0, 0, -0.1], 0), 0, reason: '0.2m보다 가까움');
  });

  test('사진을 찍을 때 앞에 벽이 있었으면(깊이) 뒤쪽 점은 가려진 것', () {
    final m = CoverageModel()..addView(view(depth: flatDepth(1.0)));
    expect(m.observations([0, 0, -2], 0), 0);
    expect(m.observations([0, 0, -1], 0), 1, reason: '벽 위의 점');
    final noInfo = CoverageModel()..addView(view(depth: flatDepth(0)));
    expect(noInfo.observations([0, 0, -2], 0), 1, reason: '깊이 0 = 정보 없음');
  });

  test('같은 자리·방향에서 여러 장은 1장으로, 5° 이상 다른 각도면 추가로 센다', () {
    final m = CoverageModel()
      ..addView(view())
      ..addView(view());
    expect(m.observations([0, 0, -2], 0), 1);
    m.addView(view(position: const [1, 0, 0]));
    expect(m.observations([0, 0, -2], 0), 2);
  });

  test('다른 세그먼트(세션 재시작) 사진은 세지 않는다', () {
    final m = CoverageModel()..addView(view(segment: 1));
    expect(m.observations([0, 0, -2], 0), 0);
    expect(m.observations([0, 0, -2], 1), 1);
  });

  test('levels: 칸별 0(빨강)/1(노랑)/2(투명), 깊이 없는 칸은 −1', () {
    final m = CoverageModel()..addView(view());
    final f = frameOf([
      [0, 0, -2],
      null,
      [0, 0, 2],
    ]);
    expect(m.levels(f), [1, -1, 0]);
    m.addView(view(position: const [1, 0, 0]));
    expect(m.levels(f), [2, -1, 0]);
  });

  test('fillRatio: 비춘 표면 중 2장 이상 찍힌 비율 (10cm 칸)', () {
    final m = CoverageModel();
    // 정면 벽의 두 점 + 뒤쪽 벽의 한 점을 비춤 (같은 10cm 칸 중복은 1개)
    m.addSurface(frameOf([
      [0, 0, -2],
      [0.02, 0, -2],
      [0, 0, 3],
    ]));
    expect(m.fillRatio(0), 0);
    m.addView(view());
    m.addView(view(position: const [1, 0, 0]));
    expect(m.fillRatio(0), closeTo(0.5, 1e-9));
  });

  test('회전된 사진: y축으로 180° 돌면 +z를 본다', () {
    final s = math.sin(math.pi / 2);
    final c = math.cos(math.pi / 2);
    final m = CoverageModel()..addView(view(rotation: [0, s, 0, c]));
    expect(m.observations([0, 0, 2], 0), 1);
    expect(m.observations([0, 0, -2], 0), 0);
  });

  test('CoverageFrame.fromMap', () {
    final f = CoverageFrame.fromMap({
      'type': 'coverage',
      'mode': 'depth',
      'cols': 2,
      'rows': 1,
      'world': Float32List.fromList([0, 0, -1, double.nan, 0, 0]),
      'screen': Float32List.fromList([0.25, 0.5, 0.75, 0.5]),
      'depth': Float32List.fromList([1, 0]),
      'depthFx': 1.0,
      'depthFy': 1.0,
      'depthCx': 1.0,
      'depthCy': 0.5,
      'position': [0, 0, 0],
      'rotation': [0, 0, 0, 1],
      'timestampNs': 5,
      'segment': 2,
    });
    expect(f.length, 2);
    expect(f.pointAt(0), [0, 0, -1]);
    expect(f.pointAt(1), isNull);
    expect(f.depth!.cols, 2);
    expect(f.depth!.meters[0], 1);
    expect(f.segment, 2);
  });
}
