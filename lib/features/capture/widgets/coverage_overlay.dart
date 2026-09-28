import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../services/ar_capture/coverage_event.dart';

/// 카메라 화면 위 커버리지 칠하기: 빨강 = 안 찍힘, 노랑 = 1장, 투명 = 다각도 2장 이상.
/// 깊이 격자면 칸(사각형), 특징점이면 점으로 그린다.
class CoverageOverlay extends StatelessWidget {
  const CoverageOverlay({super.key, required this.frame, required this.levels});

  final CoverageFrame frame;
  final List<int> levels;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        key: const ValueKey('coverage-overlay'),
        size: Size.infinite,
        painter: _CoveragePainter(frame, levels),
      ),
    );
  }
}

class _CoveragePainter extends CustomPainter {
  _CoveragePainter(this.frame, this.levels);

  final CoverageFrame frame;
  final List<int> levels;

  static final _red = Paint()..color = GeckoColors.error.withValues(alpha: 0.38);
  static final _yellow = Paint()..color = GeckoColors.warning.withValues(alpha: 0.3);

  Offset _screen(int i, Size size) =>
      Offset(frame.screen[i * 2] * size.width, frame.screen[i * 2 + 1] * size.height);

  @override
  void paint(Canvas canvas, Size size) {
    final n = math.min(levels.length, frame.screen.length ~/ 2);
    if (frame.mode == 'points' || frame.rows <= 1) {
      for (var i = 0; i < n; i++) {
        final paint = _paintFor(levels[i]);
        if (paint != null) canvas.drawCircle(_screen(i, size), 5, paint);
      }
      return;
    }
    // 깊이 격자는 센서 방향(가로)이라 화면에서는 회전돼 보인다 →
    // 이웃 칸과의 화면 간격으로 칸 크기를 잡는다.
    final cols = frame.cols;
    for (var i = 0; i < n; i++) {
      final paint = _paintFor(levels[i]);
      if (paint == null) continue;
      final c = _screen(i, size);
      final right = (i % cols < cols - 1 && i + 1 < n) ? _screen(i + 1, size) : null;
      final down = (i + cols < n) ? _screen(i + cols, size) : null;
      final dxRight = right == null ? Offset.zero : right - c;
      final dxDown = down == null ? Offset.zero : down - c;
      final w = math.max(dxRight.dx.abs(), dxDown.dx.abs());
      final h = math.max(dxRight.dy.abs(), dxDown.dy.abs());
      final cw = w > 0 ? w : size.width / cols;
      final ch = h > 0 ? h : size.height / frame.rows;
      canvas.drawRect(Rect.fromCenter(center: c, width: cw + 0.5, height: ch + 0.5), paint);
    }
  }

  Paint? _paintFor(int level) {
    if (level == 0) return _red;
    if (level == 1) return _yellow;
    return null;
  }

  @override
  bool shouldRepaint(_CoveragePainter old) =>
      old.frame != frame || old.levels != levels;
}
