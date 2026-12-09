// lib/features/capture/widgets/trajectory_minimap.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../services/ar_capture/room_model.dart';

/// 위에서 내려다본 실시간 청사진(XZ 평면).
/// 파란 칸=깊이로 본 바닥(비출수록 채워짐), 흰 칸=실제 벽 라인, 굵은 선=ARCore가 잡은 벽 평면,
/// 점=샷, 삼각형=현재 위치·방향, 링=시작점. (방을 네모로 가정해 그리지 않는다)
class TrajectoryMinimap extends StatelessWidget {
  const TrajectoryMinimap({
    super.key,
    required this.shots,
    this.current,
    this.heading,
    this.size = 136,
    this.planes = const [],
    this.floorCells = const [],
    this.wallCells = const [],
    this.angle = 0,
    this.corners = const [],
    this.stations = const [],
    this.stationStates = const [],
  });

  final List<List<double>> shots;
  final List<double>? current;
  final List<double>? heading;
  final double size;

  final List<List<double>> floorCells;
  final List<List<double>> wallCells;

  /// 방 방향(라디안). 이만큼 돌려 그려 벽이 화면과 나란하게(실제 평면도처럼) 보인다.
  final double angle;

  /// 사용자가 찍은 모서리 [x, z] — 이어서 벽으로 그린다
  final List<List<double>> corners;

  /// 둘레 자리 [x, z] 와 상태(0 미완, 1 완료, 2 건너뜀, 3 현재)
  final List<List<double>> stations;
  final List<int> stationStates;

  /// ARCore 평면(바닥·벽) — 바닥은 채우고 벽은 선으로
  final List<ArPlane> planes;

  /// 바닥 평면 → XZ 다각형
  static List<List<List<double>>> floorPolygons(List<ArPlane> planes) => [
        for (final p in planes)
          if (p.kind == 'floor' && p.vertexCount >= 3)
            [for (var i = 0; i < p.vertexCount; i++) [p.polygon[i * 3], p.polygon[i * 3 + 2]]],
      ];

  /// 벽 평면 → 위에서 본 선분 [[x,z],[x,z]]
  static List<List<List<double>>> wallSegments(List<ArPlane> planes) => wallSegmentsOf(planes);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: GeckoColors.darkBackground.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
        border: Border.all(color: GeckoColors.glassBorderStrong),
      ),
      child: CustomPaint(
        painter: _MinimapPainter(shots, current, heading, floorCells, wallCells,
            floorPolygons(planes), wallSegments(planes), angle, corners, stations, stationStates),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter(List<List<double>> shots, List<double>? current, List<double>? heading,
      List<List<double>> floorCells, List<List<double>> wallCells,
      List<List<List<double>>> floors, List<List<List<double>>> walls, this.angle,
      List<List<double>> corners, List<List<double>> stations, this.stationStates)
      : shots = _rot(shots, angle),
        corners = _rot(corners, angle),
        stations = _rot(stations, angle),
        current = current == null ? null : _r(current, angle),
        heading = heading == null ? null : _r(heading, angle),
        floorCells = _rot(floorCells, angle),
        wallCells = _rot(wallCells, angle),
        floors = [for (final f in floors) _rot(f, angle)],
        walls = [for (final w in walls) _rot(w, angle)],
        _srcFloorCells = floorCells,
        _srcWallCells = wallCells;

  final double angle;
  final List<List<double>> corners;
  final List<List<double>> stations;
  final List<int> stationStates;
  final List<List<double>> _srcFloorCells;
  final List<List<double>> _srcWallCells;

  /// 월드 [x, z] → 방 좌표 [s, t]
  static List<double> _r(List<double> p, double a) {
    final c = math.cos(a), s = math.sin(a);
    return [p[0] * c + p[1] * s, -p[0] * s + p[1] * c];
  }

  static List<List<double>> _rot(List<List<double>> pts, double a) =>
      a == 0 ? pts : [for (final p in pts) _r(p, a)];

  final List<List<double>> shots;
  final List<double>? current;
  final List<double>? heading;
  final List<List<double>> floorCells;
  final List<List<double>> wallCells;
  final List<List<List<double>>> floors;
  final List<List<List<double>>> walls;

  static const double _minExtentM = 2.0;
  static const double _pad = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [
      ...shots,
      if (current != null) current!,
      ...floorCells,
      ...wallCells,
      ...corners,
      ...stations,
      for (final f in floors) ...f,
      for (final w in walls) ...w,
    ];
    if (pts.isEmpty) return;
    var minX = pts.first[0], maxX = pts.first[0];
    var minZ = pts.first[1], maxZ = pts.first[1];
    for (final p in pts) {
      minX = math.min(minX, p[0]);
      maxX = math.max(maxX, p[0]);
      minZ = math.min(minZ, p[1]);
      maxZ = math.max(maxZ, p[1]);
    }
    final extent = math.max(_minExtentM, math.max(maxX - minX, maxZ - minZ));
    final cx = (minX + maxX) / 2;
    final cz = (minZ + maxZ) / 2;
    final scale = (size.width - _pad * 2) / extent;
    Offset map(List<double> p) => Offset(
          size.width / 2 + (p[0] - cx) * scale,
          size.height / 2 + (p[1] - cz) * scale,
        );

    // 깊이로 본 바닥 칸(10cm) — 비출수록 채워진다
    final cellPx = math.max(1.5, 0.1 * scale + 0.6);
    final cellFill = Paint()..color = GeckoColors.secondary.withValues(alpha: 0.45);
    for (final c in floorCells) {
      canvas.drawRect(Rect.fromCenter(center: map(c), width: cellPx, height: cellPx), cellFill);
    }

    // ARCore 바닥 평면(채움)
    final floorFill = Paint()..color = GeckoColors.secondary.withValues(alpha: 0.22);
    for (final f in floors) {
      final path = Path()..moveTo(map(f[0]).dx, map(f[0]).dy);
      for (final q in f.skip(1)) {
        path.lineTo(map(q).dx, map(q).dy);
      }
      canvas.drawPath(path..close(), floorFill);
    }

    // 실제 벽 라인: 벽 높이대에서 본 칸(10cm)
    final wallCellPaint = Paint()..color = GeckoColors.glassText.withValues(alpha: 0.75);
    for (final c in wallCells) {
      canvas.drawRect(Rect.fromCenter(center: map(c), width: cellPx, height: cellPx), wallCellPaint);
    }

    // 사용자가 찍은 모서리 → 벽(초록 선·점)
    if (corners.isNotEmpty) {
      final cp = Paint()
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = GeckoColors.success;
      final n = corners.length;
      for (var i = 0; i < n; i++) {
        if (i == n - 1 && n < 3) break;
        canvas.drawLine(map(corners[i]), map(corners[(i + 1) % n]), cp);
      }
      for (final c in corners) {
        canvas.drawCircle(map(c), 3, Paint()..color = GeckoColors.success);
      }
    }

    // 둘레 자리(원): 미완 흰, 완료 초록, 건너뜀 회색, 현재 파랑(크게)
    for (var i = 0; i < stations.length; i++) {
      final state = i < stationStates.length ? stationStates[i] : 0;
      final c = switch (state) {
        1 => GeckoColors.success,
        2 => GeckoColors.glassTextMuted,
        3 => GeckoColors.secondaryLight,
        _ => GeckoColors.glassText,
      };
      canvas.drawCircle(map(stations[i]), state == 3 ? 5 : 3.5, Paint()..color = c);
    }

    // 인식된 벽(굵은 선)
    final wallPaint = Paint()
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = GeckoColors.glassText;
    for (final w in walls) {
      canvas.drawLine(map(w[0]), map(w[1]), wallPaint);
    }

    if (shots.isNotEmpty) {
      canvas.drawCircle(
        map(shots.first),
        6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = GeckoColors.success,
      );
    }
    final dot = Paint()..color = GeckoColors.glassText.withValues(alpha: 0.85);
    for (final s in shots) {
      canvas.drawCircle(map(s), 2.2, dot);
    }

    final c = current;
    final h = heading;
    if (c != null) {
      final o = map(c);
      final dir = (h == null) ? const Offset(0, -1) : Offset(h[0], h[1]);
      final side = Offset(-dir.dy, dir.dx);
      final path = Path()
        ..moveTo(o.dx + dir.dx * 8, o.dy + dir.dy * 8)
        ..lineTo(o.dx - dir.dx * 5 + side.dx * 5, o.dy - dir.dy * 5 + side.dy * 5)
        ..lineTo(o.dx - dir.dx * 5 - side.dx * 5, o.dy - dir.dy * 5 - side.dy * 5)
        ..close();
      canvas.drawPath(path, Paint()..color = GeckoColors.secondary);
    }
  }

  @override
  bool shouldRepaint(_MinimapPainter old) =>
      old.shots.length != shots.length ||
      !identical(old._srcFloorCells, _srcFloorCells) ||
      !identical(old._srcWallCells, _srcWallCells) ||
      old.angle != angle ||
      old.corners.length != corners.length ||
      old.stationStates.toString() != stationStates.toString() ||
      old.floors.length != floors.length ||
      old.walls.length != walls.length ||
      old.current != current ||
      old.heading != heading;
}
