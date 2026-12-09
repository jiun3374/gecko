import 'dart:math' as math;

import 'coverage_event.dart';

/// 저장된 사진 1장이 무엇을 볼 수 있는지(투영·가림 검사용).
/// position/rotation은 ARCore 원본(GL 카메라: +y 위, −z 전방, camera→world 쿼터니언 [x,y,z,w]).
/// fx..height는 저장된 사진(CPU 이미지) 픽셀 기준.
class CoverageView {
  final List<double> position;
  final List<double> rotation;
  final double fx;
  final double fy;
  final double cx;
  final double cy;
  final int width;
  final int height;
  final DepthGrid? depth;
  final int segment;

  const CoverageView({
    required this.position,
    required this.rotation,
    required this.fx,
    required this.fy,
    required this.cx,
    required this.cy,
    required this.width,
    required this.height,
    this.depth,
    required this.segment,
  });
}

/// 촬영 커버리지: 점마다 '각도가 다른 사진 몇 장에 찍혔나'를 센다.
/// 0 = 빨강(안 찍힘), 1 = 노랑(1장), 2+ = 투명(다각도 2장 이상).
/// 설계: docs/superpowers/specs/2026-09-28-coverage-overlay-design.md
class CoverageModel {
  CoverageModel({
    this.minAngleDeg = 15,
    this.minDistance = 0.2,
    this.maxDistance = 5,
    this.voxelSize = 0.1,
    this.cap = 3,
  });

  final double minAngleDeg;
  final double minDistance;
  final double maxDistance;
  final double voxelSize;
  final int cap;

  final List<CoverageView> _views = [];

  /// 세그먼트별 비춘 표면(10cm 칸 → 대표점, 관측 수)
  final Map<int, Map<int, _Voxel>> _voxels = {};

  List<CoverageView> get views => List.unmodifiable(_views);

  void addView(CoverageView v) {
    _views.add(v);
    final map = _voxels[v.segment];
    if (map == null) return;
    for (final vox in map.values) {
      if (vox.count < 2) vox.count = observations(vox.point, v.segment);
    }
  }

  void clear() {
    _views.clear();
    _voxels.clear();
  }

  /// 점 [p](월드, 같은 세그먼트)이 각도가 다른 사진 몇 장에 찍혔는지. [cap]에서 멈춘다.
  int observations(List<double> p, int segment) {
    final dirs = <List<double>>[];
    final cosMin = math.cos(minAngleDeg * math.pi / 180);
    for (final v in _views) {
      if (v.segment != segment) continue;
      final d = _seenDirection(v, p);
      if (d == null) continue;
      final distinct = dirs.every((o) => _dot(o, d) < cosMin);
      if (!distinct) continue;
      dirs.add(d);
      if (dirs.length >= cap) break;
    }
    return dirs.length;
  }

  /// 칸별 단계: −1 = 깊이 없음, 0/1/2.
  List<int> levels(CoverageFrame f) {
    final out = List<int>.filled(f.length, -1);
    for (var i = 0; i < f.length; i++) {
      final p = f.pointAt(i);
      if (p == null) continue;
      out[i] = math.min(2, observations(p, f.segment));
    }
    return out;
  }

  /// 지금 비추는 표면을 방 지도(10cm 칸)에 누적한다.
  void addSurface(CoverageFrame f) {
    final map = _voxels.putIfAbsent(f.segment, () => {});
    for (var i = 0; i < f.length; i++) {
      final p = f.pointAt(i);
      if (p == null) continue;
      final key = _key(p);
      if (map.containsKey(key)) continue;
      map[key] = _Voxel(p, observations(p, f.segment));
    }
  }

  /// 비춘 표면 중 각도가 다른 2장 이상에 찍힌 비율(0~1).
  double fillRatio(int segment) {
    final map = _voxels[segment];
    if (map == null || map.isEmpty) return 0;
    final filled = map.values.where((v) => v.count >= 2).length;
    return filled / map.length;
  }

  int _key(List<double> p) {
    int q(double v) => (v / voxelSize).floor() & 0x1FFFFF; // 21비트씩
    return (q(p[0]) << 42) | (q(p[1]) << 21) | q(p[2]);
  }

  /// [v] 사진에 [p]가 찍혔으면 카메라→점 단위 방향(월드), 아니면 null.
  List<double>? _seenDirection(CoverageView v, List<double> p) {
    final rel = [
      p[0] - v.position[0],
      p[1] - v.position[1],
      p[2] - v.position[2],
    ];
    final c = _rotateInverse(v.rotation, rel);
    final z = -c[2]; // GL 카메라는 −z를 본다
    if (z < minDistance || z > maxDistance) return null;
    final u = v.fx * c[0] / z + v.cx;
    final vv = v.cy - v.fy * c[1] / z;
    if (u < 0 || vv < 0 || u >= v.width || vv >= v.height) return null;
    final grid = v.depth;
    if (grid != null) {
      final gu = grid.fx * c[0] / z + grid.cx;
      final gv = grid.cy - grid.fy * c[1] / z;
      final d = grid.at(gu, gv);
      // 찍을 때 그 방향에 더 가까운 표면이 있었으면 가려진 것
      if (d > 0 && z > d * 1.1 + 0.05) return null;
    }
    final n = math.sqrt(rel[0] * rel[0] + rel[1] * rel[1] + rel[2] * rel[2]);
    return [rel[0] / n, rel[1] / n, rel[2] / n];
  }

  static double _dot(List<double> a, List<double> b) =>
      a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

  /// 쿼터니언 [q]의 역회전(켤레)으로 [v]를 돌린다.
  static List<double> _rotateInverse(List<double> q, List<double> v) {
    final x = -q[0], y = -q[1], z = -q[2], w = q[3];
    final tx = 2 * (y * v[2] - z * v[1]);
    final ty = 2 * (z * v[0] - x * v[2]);
    final tz = 2 * (x * v[1] - y * v[0]);
    return [
      v[0] + w * tx + (y * tz - z * ty),
      v[1] + w * ty + (z * tx - x * tz),
      v[2] + w * tz + (x * ty - y * tx),
    ];
  }
}

class _Voxel {
  final List<double> point;
  int count;
  _Voxel(this.point, this.count);
}
