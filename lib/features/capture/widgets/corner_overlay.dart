import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../services/ar_capture/projection.dart';

/// 공간 인식 단계: 가운데 조준점 + 찍은 모서리(바닥 위 점·번호)와 이은 벽 선을 카메라 화면 위에 그린다.
class CornerOverlay extends StatelessWidget {
  const CornerOverlay({
    super.key,
    required this.corners,
    required this.floorY,
    required this.viewProj,
    required this.canAim,
  });

  /// 찍은 모서리 [x, z] (바닥 위)
  final List<List<double>> corners;
  final double floorY;
  final Float32List? viewProj;

  /// 바닥을 찾아 찍을 수 있는 상태인지(조준점 색)
  final bool canAim;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(
          key: const ValueKey('corner-overlay'),
          size: Size.infinite,
          painter: _CornerPainter(corners, floorY, viewProj, canAim),
        ),
      );
}

class _CornerPainter extends CustomPainter {
  _CornerPainter(this.corners, this.floorY, this.viewProj, this.canAim);

  final List<List<double>> corners;
  final double floorY;
  final Float32List? viewProj;
  final bool canAim;

  @override
  void paint(Canvas canvas, Size size) {
    final vp = viewProj;
    final pts = <Offset?>[];
    if (vp != null) {
      for (final c in corners) {
        pts.add(projectToScreen([c[0], floorY, c[1]], vp, size));
      }
      // 벽 선(찍은 순서대로, 3개 이상이면 닫음)
      final line = Paint()
        ..color = GeckoColors.success
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      final n = corners.length;
      for (var i = 0; i < n; i++) {
        if (i == n - 1 && n < 3) break;
        final a = pts[i], b = pts[(i + 1) % n];
        if (a != null && b != null) canvas.drawLine(a, b, line);
      }
      for (var i = 0; i < n; i++) {
        final p = pts[i];
        if (p == null) continue;
        canvas.drawCircle(p, 9, Paint()..color = GeckoColors.success);
        canvas.drawCircle(p, 9, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = GeckoColors.surface);
        final tp = TextPainter(
          text: TextSpan(
            text: '${i + 1}',
            style: const TextStyle(color: GeckoColors.surface, fontSize: 11, fontWeight: FontWeight.w800),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
      }
    }
    // 가운데 조준점: 모서리(벽·벽·바닥이 만나는 곳)를 여기에 맞춘다
    final center = Offset(size.width / 2, size.height / 2);
    final color = canAim ? GeckoColors.success : GeckoColors.glassTextMuted;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = color;
    canvas.drawCircle(center, 22, ring);
    canvas.drawCircle(center, 3, Paint()..color = color);
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      canvas.drawLine(center + d * 26, center + d * 36, ring);
    }
  }

  @override
  bool shouldRepaint(_CornerPainter old) => true;
}
