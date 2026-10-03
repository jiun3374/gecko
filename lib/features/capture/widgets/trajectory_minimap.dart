// lib/features/capture/widgets/trajectory_minimap.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../services/ar_capture/room_model.dart';

/// 위에서 내려다본 실시간 청사진(XZ 평면).
/// 채운 면=인식된 바닥, 굵은 선=인식된 벽, 옅은 선=방 윤곽, 점=샷, 삼각형=현재 위치·방향, 링=시작점.
class TrajectoryMinimap extends StatelessWidget {
  const TrajectoryMinimap({
    super.key,
    required this.shots,
    this.current,
    this.heading,
    this.size = 136,
    this.roomCorners,
    this.planes = const [],
  });

  final List<List<double>> shots;
  final List<double>? current;
  final List<double>? heading;
  final double size;

  /// 방 윤곽 네 꼭짓점 [x, z] (공간 인식 후)
  final List<List<double>>? roomCorners;

  /// ARCore 평면(바닥·벽) — 바닥은 채우고 벽은 선으로
  final List<ArPlane> planes;

  /// 바닥 평면 → XZ 다각형
  static List<List<List<double>>> floorPolygons(List<ArPlane> planes) => [
        for (final p in planes)
          if (p.kind == 'floor' && p.vertexCount >= 3)
            [for (var i = 0; i < p.vertexCount; i++) [p.polygon[i * 3], p.polygon[i * 3 + 2]]],
      ];

  /// 벽 평면 → 위에서 본 선분 [[x,z],[x,z]] (법선에 수직인 방향으로 꼭짓점의 양 끝)
  static List<List<List<double>>> wallSegments(List<ArPlane> planes) {
    final out = <List<List<double>>>[];
    for (final p in planes) {
      if (p.kind != 'wall' || p.vertexCount < 2) continue;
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
      if (hi - lo < 0.05) continue;
      out.add([
        [cx + tx * lo, cz + tz * lo],
        [cx + tx * hi, cz + tz * hi],
      ]);
    }
    return out;
  }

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
        painter: _MinimapPainter(shots, current, heading, roomCorners,
            floorPolygons(planes), wallSegments(planes)),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter(this.shots, this.current, this.heading, this.room, this.floors, this.walls);

  final List<List<double>> shots;
  final List<double>? current;
  final List<double>? heading;
  final List<List<double>>? room;
  final List<List<List<double>>> floors;
  final List<List<List<double>>> walls;

  static const double _minExtentM = 2.0;
  static const double _pad = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [
      ...shots,
      if (current != null) current!,
      ...?room,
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

    // 인식된 바닥(채움) — 비출수록 넓어진다
    final floorFill = Paint()..color = GeckoColors.secondary.withValues(alpha: 0.28);
    for (final f in floors) {
      final path = Path()..moveTo(map(f[0]).dx, map(f[0]).dy);
      for (final q in f.skip(1)) {
        path.lineTo(map(q).dx, map(q).dy);
      }
      canvas.drawPath(path..close(), floorFill);
    }

    final r = room;
    if (r != null && r.length == 4) {
      final path = Path()..moveTo(map(r[0]).dx, map(r[0]).dy);
      for (final c in r.skip(1)) {
        path.lineTo(map(c).dx, map(c).dy);
      }
      path.close();
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = GeckoColors.glassTextMuted.withValues(alpha: 0.6));
    }

    // 인식된 벽(굵은 선)
    final wallPaint = Paint()
      ..strokeWidth = 3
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
      old.room != room ||
      old.floors.length != floors.length ||
      old.walls.length != walls.length ||
      old.current != current ||
      old.heading != heading;
}
