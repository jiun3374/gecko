import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../../core/constants/app_colors.dart';

/// 카메라 오버레이: 그리드, 수평계, 흔들림 경고, 고스트 이미지(루프 클로저)
class CameraOverlay extends StatefulWidget {
  /// 녹화 중인지 여부
  final bool isRecording;

  /// 녹화 시작 시 캡처된 고스트 이미지 바이트
  final Uint8List? ghostImageBytes;

  /// 고스트 이미지 오버레이 활성화 여부 (종료 버튼 눌렀을 때)
  final bool showGhost;

  const CameraOverlay({
    super.key,
    required this.isRecording,
    this.ghostImageBytes,
    this.showGhost = false,
  });

  @override
  State<CameraOverlay> createState() => _CameraOverlayState();
}

class _CameraOverlayState extends State<CameraOverlay>
    with SingleTickerProviderStateMixin {
  // 센서 구독
  double _pitch = 0; // 앞뒤 기울기 (수평계)
  double _roll = 0; // 좌우 기울기 (수평계)

  bool _isTooFast = false;

  // 경고 애니메이션
  late AnimationController _warningController;
  late Animation<double> _warningAnimation;

  final List<_SensorSubscription> _subscriptions = [];

  @override
  void initState() {
    super.initState();

    _warningController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    )..repeat(reverse: true);

    _warningAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _warningController, curve: Curves.easeInOut),
    );

    _subscriptions.add(
      _SensorSubscription(
        accelerometerEventStream(
          samplingPeriod: SensorInterval.uiInterval,
        ).listen((event) {
          // 중력 벡터로부터 pitch/roll 계산
          final x = event.x;
          final y = event.y;
          final z = event.z;
          if (!mounted) return;
          setState(() {
            _pitch = math.atan2(y, math.sqrt(x * x + z * z));
            _roll = math.atan2(x, z);
          });
        }),
      ),
    );

    _subscriptions.add(
      _SensorSubscription(
        gyroscopeEventStream(samplingPeriod: SensorInterval.uiInterval).listen((
          event,
        ) {
          final magnitude = math.sqrt(
            event.x * event.x + event.y * event.y + event.z * event.z,
          );
          if (!mounted) return;
          setState(() {
            // 임계값: 1.2 rad/s 초과 시 경고
            _isTooFast = magnitude > 1.2;
          });
        }),
      ),
    );
  }

  @override
  void dispose() {
    _warningController.dispose();
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. 고스트 이미지 오버레이 (루프 클로저)
        if (widget.showGhost && widget.ghostImageBytes != null)
          _buildGhostImage(),

        // 2. 3x3 그리드
        _buildGrid(),

        // 3. 수평계
        _buildLeveler(),

        // 4. 흔들림/속도 경고 테두리
        if (_isTooFast && widget.isRecording) _buildWarningBorder(),

        // 5. 흔들림 경고 텍스트
        if (_isTooFast && widget.isRecording) _buildWarningText(),
      ],
    );
  }

  // ── 고스트 이미지 ──────────────────────────────────────────────────────────
  Widget _buildGhostImage() {
    return Opacity(
      opacity: 0.35,
      child: Image.memory(widget.ghostImageBytes!, fit: BoxFit.cover),
    );
  }

  // ── 3x3 그리드 ────────────────────────────────────────────────────────────
  Widget _buildGrid() {
    return CustomPaint(painter: _GridPainter());
  }

  // ── 수평계 ────────────────────────────────────────────────────────────────
  Widget _buildLeveler() {
    return Positioned(
      bottom: 140,
      left: 0,
      right: 0,
      child: Center(
        child: CustomPaint(
          size: const Size(160, 40),
          painter: _LevelerPainter(pitch: _pitch, roll: _roll),
        ),
      ),
    );
  }

  // ── 흔들림 경고 테두리 ────────────────────────────────────────────────────
  Widget _buildWarningBorder() {
    return AnimatedBuilder(
      animation: _warningAnimation,
      builder:
          (_, __) => Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: GeckoColors.error.withValues(
                  alpha: 0.4 + _warningAnimation.value * 0.5,
                ),
                width: 4,
              ),
            ),
          ),
    );
  }

  // ── 흔들림 경고 텍스트 ────────────────────────────────────────────────────
  Widget _buildWarningText() {
    return Positioned(
      top: 80,
      left: 24,
      right: 24,
      child: AnimatedBuilder(
        animation: _warningAnimation,
        builder:
            (_, __) => Opacity(
              opacity: 0.7 + _warningAnimation.value * 0.3,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: GeckoColors.error.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '천천히, 부드럽게 이동해 주세요',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ),
    );
  }
}

// ── 그리드 CustomPainter ─────────────────────────────────────────────────────
class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = Colors.white.withValues(alpha: 0.25)
          ..strokeWidth = 0.8
          ..style = PaintingStyle.stroke;

    // 세로선 2개
    for (int i = 1; i <= 2; i++) {
      final x = size.width * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }

    // 가로선 2개
    for (int i = 1; i <= 2; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }

    // 중앙 십자선 (약간 더 밝게)
    final centerPaint =
        Paint()
          ..color = Colors.white.withValues(alpha: 0.5)
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke;

    final cx = size.width / 2;
    final cy = size.height / 2;
    const len = 20.0;

    canvas.drawLine(Offset(cx - len, cy), Offset(cx + len, cy), centerPaint);
    canvas.drawLine(Offset(cx, cy - len), Offset(cx, cy + len), centerPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ── 수평계 CustomPainter ─────────────────────────────────────────────────────
class _LevelerPainter extends CustomPainter {
  final double pitch;
  final double roll;

  _LevelerPainter({required this.pitch, required this.roll});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;

    // 수평 기준선 (회색)
    final basePaint =
        Paint()
          ..color = Colors.white.withValues(alpha: 0.3)
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke;

    canvas.drawLine(Offset(cx - 60, cy), Offset(cx + 60, cy), basePaint);

    // 실제 기울기에 따라 움직이는 선
    // roll이 0에 가까울수록 초록, 멀수록 빨강
    final deviation = roll.abs(); // rad
    final isLevel = deviation < 0.05; // ~3도 이내
    final color =
        isLevel
            ? GeckoColors.success
            : Color.lerp(
              GeckoColors.warning,
              GeckoColors.error,
              (deviation - 0.05).clamp(0, 0.5) / 0.5,
            )!;

    final levelPaint =
        Paint()
          ..color = color
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;

    // 기울기만큼 선을 회전
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(roll);
    canvas.drawLine(const Offset(-55, 0), const Offset(55, 0), levelPaint);
    canvas.restore();

    // 중앙 원
    canvas.drawCircle(Offset(cx, cy), 4, Paint()..color = color);

    // 수평 레이블
    if (isLevel) {
      final tp = TextPainter(
        text: const TextSpan(
          text: 'LEVEL',
          style: TextStyle(
            color: GeckoColors.success,
            fontSize: 9,
            fontWeight: FontWeight.bold,
            letterSpacing: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, cy + 10));
    }
  }

  @override
  bool shouldRepaint(covariant _LevelerPainter old) =>
      old.pitch != pitch || old.roll != roll;
}

// 센서 구독 헬퍼
class _SensorSubscription {
  final dynamic _subscription;
  _SensorSubscription(this._subscription);
  void cancel() => _subscription?.cancel();
}
