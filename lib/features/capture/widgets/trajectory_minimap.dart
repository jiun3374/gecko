// lib/features/capture/widgets/trajectory_minimap.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';

/// 위에서 내려다본 촬영 궤적(XZ 평면). 점=샷, 삼각형=현재 위치·방향, 링=시작점.
class TrajectoryMinimap extends StatelessWidget {
  const TrajectoryMinimap({
    super.key,
    required this.shots,
    this.current,
    this.heading,
    this.size = 112,
    this.roomCorners,
    this.stations = const [],
    this.stationsDone = const [],
  });

  final List<List<double>> shots;
  final List<double>? current;
  final List<double>? heading;
  final double size;

  /// 방 윤곽 네 꼭짓점 [x, z] (공간 인식 후)
  final List<List<double>>? roomCorners;

  /// 촬영 계획 지점 [x, z]와 완료 여부
  final List<List<double>> stations;
  final List<bool> stationsDone;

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
        painter: _MinimapPainter(shots, current, heading, roomCorners, stations, stationsDone),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter(this.shots, this.current, this.heading, this.room, this.stations, this.done);

  final List<List<double>> shots;
  final List<double>? current;
  final List<double>? heading;
  final List<List<double>>? room;
  final List<List<double>> stations;
  final List<bool> done;

  static const double _minExtentM = 2.0;
  static const double _pad = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [...shots, if (current != null) current!, ...?room, ...stations];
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
            ..strokeWidth = 1.5
            ..color = GeckoColors.glassTextMuted);
    }
    for (var i = 0; i < stations.length; i++) {
      final isDone = i < done.length && done[i];
      canvas.drawCircle(
          map(stations[i]),
          isDone ? 2.4 : 1.8,
          Paint()
            ..color = isDone
                ? GeckoColors.success
                : GeckoColors.glassTextMuted.withValues(alpha: 0.6));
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
      old.done != done ||
      old.current != current ||
      old.heading != heading;
}
