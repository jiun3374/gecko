import 'dart:math' as math;

import 'pose_math.dart';

/// 둘레 자리 촬영 계획: 사용자가 찍은 모서리로 방 둘레에 '자리'를 만들고,
/// 자리마다 **방 안쪽을 보며** 왼쪽 끝→오른쪽 끝 5방향 × 눈높이·허리 2단 = 10칸을 채운다.
/// 자리 = 모서리마다 1곳(모서리 안쪽) + 긴 벽은 가운데 1~2곳(벽에서 안쪽으로 0.45m).
/// 설계: docs/superpowers/specs/2026-09-28-anchored-paint-design.md (둘레 자리 촬영)
class Station {
  final int id;

  /// 바닥 위 [x, z]
  final List<double> position;

  /// 안쪽을 보는 가운데 방향(라디안, atan2(z, x))
  final double yawCenter;

  /// 좌우로 도는 폭(라디안, 한쪽). 5방향 = center ± span, ± span/2, center
  final double yawSpan;
  final String kind; // 'corner' | 'wall'

  const Station({
    required this.id,
    required this.position,
    required this.yawCenter,
    required this.yawSpan,
    required this.kind,
  });

  /// k번째(0~4) 방향의 각도
  double direction(int k) => yawCenter + yawSpan * (k - 2) / 2;
}

class StationStatus {
  final Station station;

  /// 자리까지 거리(m)
  final double distance;
  final bool inPlace;
  final String message;

  /// 지금 자리에서 다음에 채울 칸(방향 0~4, 높이 0 허리 1 눈높이). 없으면 null
  final ({int dir, int high})? target;

  const StationStatus({
    required this.station,
    required this.distance,
    required this.inPlace,
    required this.message,
    required this.target,
  });
}

class StationPlan {
  StationPlan._(this.stations, this.floorY);

  final List<Station> stations;
  final double floorY;

  static const int directions = 5;
  static const int slotsPerStation = directions * 2;

  /// 자리로 인정하는 반경(m) — 가구 때문에 정확히 못 서도 됨
  static const double radius = 1.0;
  static const double highBand = 1.1;
  static const double cornerInset = 0.5;
  static const double wallInset = 0.45;

  /// 벽 길이가 이보다 길면 가운데 자리, 이 2배보다 길면 두 곳
  static const double wallStationEvery = 2.6;

  final Map<int, Set<int>> _done = {};
  final Set<int> _skipped = {};

  /// 찍은 모서리(3개 이상, 닫힌 다각형)로 자리를 만든다. 모서리 수는 방마다 다르다.
  static StationPlan? fromCorners(List<List<double>> corners, double floorY) {
    final n = corners.length;
    if (n < 3) return null;
    final cx = corners.fold(0.0, (a, c) => a + c[0]) / n;
    final cz = corners.fold(0.0, (a, c) => a + c[1]) / n;
    // 벽 i: corners[i] → corners[i+1], 안쪽 법선
    final normals = <List<double>>[];
    final lengths = <double>[];
    for (var i = 0; i < n; i++) {
      final a = corners[i], b = corners[(i + 1) % n];
      final dx = b[0] - a[0], dz = b[1] - a[1];
      final len = math.sqrt(dx * dx + dz * dz);
      var nx = -dz / len, nz = dx / len;
      // 중심 쪽을 향하게
      final mx = (a[0] + b[0]) / 2, mz = (a[1] + b[1]) / 2;
      if (nx * (cx - mx) + nz * (cz - mz) < 0) {
        nx = -nx;
        nz = -nz;
      }
      normals.add([nx, nz]);
      lengths.add(len);
    }
    final out = <Station>[];
    var id = 0;
    for (var i = 0; i < n; i++) {
      // 모서리 i: 앞 벽(i-1)과 뒤 벽(i)의 안쪽 법선 이등분 방향으로 들어간 자리
      final np = normals[(i - 1 + n) % n], nn = normals[i];
      var bx = np[0] + nn[0], bz = np[1] + nn[1];
      var bl = math.sqrt(bx * bx + bz * bz);
      if (bl < 1e-6) {
        bx = nn[0];
        bz = nn[1];
        bl = 1;
      }
      bx /= bl;
      bz /= bl;
      final c = corners[i];
      // 두 벽 사이 각이 좁을수록 좌우 폭을 줄인다(벽 두 개 사이를 다 본다)
      final cosA = (np[0] * nn[0] + np[1] * nn[1]).clamp(-1.0, 1.0);
      final between = math.pi - math.acos(cosA); // 벽 사이 내각
      out.add(Station(
        id: id++,
        position: [c[0] + bx * cornerInset * 1.4, c[1] + bz * cornerInset * 1.4],
        yawCenter: math.atan2(bz, bx),
        yawSpan: (between / 2 - math.pi / 18).clamp(math.pi / 6, math.pi * 0.4),
        kind: 'corner',
      ));
      // 벽 i 가운데 자리(긴 벽은 두 곳)
      final a = corners[i], b = corners[(i + 1) % n];
      final count = lengths[i] >= wallStationEvery * 2 ? 2 : (lengths[i] >= wallStationEvery ? 1 : 0);
      for (var k = 1; k <= count; k++) {
        final t = k / (count + 1);
        out.add(Station(
          id: id++,
          position: [
            a[0] + (b[0] - a[0]) * t + nn[0] * wallInset,
            a[1] + (b[1] - a[1]) * t + nn[1] * wallInset,
          ],
          yawCenter: math.atan2(nn[1], nn[0]),
          yawSpan: math.pi * 0.39, // ±70°
          kind: 'wall',
        ));
      }
    }
    return StationPlan._(out, floorY);
  }

  int get total => stations.length;
  int doneSlots(int id) => _done[id]?.length ?? 0;
  bool isSlotDone(int id, int dir, int high) => _done[id]?.contains(dir * 2 + high) ?? false;
  bool isComplete(int id) => doneSlots(id) >= slotsPerStation;
  bool isSkipped(int id) => _skipped.contains(id);
  int get completedStations => stations.where((s) => isComplete(s.id) || isSkipped(s.id)).length;

  /// 채운 칸 비율(건너뛴 자리는 분모에서 뺌)
  double get progress {
    final active = stations.where((s) => !isSkipped(s.id)).length;
    if (active == 0) return 1;
    var done = 0;
    for (final s in stations) {
      if (!isSkipped(s.id)) done += doneSlots(s.id);
    }
    return done / (active * slotsPerStation);
  }

  /// 전체 목표 장수(자리 × 10)
  int get targetPhotos => stations.length * slotsPerStation;

  void skip(int id) => _skipped.add(id);

  Station? nearest(List<double> xz) {
    Station? best;
    var bd = double.infinity;
    for (final s in stations) {
      final d = _dist(s.position, xz);
      if (d < bd) {
        bd = d;
        best = s;
      }
    }
    return best;
  }

  /// 아직 안 끝난(건너뛰지 않은) 자리 중 가장 가까운 것
  Station? nextStation(List<double> xz) {
    Station? best;
    var bd = double.infinity;
    for (final s in stations) {
      if (isComplete(s.id) || isSkipped(s.id)) continue;
      final d = _dist(s.position, xz);
      if (d < bd) {
        bd = d;
        best = s;
      }
    }
    return best;
  }

  /// 방향 각도 → 가장 가까운 5방향 칸(허용 ± 폭/4 + 8°). 밖이면 null
  int? directionSlot(Station s, double yaw) {
    final step = s.yawSpan / 2;
    int? best;
    var bd = double.infinity;
    for (var k = 0; k < directions; k++) {
      final d = _angleDiff(yaw, s.direction(k)).abs();
      if (d < bd) {
        bd = d;
        best = k;
      }
    }
    return bd <= step / 2 + math.pi / 22.5 ? best : null;
  }

  /// 사진 하나 반영: 자리 반경 안이고 안쪽 방향이면 칸을 채운다
  ({int station, int dir, int high})? addPhoto(List<double> position, List<double> rotation) {
    final s = nearest([position[0], position[2]]);
    if (s == null || _dist(s.position, [position[0], position[2]]) > radius) return null;
    final f = forwardXZ(rotation);
    final dir = directionSlot(s, math.atan2(f[1], f[0]));
    if (dir == null) return null;
    final high = position[1] - floorY >= highBand ? 1 : 0;
    _done.putIfAbsent(s.id, () => {}).add(dir * 2 + high);
    return (station: s.id, dir: dir, high: high);
  }

  /// 지금 자리·방향에 맞는 안내
  StationStatus? evaluate(List<double> position, List<double> rotation) {
    final xz = [position[0], position[2]];
    final here = nearest(xz);
    final inPlace = here != null && _dist(here.position, xz) <= radius && !isComplete(here.id) && !isSkipped(here.id);
    if (!inPlace) {
      final next = nextStation(xz);
      if (next == null) {
        return here == null
            ? null
            : StationStatus(station: here, distance: 0, inPlace: false, message: '모든 자리를 다 찍었어요!', target: null);
      }
      final d = _dist(next.position, xz);
      return StationStatus(
        station: next,
        distance: d,
        inPlace: false,
        message: '자리 ${next.id + 1}로 이동하세요 (${d.toStringAsFixed(1)}m) · 벽에 등을 대고 방 안쪽을 보세요',
        target: null,
      );
    }
    final s = here;
    final done = _done[s.id] ?? const <int>{};
    final f = forwardXZ(rotation);
    final yaw = math.atan2(f[1], f[0]);
    final high = position[1] - floorY >= highBand ? 1 : 0;
    // 같은 높이에서 안 찍은 방향 중 가장 가까운 것, 없으면 다른 높이
    ({int dir, int high})? target;
    for (final h in [high, 1 - high]) {
      int? bestDir;
      var bd = double.infinity;
      for (var k = 0; k < directions; k++) {
        if (done.contains(k * 2 + h)) continue;
        final d = _angleDiff(yaw, s.direction(k)).abs();
        if (d < bd) {
          bd = d;
          bestDir = k;
        }
      }
      if (bestDir != null) {
        target = (dir: bestDir, high: h);
        break;
      }
    }
    if (target == null) {
      return StationStatus(station: s, distance: 0, inPlace: true, message: '자리 완료! 다음 자리로 가세요', target: null);
    }
    final parts = <String>[];
    if (target.high != high) parts.add(target.high == 1 ? '눈높이로 올려서' : '허리 높이로 내려서');
    final diff = _angleDiff(s.direction(target.dir), yaw); // +면 왼쪽(반시계), −면 오른쪽
    final deg = (diff.abs() * 180 / math.pi).round();
    if (deg > 12) {
      // 오른쪽 벡터 = (−fz, fx). 목표가 오른쪽이면 '오른쪽으로'
      final tx = math.cos(s.direction(target.dir)), tz = math.sin(s.direction(target.dir));
      final right = tx * -f[1] + tz * f[0] > 0;
      parts.add('${right ? '오른쪽' : '왼쪽'}으로 $deg° 돌려서');
    } else {
      parts.add('여기서 멈추면 찍혀요');
    }
    final hDone = [0, 1].map((h) => [for (var k = 0; k < directions; k++) done.contains(k * 2 + h)].where((b) => b).length);
    return StationStatus(
      station: s,
      distance: 0,
      inPlace: true,
      message: '자리 ${s.id + 1} · ${parts.join(' · ')} (눈높이 ${hDone.last}/5 · 허리 ${hDone.first}/5)',
      target: target,
    );
  }

  static double _dist(List<double> a, List<double> b) =>
      math.sqrt(math.pow(a[0] - b[0], 2) + math.pow(a[1] - b[1], 2));

  /// a − b 를 −π~π 로
  static double _angleDiff(double a, double b) {
    var d = a - b;
    while (d > math.pi) {
      d -= 2 * math.pi;
    }
    while (d < -math.pi) {
      d += 2 * math.pi;
    }
    return d;
  }
}
