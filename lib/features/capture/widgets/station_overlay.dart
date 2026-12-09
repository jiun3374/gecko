import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../services/ar_capture/projection.dart';
import '../../../services/ar_capture/station_plan.dart';

/// 촬영 단계: 둘레 자리를 바닥 원으로 그린다. 다음 자리는 크고 밝게, 끝난 자리는 체크, 건너뛴 자리는 회색.
/// 자리 안에 있으면 안쪽 5방향 부채꼴과 찍은 방향을 바닥에 그린다.
class StationOverlay extends StatelessWidget {
  const StationOverlay({
    super.key,
    required this.plan,
    required this.status,
    required this.floorY,
    required this.viewProj,
  });

  final StationPlan plan;
  final StationStatus? status;
  final double floorY;
  final Float32List? viewProj;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(
          key: const ValueKey('station-overlay'),
          size: Size.infinite,
          painter: _StationPainter(plan, status, floorY, viewProj),
        ),
      );
}

class _StationPainter extends CustomPainter {
  _StationPainter(this.plan, this.status, this.floorY, this.viewProj);

  final StationPlan plan;
  final StationStatus? status;
  final double floorY;
  final Float32List? viewProj;

  Path? _ring(Size size, List<double> c, double r, Float32List vp) {
    final path = Path();
    for (var i = 0; i <= 36; i++) {
      final a = i / 36 * 2 * math.pi;
      final s = projectToScreen([c[0] + r * math.cos(a), floorY, c[1] + r * math.sin(a)], vp, size);
      if (s == null) return null;
      i == 0 ? path.moveTo(s.dx, s.dy) : path.lineTo(s.dx, s.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final vp = viewProj;
    if (vp == null) return;
    final st = status;
    final currentId = st?.station.id;
    for (final s in plan.stations) {
      final done = plan.isComplete(s.id);
      final skipped = plan.isSkipped(s.id);
      final isCurrent = s.id == currentId;
      final color = skipped
          ? GeckoColors.glassTextMuted
          : done
              ? GeckoColors.success
              : isCurrent
                  ? GeckoColors.secondaryLight
                  : GeckoColors.glassText;
      final r = isCurrent && !done ? StationPlan.radius * 0.55 : 0.3;
      final ring = _ring(size, s.position, r, vp);
      if (ring == null) continue;
      canvas.drawPath(ring, Paint()..color = color.withValues(alpha: isCurrent ? 0.28 : 0.14));
      canvas.drawPath(
          ring,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isCurrent ? 3 : 2
            ..color = color.withValues(alpha: 0.9));
      final center = projectToScreen([s.position[0], floorY, s.position[1]], vp, size);
      if (center == null) continue;
      final label = done ? '✓' : '${s.id + 1}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(color: color, fontSize: isCurrent ? 16 : 13, fontWeight: FontWeight.w800),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));

      // 자리 안: 5방향 부채꼴(찍은 방향은 초록, 다음 목표는 파랑)
      if (isCurrent && st != null && st.inPlace) {
        for (var k = 0; k < StationPlan.directions; k++) {
          final a = s.direction(k);
          final tip = projectToScreen(
              [s.position[0] + 1.2 * math.cos(a), floorY, s.position[1] + 1.2 * math.sin(a)], vp, size);
          if (tip == null) continue;
          final isTarget = st.target?.dir == k;
          final doneHigh = plan.isSlotDone(s.id, k, 1), doneLow = plan.isSlotDone(s.id, k, 0);
          final c = isTarget
              ? GeckoColors.secondaryLight
              : (doneHigh && doneLow)
                  ? GeckoColors.success
                  : GeckoColors.glassText.withValues(alpha: 0.5);
          canvas.drawLine(center, tip, Paint()..color = c..strokeWidth = isTarget ? 4 : 2);
          canvas.drawCircle(tip, isTarget ? 7 : 5, Paint()..color = c);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_StationPainter old) => true;
}
