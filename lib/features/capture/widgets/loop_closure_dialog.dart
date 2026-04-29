import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

/// 녹화 종료 시 루프 클로저 확인 화면
/// 고스트 이미지를 보여주며 시작 위치로 돌아왔는지 확인하도록 유도
class LoopClosureDialog extends StatelessWidget {
  final Uint8List? ghostImageBytes;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  const LoopClosureDialog({
    super.key,
    required this.ghostImageBytes,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withValues(alpha: 0.85),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 24),

            // 제목
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '시작 위치로 돌아오세요',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),

            const SizedBox(height: 8),

            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                '처음 촬영을 시작했던 위치와 방향으로 돌아와\n아래 잔상 이미지와 현재 화면을 맞춰주세요.\n정확히 맞을수록 3D 재구성 품질이 높아집니다.',
                style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.5),
                textAlign: TextAlign.center,
              ),
            ),

            const SizedBox(height: 20),

            // 고스트 이미지 미리보기
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // 배경: 어두운 카메라 힌트
                      Container(color: Colors.black54),

                      // 고스트 이미지
                      if (ghostImageBytes != null)
                        Opacity(
                          opacity: 0.6,
                          child: Image.memory(
                            ghostImageBytes!,
                            fit: BoxFit.cover,
                          ),
                        ),

                      // 안내 레이블
                      Positioned(
                        top: 12,
                        left: 0,
                        right: 0,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 4),
                              decoration: BoxDecoration(
                                color: GeckoColors.primary
                                    .withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.history,
                                      color: Colors.white, size: 14),
                                  SizedBox(width: 4),
                                  Text(
                                    '시작 위치 잔상',
                                    style: TextStyle(
                                        color: Colors.white, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // 십자선 가이드
                      const Center(
                        child: _CrosshairPainterWidget(),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 20),

            // 버튼
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onCancel,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white30),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('계속 촬영하기'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: onConfirm,
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('위치 맞췄습니다 — 종료'),
                      style: FilledButton.styleFrom(
                        backgroundColor: GeckoColors.primary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _CrosshairPainterWidget extends StatelessWidget {
  const _CrosshairPainterWidget();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(80, 80),
      painter: _CrosshairPainter(),
    );
  }
}

class _CrosshairPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = GeckoColors.primary.withValues(alpha: 0.8)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    final cx = size.width / 2;
    final cy = size.height / 2;

    // 십자선
    canvas.drawLine(Offset(0, cy), Offset(size.width, cy), paint);
    canvas.drawLine(Offset(cx, 0), Offset(cx, size.height), paint);

    // 모서리 마커
    const corner = 12.0;
    final corners = [
      [Offset(8, 8), Offset(8 + corner, 8), Offset(8, 8 + corner)],
      [
        Offset(size.width - 8, 8),
        Offset(size.width - 8 - corner, 8),
        Offset(size.width - 8, 8 + corner)
      ],
      [
        Offset(8, size.height - 8),
        Offset(8 + corner, size.height - 8),
        Offset(8, size.height - 8 - corner)
      ],
      [
        Offset(size.width - 8, size.height - 8),
        Offset(size.width - 8 - corner, size.height - 8),
        Offset(size.width - 8, size.height - 8 - corner)
      ],
    ];

    for (final c in corners) {
      canvas.drawLine(c[0], c[1], paint);
      canvas.drawLine(c[0], c[2], paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
