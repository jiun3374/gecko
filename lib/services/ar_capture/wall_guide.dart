import 'dart:math' as math;

import 'pose_math.dart';

/// 벽 단위 각도 안내.
/// 사용자가 찍은 모서리로 만든 벽마다 "왼쪽·가운데·오른쪽(벽을 따라 3등분) × 눈높이·허리 높이" 6칸을 채워야 완료.
/// 사진(위치·방향)이 어느 벽을 보고 어느 칸에서 찍혔는지 세고, 지금 보는 벽에서 빠진 칸으로 가는 안내를 만든다.
/// 설계: docs/superpowers/specs/2026-09-28-anchored-paint-design.md (벽 단위 각도 안내)
class WallGuide {
  WallGuide({
    required this.corners,
    required this.floorY,
    this.highBand = 1.1,
    this.maxDistance = 6.0,
  }) : walls = _wallsOf(corners);

  /// 찍은 모서리 [x, z] (3개 이상, 닫힌 다각형)
  final List<List<double>> corners;
  final double floorY;

  /// 카메라 높이가 바닥에서 이 이상이면 '눈높이', 아니면 '허리 높이'
  final double highBand;
  final double maxDistance;

  /// 벽 선분 [x0, z0, x1, z1]
  final List<List<double>> walls;

  static const int sectorsPerWall = 6;

  /// 벽별 채운 칸(0~5: 구역×2+높이. 구역 0=시작 쪽, 높이 0=허리, 1=눈높이)
  final Map<int, Set<int>> _done = {};

  static List<List<double>> _wallsOf(List<List<double>> c) {
    if (c.length < 3) return const [];
    return [
      for (var i = 0; i < c.length; i++) [c[i][0], c[i][1], c[(i + 1) % c.length][0], c[(i + 1) % c.length][1]],
    ];
  }

  int get wallCount => walls.length;
  int doneCount(int wall) => _done[wall]?.length ?? 0;
  bool isDone(int wall, int sector) => _done[wall]?.contains(sector) ?? false;
  int get totalDone => _done.values.fold(0, (a, s) => a + s.length);
  double get progress => walls.isEmpty ? 0 : totalDone / (walls.length * sectorsPerWall);

  /// 너무 위(천장)·아래(바닥)를 보면 벽을 보는 게 아니다: 전방의 y 성분이 이보다 크면 제외
  static const double _maxPitchY = 0.7;

  bool _looksAtWallBand(List<double> rotation) {
    final m = quatToMatrix(rotation);
    return (-m[1][2]).abs() <= _maxPitchY; // GL 카메라 전방 = −(3열)
  }

  /// 사진 하나 반영. 어떤 벽을 보고 있었으면 (벽, 칸)을 돌려준다.
  ({int wall, int sector})? addPhoto(List<double> position, List<double> rotation) {
    if (!_looksAtWallBand(rotation)) return null;
    final f = forwardXZ(rotation);
    final w = facingWall([position[0], position[2]], f);
    if (w == null) return null;
    final s = sectorOf(w, position);
    _done.putIfAbsent(w, () => {}).add(s);
    return (wall: w, sector: s);
  }

  /// 위치 [x, z] 에서 [forward] 방향으로 봤을 때 처음 만나는 벽(거리 [maxDistance] 안). 없으면 null.
  int? facingWall(List<double> p, List<double> forward) {
    final fl = math.sqrt(forward[0] * forward[0] + forward[1] * forward[1]);
    if (fl < 1e-6) return null;
    final fx = forward[0] / fl, fz = forward[1] / fl;
    int? best;
    var bestT = maxDistance;
    for (var i = 0; i < walls.length; i++) {
      final w = walls[i];
      final dx = w[2] - w[0], dz = w[3] - w[1];
      final den = fx * dz - fz * dx;
      if (den.abs() < 1e-9) continue;
      final t = ((w[0] - p[0]) * dz - (w[1] - p[1]) * dx) / den;
      final u = ((w[0] - p[0]) * fz - (w[1] - p[1]) * fx) / den;
      if (t > 0.05 && t < bestT && u >= -0.02 && u <= 1.02) {
        bestT = t;
        best = i;
      }
    }
    return best;
  }

  /// 벽 [wall]을 볼 때 카메라 [position](xyz)이 속한 칸(0~5)
  int sectorOf(int wall, List<double> position) {
    final w = walls[wall];
    final dx = w[2] - w[0], dz = w[3] - w[1];
    final len2 = dx * dx + dz * dz;
    var k = len2 > 0 ? ((position[0] - w[0]) * dx + (position[2] - w[1]) * dz) / len2 : 0.5;
    k = k.clamp(0.0, 0.999);
    final third = (k * 3).floor();
    final high = position[1] - floorY >= highBand ? 1 : 0;
    return third * 2 + high;
  }

  /// 지금 자리(xyz)·방향에서의 안내. 보는 벽이 없으면 null.
  WallHint? hint(List<double> position, List<double> rotation) {
    if (!_looksAtWallBand(rotation)) return null;
    final f = forwardXZ(rotation);
    final w = facingWall([position[0], position[2]], f);
    if (w == null) return null;
    final here = sectorOf(w, position);
    final done = _done[w] ?? const <int>{};
    if (done.length >= sectorsPerWall) {
      return WallHint(wall: w, done: done.length, message: '이 벽은 다 찍었어요. 다음 벽으로 돌아 주세요', target: null);
    }
    // 빠진 칸 중 가장 가까운 것(같은 구역 우선, 그다음 옆 구역)
    final curThird = here ~/ 2, curHigh = here % 2;
    int? target;
    var bestCost = 1 << 30;
    for (var s = 0; s < sectorsPerWall; s++) {
      if (done.contains(s)) continue;
      final cost = (s ~/ 2 - curThird).abs() * 2 + (s % 2 == curHigh ? 0 : 1);
      if (cost < bestCost) {
        bestCost = cost;
        target = s;
      }
    }
    if (target == null) return null;
    final tThird = target ~/ 2, tHigh = target % 2;
    final parts = <String>[];
    if (tThird != curThird) {
      // 벽의 +u 방향이 사용자 오른쪽인지: 오른쪽 벡터 = (−fz, fx)
      final wl = walls[w];
      final ux = wl[2] - wl[0], uz = wl[3] - wl[1];
      final rightDot = ux * -f[1] + uz * f[0];
      final toPlus = tThird > curThird;
      final goRight = toPlus == (rightDot > 0);
      final wallLen = math.sqrt(ux * ux + uz * uz);
      final meters = (wallLen / 3 * (tThird - curThird).abs()).clamp(0.5, 5.0);
      parts.add('${goRight ? '오른쪽' : '왼쪽'}으로 ${meters.toStringAsFixed(1).replaceAll('.0', '')}m');
    }
    if (tHigh != curHigh) parts.add(tHigh == 1 ? '눈높이로 올려서' : '허리 높이로 내려서');
    final msg = parts.isEmpty
        ? '여기서 멈추면 찍혀요'
        : '${parts.join(' · ')} 이 벽을 찍어 주세요';
    return WallHint(wall: w, done: done.length, message: msg, target: target);
  }
}

class WallHint {
  final int wall;
  final int done;
  final String message;

  /// 다음에 채울 칸(없으면 벽 완료)
  final int? target;

  const WallHint({required this.wall, required this.done, required this.message, required this.target});
}
