import 'dart:math' as math;
import 'dart:typed_data';

import 'coverage_event.dart';

/// ARCore 평면 하나(월드 좌표, y 위, 미터).
/// kind: 'floor'(위를 향한 수평) | 'wall'(수직) | 'ceiling'(아래를 향한 수평) | 'other'
class ArPlane {
  final int id;
  final String kind;
  final List<double> center;
  final List<double> normal;

  /// 테두리 꼭짓점 xyz를 이어 붙인 배열
  final Float32List polygon;

  const ArPlane({
    required this.id,
    required this.kind,
    required this.center,
    required this.normal,
    required this.polygon,
  });

  int get vertexCount => polygon.length ~/ 3;

  /// 수평면이면 XZ 넓이(㎡)
  double get horizontalArea {
    var a = 0.0;
    final n = vertexCount;
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n;
      a +=
          polygon[i * 3] * polygon[j * 3 + 2] -
          polygon[j * 3] * polygon[i * 3 + 2];
    }
    return a.abs() / 2;
  }

  factory ArPlane.fromMap(Map<dynamic, dynamic> m) {
    final poly = m['polygon'];
    return ArPlane(
      id: (m['id'] as num).toInt(),
      kind: (m['kind'] as String?) ?? 'other',
      center: (m['center'] as List).map((e) => (e as num).toDouble()).toList(),
      normal: (m['normal'] as List).map((e) => (e as num).toDouble()).toList(),
      polygon:
          poly is Float32List
              ? poly
              : Float32List.fromList(
                (poly as List).map((e) => (e as num).toDouble()).toList(),
              ),
    );
  }
}

/// 방 윤곽: XZ 평면의 회전된 직사각형.
/// u = (cos angle, sin angle), v = (−sin angle, cos angle) — [x, z] 순서.
class RoomOutline {
  final List<double> center;
  final double angle;
  final double halfU;
  final double halfV;

  /// 네 변 중 벽이 인식된 변 수(0~4)
  final int wallSides;

  const RoomOutline({
    required this.center,
    required this.angle,
    required this.halfU,
    required this.halfV,
    required this.wallSides,
  });

  double get width => halfU * 2;
  double get depth => halfV * 2;
  double get area => width * depth;
  List<double> get u => [math.cos(angle), math.sin(angle)];
  List<double> get v => [-math.sin(angle), math.cos(angle)];

  /// 방 좌표(s: u축, t: v축) → 월드 [x, z]
  List<double> toWorld(double s, double t) => [
    center[0] + u[0] * s + v[0] * t,
    center[1] + u[1] * s + v[1] * t,
  ];

  /// 월드 [x, z] → 방 좌표 [s, t]
  List<double> toLocal(List<double> xz) {
    final dx = xz[0] - center[0];
    final dz = xz[1] - center[1];
    return [dx * u[0] + dz * u[1], dx * v[0] + dz * v[1]];
  }

  List<List<double>> corners() => [
    toWorld(-halfU, -halfV),
    toWorld(halfU, -halfV),
    toWorld(halfU, halfV),
    toWorld(-halfU, halfV),
  ];
}

/// 벽 평면 → 위에서 본 선분 [[x,z],[x,z]] (법선에 수직인 방향으로 꼭짓점의 양 끝).
List<List<List<double>>> wallSegmentsOf(List<ArPlane> planes) {
  final out = <List<List<double>>>[];
  for (final p in planes) {
    if (p.kind != 'wall' || p.vertexCount < 2 || !isTallWallPlane(p, minHeight: 1.0)) continue;
    final nx = p.normal[0], nz = p.normal[2];
    final len = math.sqrt(nx * nx + nz * nz);
    if (len < 1e-6) continue;
    final tx = -nz / len, tz = nx / len; // 벽 따라가는 방향
    final cx = p.center[0], cz = p.center[2];
    var lo = double.infinity, hi = -double.infinity;
    for (var i = 0; i < p.vertexCount; i++) {
      final s = (p.polygon[i * 3] - cx) * tx + (p.polygon[i * 3 + 2] - cz) * tz;
      lo = math.min(lo, s);
      hi = math.max(hi, s);
    }
    if (hi - lo < 0.5) continue;
    out.add([
      [cx + tx * lo, cz + tz * lo],
      [cx + tx * hi, cz + tz * hi],
    ]);
  }
  return out;
}

/// 세로 평면이 벽만큼 키가 큰지(가구 앞면·서랍장 제외)
bool isTallWallPlane(ArPlane p, {double minHeight = 0.8}) {
  var lo = double.infinity, hi = -double.infinity;
  for (var i = 0; i < p.vertexCount; i++) {
    final y = p.polygon[i * 3 + 1];
    if (y < lo) lo = y;
    if (y > hi) hi = y;
  }
  return hi - lo >= minHeight;
}

/// 공간 인식: ARCore 평면 + 깊이 점 → 바닥 높이와 방 윤곽.
/// 설계: docs/superpowers/specs/2026-09-28-guided-room-capture-design.md
class RoomModel {
  RoomModel({this.cell = 0.1, this.maxVoxels = 60000});

  final double cell;
  final int maxVoxels;

  static const double _minFloorArea = 0.3;
  static const double _floorBand = 0.08;
  // 벽 판정(높이 기둥): 10cm 기둥에서 본 표면이 이 높이까지 올라가고, 이만큼 위아래로 이어져야 벽.
  // 의자·책상·장난감 선반(대부분 1m 이하)은 빠진다. 천장(2.3m 위)은 셈하지 않는다.
  static const double _wallTopMin = 1.5;
  static const double _wallSpanMin = 0.8;
  static const double _ceilingFrom = 2.3;
  static const int _minWallCellsForExtent = 30;
  static const double _sideBand = 0.25;
  static const int _minCellsPerSide = 8;

  List<ArPlane> _planes = const [];
  final Map<int, List<double>> _voxels = {};
  RoomOutline? _outline;
  bool _dirty = true;

  List<ArPlane> get planes => _planes;

  void updatePlanes(List<ArPlane> planes) {
    _planes = planes;
    _dirty = true;
    _cellsDirty = true;
  }

  bool _cellsDirty = true;
  List<List<double>> _floorCells = const [];
  List<List<double>> _wallCellsCache = const [];

  /// 청사진·바둑판의 방 방향(라디안). 벽 평면 → 벽 기둥 분포 → 0 순.
  double get displayAngle => manualAngle ?? outline?.angle ?? _angleFromPlanes() ?? 0.0;

  /// 깊이로 본 바닥 칸 중심 [x, z] — 방 방향 10cm 바둑판 칸 가운데(월드 좌표). 비출수록 채워진다. 바닥 전엔 빈 목록.
  List<List<double>> get floorCellsXZ {
    _refreshCells();
    return _floorCells;
  }

  /// 벽 기둥 칸 중심 [x, z] — 방 방향 바둑판(월드 좌표). 실제 벽 라인을 따라 찍히고 가구는 빠진다.
  List<List<double>> get wallCellsXZ {
    _refreshCells();
    return _wallCellsCache;
  }

  void _refreshCells() {
    if (!_cellsDirty) return;
    _cellsDirty = false;
    final fy = floorY;
    if (fy == null) {
      _floorCells = const [];
      _wallCellsCache = const [];
      return;
    }
    final a = displayAngle;
    final ca = math.cos(a), sa = math.sin(a);
    final floorKeys = <(int, int)>{};
    final out = <List<double>>[];
    for (final p in _voxels.values) {
      if ((p[1] - fy).abs() > _floorBand) continue;
      final k = (
        ((p[0] * ca + p[2] * sa) / cell).floor(),
        ((-p[0] * sa + p[2] * ca) / cell).floor(),
      );
      if (!floorKeys.add(k)) continue;
      out.add(_gridCenterWorld(k.$1, k.$2, ca, sa));
    }
    _floorCells = out;
    // 얇은 벽선: 깊이 오차로 두껍게 찍힌 벽 칸 중 방 안쪽(본 바닥과 맞닿은) 한 줄만 남긴다
    final walls = _tallColumnKeys(a);
    bool touchesFloor((int, int) k) {
      for (var dx = -1; dx <= 1; dx++) {
        for (var dz = -1; dz <= 1; dz++) {
          if (floorKeys.contains((k.$1 + dx, k.$2 + dz))) return true;
        }
      }
      return false;
    }
    _wallCellsCache = [
      for (final k in walls)
        if (floorKeys.isEmpty || touchesFloor(k)) _gridCenterWorld(k.$1, k.$2, ca, sa),
    ];
  }

  /// 방 방향 바둑판 칸 (is, it) 가운데의 월드 [x, z]
  List<double> _gridCenterWorld(int is_, int it, double ca, double sa) {
    final s = (is_ + 0.5) * cell, t = (it + 0.5) * cell;
    return [s * ca - t * sa, s * sa + t * ca];
  }

  /// 높이 기둥 규칙으로 벽인 칸들(방향 [angle] 바둑판, 월드 [x, z] 칸 가운데)
  List<List<double>> _tallColumns(double angle) {
    final ca = math.cos(angle), sa = math.sin(angle);
    return [for (final k in _tallColumnKeys(angle)) _gridCenterWorld(k.$1, k.$2, ca, sa)];
  }

  /// 높이 기둥 규칙으로 벽인 칸의 바둑판 번호 (s, t)
  Set<(int, int)> _tallColumnKeys(double angle) {
    final fy = floorY;
    if (fy == null) return const {};
    final ca = math.cos(angle), sa = math.sin(angle);
    final lo = <(int, int), double>{}, hi = <(int, int), double>{};
    for (final p in _voxels.values) {
      final h = p[1] - fy;
      if (h < -0.1 || h > _ceilingFrom) continue;
      final k = (
        ((p[0] * ca + p[2] * sa) / cell).floor(),
        ((-p[0] * sa + p[2] * ca) / cell).floor(),
      );
      lo[k] = math.min(lo[k] ?? h, h);
      hi[k] = math.max(hi[k] ?? h, h);
    }
    return {
      for (final k in hi.keys)
        if (hi[k]! >= _wallTopMin && hi[k]! - lo[k]! >= _wallSpanMin) k,
    };
  }

  /// 깊이 샘플(커버리지 격자)을 10cm 칸으로 모은다.
  void addDepthPoints(CoverageFrame f) {
    for (var i = 0; i < f.length; i++) {
      if (_voxels.length >= maxVoxels) break;
      final p = f.pointAt(i);
      if (p == null) continue;
      _voxels.putIfAbsent(_key(p[0], p[1], p[2]), () => p);
    }
    _dirty = true;
    _cellsDirty = true;
  }

  /// 위를 향한 수평면 중 넓이 0.3㎡ 이상에서 가장 낮은 것(탁자보다 바닥이 낮다).
  double? get floorY {
    double? best;
    for (final p in _planes) {
      if (p.kind != 'floor' || p.horizontalArea < _minFloorArea) continue;
      final y = p.center[1];
      if (best == null || y < best) best = y;
    }
    return best;
  }

  /// 벽 칸(높이 기둥 규칙, 월드 축 바둑판) — 방 방향·크기 추정용
  List<List<double>> get _wallCells => _tallColumns(0);

  int get wallCellCount => _wallCells.length;

  RoomOutline? get outline {
    if (_dirty) {
      _outline = _manualCorners.length >= 3 ? _outlineFromCorners() : _computeOutline();
      _dirty = false;
    }
    return _outline;
  }

  /// 바닥 인식 + (모서리 3개 이상 찍음 | 넓이 2㎡ 이상 + 벽 2변 이상)
  bool get ready {
    final o = outline;
    if (floorY == null || o == null) return false;
    if (_manualCorners.length >= 3) return true;
    return o.area >= 2 && o.wallSides >= 2;
  }

  // ───── 사용자가 찍은 모서리(바닥 위 XZ, 시계 방향 또는 반시계) ─────
  final List<List<double>> _manualCorners = [];
  List<List<double>> get manualCorners => List.unmodifiable(_manualCorners);
  bool get hasManualRoom => _manualCorners.length >= 3;

  /// 모서리 하나 추가. 바로 앞 모서리와 30cm 안이면 무시(겹침 방지). 추가됐으면 true.
  bool addCorner(List<double> xz) {
    if (_manualCorners.isNotEmpty) {
      final l = _manualCorners.last;
      if (math.sqrt(math.pow(l[0] - xz[0], 2) + math.pow(l[1] - xz[1], 2)) < 0.3) return false;
    }
    _manualCorners.add([xz[0], xz[1]]);
    _dirty = true;
    _cellsDirty = true;
    return true;
  }

  void removeLastCorner() {
    if (_manualCorners.isEmpty) return;
    _manualCorners.removeLast();
    _dirty = true;
    _cellsDirty = true;
  }

  void clearCorners() {
    _manualCorners.clear();
    _dirty = true;
    _cellsDirty = true;
  }

  /// 찍은 모서리를 이은 벽 선분 [x0, z0, x1, z1] (3개 이상이면 닫힌 다각형)
  List<List<double>> get manualWalls {
    final c = _manualCorners;
    if (c.length < 2) return const [];
    final n = c.length >= 3 ? c.length : 1;
    return [
      for (var i = 0; i < n; i++) [c[i][0], c[i][1], c[(i + 1) % c.length][0], c[(i + 1) % c.length][1]],
    ];
  }

  /// 찍은 모서리의 첫 변 방향(방 방향으로 씀)
  double? get manualAngle {
    final c = _manualCorners;
    if (c.length < 2) return null;
    return math.atan2(c[1][1] - c[0][1], c[1][0] - c[0][0]);
  }

  /// 모서리 다각형을 첫 변 방향의 직사각형으로 감싼 윤곽(넓이·크기 표시용)
  RoomOutline _outlineFromCorners() {
    final a = manualAngle ?? 0;
    final u = [math.cos(a), math.sin(a)], v = [-math.sin(a), math.cos(a)];
    var u0 = double.infinity, u1 = -double.infinity, v0 = double.infinity, v1 = -double.infinity;
    for (final c in _manualCorners) {
      final s = c[0] * u[0] + c[1] * u[1], t = c[0] * v[0] + c[1] * v[1];
      u0 = math.min(u0, s);
      u1 = math.max(u1, s);
      v0 = math.min(v0, t);
      v1 = math.max(v1, t);
    }
    final mu = (u0 + u1) / 2, mv = (v0 + v1) / 2;
    return RoomOutline(
      center: [u[0] * mu + v[0] * mv, u[1] * mu + v[1] * mv],
      angle: a,
      halfU: math.max((u1 - u0) / 2, 0.05),
      halfV: math.max((v1 - v0) / 2, 0.05),
      wallSides: _manualCorners.length,
    );
  }

  /// 뷰어 걷기 충돌용 room.json (ARCore 좌표, 미터). 바닥을 못 찾았으면 null.
  /// walls: 인식된 벽 선분 + 방 윤곽 네 변(벽이 일부만 잡혀도 방 밖으로 못 나가게).
  Map<String, dynamic>? toRoomJson(int segment) {
    final fy = floorY;
    if (fy == null) return null;
    // 사용자가 모서리를 찍었으면 그 벽만(가장 정확). 아니면 인식된 벽 + 윤곽
    final walls = <List<double>>[
      if (hasManualRoom)
        ...manualWalls
      else
        for (final s in wallSegmentsOf(_planes)) [s[0][0], s[0][1], s[1][0], s[1][1]],
    ];
    // 충돌용 선분 목록은 유지하고, PIP에서 관측 벽과 보완 윤곽을 구분한다.
    final wallSources = List<String>.filled(
      walls.length,
      hasManualRoom ? 'manual' : 'ar',
      growable: true,
    );
    final o = outline;
    if (!hasManualRoom && o != null && o.wallSides >= 3) {
      final c = o.corners();
      for (var i = 0; i < 4; i++) {
        final a = c[i], b = c[(i + 1) % 4];
        walls.add([a[0], a[1], b[0], b[1]]);
        wallSources.add('outline');
      }
    }
    return {
      'version': 1,
      'source': 'arcore',
      'units': 'meters',
      'segment': segment,
      'floor_y': fy,
      'walls': walls,
      'wall_sources': wallSources,
    };
  }

  RoomOutline? _computeOutline() {
    final fy = floorY;
    if (fy == null) return null;
    final walls = _wallCells;
    final angle = _angleFromPlanes() ?? _angleFromPoints(walls) ?? 0.0;
    final u = [math.cos(angle), math.sin(angle)];
    final v = [-math.sin(angle), math.cos(angle)];

    List<List<double>> source;
    double loP;
    double hiP;
    if (walls.length >= _minWallCellsForExtent) {
      source = walls;
      loP = 0.02;
      hiP = 0.98;
    } else {
      source = [
        for (final p in _planes)
          if (p.kind == 'floor' && p.horizontalArea >= _minFloorArea)
            for (var i = 0; i < p.vertexCount; i++)
              [p.polygon[i * 3], p.polygon[i * 3 + 2]],
      ];
      loP = 0;
      hiP = 1;
    }
    if (source.isEmpty) return null;
    final us = source.map((q) => q[0] * u[0] + q[1] * u[1]).toList()..sort();
    final vs = source.map((q) => q[0] * v[0] + q[1] * v[1]).toList()..sort();
    double pick(List<double> s, double p) =>
        s[(p * (s.length - 1)).round().clamp(0, s.length - 1)];
    final u0 = pick(us, loP), u1 = pick(us, hiP);
    final v0 = pick(vs, loP), v1 = pick(vs, hiP);
    final mu = (u0 + u1) / 2, mv = (v0 + v1) / 2;
    final center = [u[0] * mu + v[0] * mv, u[1] * mu + v[1] * mv];
    final halfU = math.max((u1 - u0) / 2, 0.05);
    final halfV = math.max((v1 - v0) / 2, 0.05);

    var sides = 0;
    if (walls.isNotEmpty) {
      final counts = [0, 0, 0, 0];
      for (final q in walls) {
        final s = q[0] * u[0] + q[1] * u[1] - mu;
        final t = q[0] * v[0] + q[1] * v[1] - mv;
        if ((s + halfU).abs() < _sideBand) counts[0]++;
        if ((s - halfU).abs() < _sideBand) counts[1]++;
        if ((t + halfV).abs() < _sideBand) counts[2]++;
        if ((t - halfV).abs() < _sideBand) counts[3]++;
      }
      sides = counts.where((c) => c >= _minCellsPerSide).length;
    }
    return RoomOutline(
      center: center,
      angle: angle,
      halfU: halfU,
      halfV: halfV,
      wallSides: sides,
    );
  }

  /// 수직 평면 법선 각도 ×4의 원형 평균 ÷4 (직각 방: 네 벽이 같은 값을 낸다).
  double? _angleFromPlanes() {
    var sx = 0.0, sy = 0.0;
    var n = 0;
    for (final p in _planes) {
      if (p.kind != 'wall' || !isTallWallPlane(p)) continue;
      final nx = p.normal[0], nz = p.normal[2];
      if (nx * nx + nz * nz < 1e-6) continue;
      final a = math.atan2(nz, nx) * 4;
      sx += math.cos(a);
      sy += math.sin(a);
      n++;
    }
    if (n == 0) return null;
    return math.atan2(sy, sx) / 4;
  }

  /// 벽 점 분포의 주축 방향
  double? _angleFromPoints(List<List<double>> pts) {
    if (pts.length < 10) return null;
    var mx = 0.0, mz = 0.0;
    for (final p in pts) {
      mx += p[0];
      mz += p[1];
    }
    mx /= pts.length;
    mz /= pts.length;
    var sxx = 0.0, szz = 0.0, sxz = 0.0;
    for (final p in pts) {
      final dx = p[0] - mx, dz = p[1] - mz;
      sxx += dx * dx;
      szz += dz * dz;
      sxz += dx * dz;
    }
    return 0.5 * math.atan2(2 * sxz, sxx - szz);
  }

  int _key(double x, double y, double z) {
    int q(double v) => (v / cell).floor() & 0x1FFFFF;
    return (q(x) << 42) | (q(y) << 21) | q(z);
  }
}

/// 네이티브 'planes' 이벤트(약 2Hz): 지금 추적 중인 평면 전체.
class ArPlaneSet {
  final List<ArPlane> planes;
  final int timestampNs;
  final int segment;

  const ArPlaneSet(this.planes, this.timestampNs, this.segment);

  ArPlaneSet withSegment(int value) => ArPlaneSet(planes, timestampNs, value);

  factory ArPlaneSet.fromMap(Map<dynamic, dynamic> m) => ArPlaneSet(
    [
      for (final p in (m['planes'] as List? ?? const []))
        ArPlane.fromMap(p as Map),
    ],
    (m['timestampNs'] as num?)?.toInt() ?? 0,
    (m['segment'] as num?)?.toInt() ?? 0,
  );
}
