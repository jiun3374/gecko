import 'dart:typed_data';

/// 사진을 찍던 순간의 저해상도 깊이 격자(미터, 0 = 정보 없음). 가림 검사용.
/// 좌표: 격자 칸 단위 intrinsics (u = fx·x/z + cx, v = cy − fy·y/z; GL 카메라 기준).
class DepthGrid {
  final double fx;
  final double fy;
  final double cx;
  final double cy;
  final int cols;
  final int rows;
  final Float32List meters;

  const DepthGrid({
    required this.fx,
    required this.fy,
    required this.cx,
    required this.cy,
    required this.cols,
    required this.rows,
    required this.meters,
  });

  /// (u, v) 칸의 깊이. 범위 밖이면 0.
  double at(double u, double v) {
    final c = u.floor();
    final r = v.floor();
    if (c < 0 || r < 0 || c >= cols || r >= rows) return 0;
    return meters[r * cols + c];
  }
}

Float32List _floats(dynamic v) {
  if (v is Float32List) return v;
  if (v is Float64List) return Float32List.fromList(v);
  if (v is List) {
    return Float32List.fromList(v.map((e) => (e as num).toDouble()).toList());
  }
  return Float32List(0);
}

List<double> _doubles(dynamic v, List<double> fallback) =>
    v is List ? v.map((e) => (e as num).toDouble()).toList() : fallback;

/// 네이티브가 약 5Hz로 보내는 커버리지 샘플.
/// - mode 'depth': 화면을 cols×rows 격자로 나눈 칸마다 깊이로 구한 월드 좌표
/// - mode 'points': ARCore 특징점(깊이 미지원 기기), rows = 1
/// world는 칸마다 xyz(무효 칸은 NaN), screen은 칸마다 화면 정규 좌표(0~1).
class CoverageFrame {
  final String mode;
  final int cols;
  final int rows;
  final Float32List world;
  final Float32List screen;
  final DepthGrid? depth;
  final List<double> position;
  final List<double> rotation;
  final int timestampNs;
  final int segment;

  const CoverageFrame({
    required this.mode,
    required this.cols,
    required this.rows,
    required this.world,
    required this.screen,
    this.depth,
    required this.position,
    required this.rotation,
    required this.timestampNs,
    required this.segment,
  });

  int get length => world.length ~/ 3;

  /// i번째 칸의 월드 좌표. 깊이가 없으면 null.
  List<double>? pointAt(int i) {
    final x = world[i * 3];
    if (x.isNaN) return null;
    return [x, world[i * 3 + 1], world[i * 3 + 2]];
  }

  CoverageFrame withSegment(int value) => CoverageFrame(
        mode: mode,
        cols: cols,
        rows: rows,
        world: world,
        screen: screen,
        depth: depth,
        position: position,
        rotation: rotation,
        timestampNs: timestampNs,
        segment: value,
      );

  factory CoverageFrame.fromMap(Map<dynamic, dynamic> m) {
    final cols = (m['cols'] as num?)?.toInt() ?? 0;
    final rows = (m['rows'] as num?)?.toInt() ?? 0;
    final depth = m['depth'] == null
        ? null
        : DepthGrid(
            fx: (m['depthFx'] as num).toDouble(),
            fy: (m['depthFy'] as num).toDouble(),
            cx: (m['depthCx'] as num).toDouble(),
            cy: (m['depthCy'] as num).toDouble(),
            cols: cols,
            rows: rows,
            meters: _floats(m['depth']),
          );
    return CoverageFrame(
      mode: (m['mode'] as String?) ?? 'depth',
      cols: cols,
      rows: rows,
      world: _floats(m['world']),
      screen: _floats(m['screen']),
      depth: depth,
      position: _doubles(m['position'], const [0, 0, 0]),
      rotation: _doubles(m['rotation'], const [0, 0, 0, 1]),
      timestampNs: (m['timestampNs'] as num?)?.toInt() ?? 0,
      segment: (m['segment'] as num?)?.toInt() ?? 0,
    );
  }
}
