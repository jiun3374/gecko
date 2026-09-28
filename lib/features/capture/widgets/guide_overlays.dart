import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../services/ar_capture/capture_plan.dart';
import '../../../services/ar_capture/projection.dart';

/// 계획 촬영 단계: 다음 지점 바닥 원, 이후 지점 점, 표적 점과 가운데 조준 원.
class GuideOverlay extends StatelessWidget {
  const GuideOverlay({
    super.key,
    required this.plan,
    required this.status,
    required this.isDone,
    required this.viewProj,
    required this.floorY,
    required this.cameraY,
  });

  final CapturePlan plan;
  final GuideStatus? status;
  final bool Function(int id) isDone;
  final Float32List viewProj;
  final double floorY;
  final double cameraY;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(
          key: const ValueKey('guide-overlay'),
          size: Size.infinite,
          painter: _GuidePainter(this),
        ),
      );
}

class _GuidePainter extends CustomPainter {
  _GuidePainter(this.w);

  final GuideOverlay w;

  @override
  void paint(Canvas canvas, Size size) {
    final target = w.status?.target;
    final state = w.status?.state;

    // 이후 지점 3곳(옅은 점)
    final upcoming = <List<double>>[];
    var lastStation = -1;
    for (final t in w.plan.targets) {
      if (w.isDone(t.id) || t.station == target?.station || t.station == lastStation) continue;
      lastStation = t.station;
      upcoming.add(t.position);
      if (upcoming.length >= 3) break;
    }
    final faint = Paint()..color = GeckoColors.glassText.withValues(alpha: 0.35);
    for (final p in upcoming) {
      final s = projectToScreen([p[0], w.floorY, p[1]], w.viewProj, size);
      if (s != null) canvas.drawCircle(s, 6, faint);
    }
    if (target == null) return;

    // 다음 지점 바닥 원(반지름 0.3m)
    final ring = Path();
    var ok = true;
    for (var i = 0; i <= 32; i++) {
      final a = i / 32 * 2 * math.pi;
      final s = projectToScreen(
        [target.position[0] + 0.3 * math.cos(a), w.floorY, target.position[1] + 0.3 * math.sin(a)],
        w.viewProj,
        size,
      );
      if (s == null) {
        ok = false;
        break;
      }
      i == 0 ? ring.moveTo(s.dx, s.dy) : ring.lineTo(s.dx, s.dy);
    }
    final near = state == GuideState.aim || state == GuideState.hold;
    if (ok) {
      canvas.drawPath(
          ring,
          Paint()
            ..color = (near ? GeckoColors.success : GeckoColors.secondary).withValues(alpha: 0.35));
      canvas.drawPath(
          ring,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = near ? GeckoColors.success : GeckoColors.secondary);
    }

    final center = Offset(size.width / 2, size.height / 2);
    if (!near) return;

    // 표적 점: 지점에서 표적 방향 2m 앞
    final f = target.forward;
    final aimPoint = [
      target.position[0] + f[0] * 2,
      w.cameraY + f[1] * 2,
      target.position[1] + f[2] * 2,
    ];
    final s = projectToScreen(aimPoint, w.viewProj, size);
    final hold = state == GuideState.hold;
    final reticle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = hold ? GeckoColors.success : GeckoColors.glassText;
    canvas.drawCircle(center, 28, reticle);

    final onScreen = s != null &&
        s.dx >= 0 &&
        s.dy >= 0 &&
        s.dx <= size.width &&
        s.dy <= size.height;
    if (onScreen) {
      canvas.drawCircle(s, hold ? 12 : 10,
          Paint()..color = hold ? GeckoColors.success : GeckoColors.warning);
      if (!hold) {
        canvas.drawLine(
            center,
            s,
            Paint()
              ..color = GeckoColors.warning.withValues(alpha: 0.6)
              ..strokeWidth = 2);
      }
    } else {
      // 화면 밖: 가장자리 화살표. 카메라 뒤(null)면 아래쪽을 가리킨다.
      final dir = s == null ? const Offset(0, 1) : s - center;
      final len = dir.distance == 0 ? 1.0 : dir.distance;
      final unit = dir / len;
      final edge = center + unit * (math.min(size.width, size.height) / 2 - 36);
      final side = Offset(-unit.dy, unit.dx);
      final arrow = Path()
        ..moveTo(edge.dx + unit.dx * 18, edge.dy + unit.dy * 18)
        ..lineTo(edge.dx - unit.dx * 10 + side.dx * 12, edge.dy - unit.dy * 10 + side.dy * 12)
        ..lineTo(edge.dx - unit.dx * 10 - side.dx * 12, edge.dy - unit.dy * 10 - side.dy * 12)
        ..close();
      canvas.drawPath(arrow, Paint()..color = GeckoColors.warning);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => true;
}
