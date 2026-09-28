import 'dart:math' as math;

import 'ar_pose_event.dart';
import 'room_model.dart';

/// 촬영 표적 하나: 바닥의 한 지점(XZ)에서 정해진 방향으로 1장.
/// 방향 규약(뷰어 scene_math와 동일): yaw 0 = −z를 봄,
/// 전방 = (−sin yaw·cos pitch, sin pitch, −cos yaw·cos pitch).
class CaptureTarget {
  final int id;
  final int station;
  final List<double> position; // [x, z]
  final double yaw;
  final double pitch;
  final String group; // 'perimeter' | 'center'

  const CaptureTarget({
    required this.id,
    required this.station,
    required this.position,
    required this.yaw,
    required this.pitch,
    required this.group,
  });

  List<double> get forwardXZ => [-math.sin(yaw), -math.cos(yaw)];

  List<double> get forward => [
        -math.sin(yaw) * math.cos(pitch),
        math.sin(pitch),
        -math.cos(yaw) * math.cos(pitch),
      ];
}

/// 방 윤곽 → 촬영 계획.
/// 벽에서 [inset] 안쪽 사각형 경로를 [spacing] 간격 지점으로 나누고, 지점마다 맞은편 벽을 향해
/// [pitchesDeg] 각도로 1장씩. 방 중앙에서 바깥을 보는 [centerViews]장을 더한다.
/// 설계: docs/superpowers/specs/2026-09-28-guided-room-capture-design.md
class CapturePlan {
  final RoomOutline room;
  final List<CaptureTarget> targets;

  const CapturePlan(this.room, this.targets);

  static CapturePlan build(
    RoomOutline room, {
    double inset = 0.8,
    double spacing = 0.4,
    List<double> pitchesDeg = const [-15, 15],
    int centerViews = 6,
    List<double>? start,
  }) {
    final a = math.max(room.halfU - inset, 0.25);
    final b = math.max(room.halfV - inset, 0.25);
    final perimeter = 4 * (a + b);
    final n = math.max(4, (perimeter / spacing).round());
    final step = perimeter / n;

    // 반시계 경로: (−a,−b) → (a,−b) → (a,b) → (−a,b)
    // 변마다 안쪽 방향(방 좌표): 0: +v, 1: −u, 2: −v, 3: +u
    List<double> pointAt(double d) {
      d %= perimeter;
      if (d < 2 * a) return [-a + d, -b, 0];
      d -= 2 * a;
      if (d < 2 * b) return [a, -b + d, 1];
      d -= 2 * b;
      if (d < 2 * a) return [a - d, b, 2];
      d -= 2 * a;
      return [-a, b - d, 3];
    }

    var offset = 0.0;
    if (start != null) {
      final l = room.toLocal(start);
      var best = double.infinity;
      for (var i = 0; i < n; i++) {
        final p = pointAt(i * step);
        final dd = math.pow(p[0] - l[0], 2) + math.pow(p[1] - l[1], 2);
        if (dd < best) {
          best = dd.toDouble();
          offset = i * step;
        }
      }
    }

    final u = room.u;
    final v = room.v;
    List<double> inwardWorld(int side) {
      switch (side) {
        case 0:
          return v;
        case 1:
          return [-u[0], -u[1]];
        case 2:
          return [-v[0], -v[1]];
        default:
          return u;
      }
    }

    double yawOf(List<double> dirXZ) => math.atan2(-dirXZ[0], -dirXZ[1]);

    final targets = <CaptureTarget>[];
    for (var i = 0; i < n; i++) {
      final p = pointAt(offset + i * step);
      final pos = room.toWorld(p[0], p[1]);
      final yaw = yawOf(inwardWorld(p[2].toInt()));
      for (final deg in pitchesDeg) {
        targets.add(CaptureTarget(
          id: targets.length,
          station: i,
          position: pos,
          yaw: yaw,
          pitch: deg * math.pi / 180,
          group: 'perimeter',
        ));
      }
    }
    for (var k = 0; k < centerViews; k++) {
      final yaw = room.angle + 2 * math.pi * k / centerViews;
      targets.add(CaptureTarget(
        id: targets.length,
        station: n,
        position: [room.center[0], room.center[1]],
        yaw: yaw,
        pitch: 0,
        group: 'center',
      ));
    }
    return CapturePlan(room, targets);
  }
}

enum GuideState { moveTo, aim, hold, done }

class GuideStatus {
  final GuideState state;
  final CaptureTarget? target;
  final double distance;
  final double angleErrorDeg;

  const GuideStatus(this.state, this.target, this.distance, this.angleErrorDeg);
}

/// 계획 촬영 안내: 현재 표적까지 이동 → 방향 맞추기 → 유지(셔터).
class PlanGuide {
  PlanGuide(this.plan, {this.moveRadius = 0.35, this.aimToleranceDeg = 7});

  final CapturePlan plan;
  final double moveRadius;
  final double aimToleranceDeg;
  final Set<int> _done = {};

  int get doneCount => _done.length;
  int get total => plan.targets.length;
  bool isDone(int id) => _done.contains(id);

  CaptureTarget? get current {
    for (final t in plan.targets) {
      if (!_done.contains(t.id)) return t;
    }
    return null;
  }

  void markDone(int id) => _done.add(id);

  /// 현재 표적을 찍지 않고 넘긴다.
  void skip() {
    final c = current;
    if (c != null) _done.add(c.id);
  }

  GuideStatus evaluate(ArPoseEvent e) {
    final t = current;
    if (t == null) return const GuideStatus(GuideState.done, null, 0, 0);
    final d = math.sqrt(math.pow(e.position[0] - t.position[0], 2) +
        math.pow(e.position[2] - t.position[1], 2));
    final f = _cameraForward(e.rotation);
    final g = t.forward;
    final cosA = (f[0] * g[0] + f[1] * g[1] + f[2] * g[2]).clamp(-1.0, 1.0);
    final err = math.acos(cosA) * 180 / math.pi;
    if (d > moveRadius) return GuideStatus(GuideState.moveTo, t, d, err);
    if (err > aimToleranceDeg) return GuideStatus(GuideState.aim, t, d, err);
    return GuideStatus(GuideState.hold, t, d, err);
  }

  /// GL 카메라 전방(−z)을 쿼터니언 [x,y,z,w]로 돌린 월드 방향.
  static List<double> _cameraForward(List<double> q) {
    final x = q[0], y = q[1], z = q[2], w = q[3];
    return [
      -(2 * (x * z + y * w)),
      -(2 * (y * z - x * w)),
      -(1 - 2 * (x * x + y * y)),
    ];
  }
}
