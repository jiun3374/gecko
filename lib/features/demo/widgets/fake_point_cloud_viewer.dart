import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';

/// 발표용 페이크 3D 포인트 클라우드 뷰어.
///
/// 두 가지 사용 모드:
/// 1. **standalone (기본)**: 자체 로딩 시퀀스 → 점 풀 페이드인. 데모 상세 화면용.
/// 2. **density 제어**: [density] 0.0~1.0을 외부에서 주입.
///    LiveProcessingScreen에서 학습 진행률에 따라 점이 점점 채워지는 효과.
class FakePointCloudViewer extends StatefulWidget {
  /// 외부 진행률(0.0~1.0). null이면 standalone 로딩 시퀀스 사용.
  final double? density;

  /// 컨트롤 바(회전/이동/경로/리셋) 표시 여부.
  final bool showControls;

  /// 좌상단 LIVE / verts 뱃지 표시 여부.
  final bool showStats;

  const FakePointCloudViewer({
    super.key,
    this.density,
    this.showControls = true,
    this.showStats = true,
  });

  @override
  State<FakePointCloudViewer> createState() => _FakePointCloudViewerState();
}

class _FakePointCloudViewerState extends State<FakePointCloudViewer>
    with TickerProviderStateMixin {
  late final AnimationController _rotation;
  late final AnimationController _fadeIn;

  // standalone 로딩 시퀀스 단계
  int _loadStage = 0;
  static const List<_LoadStep> _steps = [
    _LoadStep('PLY 파일 디코딩 중', '587,392 정점 헤더 파싱'),
    _LoadStep('포인트 클라우드 로딩', '컬러 채널 압축 해제'),
    _LoadStep('GPU 메모리 업로드', 'Vertex Buffer 바인딩'),
    _LoadStep('Gaussian Splat 초기화', '뷰 매트릭스 계산'),
  ];

  late final List<_Point> _points;

  bool get _externalControlled => widget.density != null;

  @override
  void initState() {
    super.initState();
    _points = _generatePoints(seed: 42, count: 5200);

    _rotation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();

    _fadeIn = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    if (_externalControlled) {
      // density로 제어 → 즉시 풀 opacity, density 비율로 점 노출
      _fadeIn.value = 1.0;
    } else {
      _runLoadingSequence();
    }
  }

  Future<void> _runLoadingSequence() async {
    for (var i = 0; i < _steps.length; i++) {
      await Future.delayed(const Duration(milliseconds: 850));
      if (!mounted) return;
      setState(() => _loadStage = i + 1);
    }
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    _fadeIn.forward();
  }

  @override
  void dispose() {
    _rotation.dispose();
    _fadeIn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final density = (widget.density ?? 1.0).clamp(0.0, 1.0);
    final isLoadingStandalone =
        !_externalControlled && _loadStage < _steps.length;
    final visibleCount = (_points.length * density).round();

    return ClipRRect(
      borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0A0E1A), Color(0xFF161B2E)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 그리드 백그라운드
            CustomPaint(painter: _GridPainter()),

            // 포인트 클라우드
            AnimatedBuilder(
              animation: Listenable.merge([_rotation, _fadeIn]),
              builder:
                  (_, __) => Opacity(
                    opacity: _fadeIn.value,
                    child: CustomPaint(
                      painter: _PointCloudPainter(
                        points: _points,
                        visibleCount: visibleCount,
                        angle: _rotation.value * 2 * math.pi,
                      ),
                    ),
                  ),
            ),

            if (widget.showStats)
              Positioned(
                top: 12,
                left: 12,
                child: _StatBadge(
                  isLoading: isLoadingStandalone,
                  loadStage: _loadStage,
                  totalSteps: _steps.length,
                  vertexCount:
                      _externalControlled ? visibleCount : _points.length,
                ),
              ),

            if (widget.showStats)
              const Positioned(top: 12, right: 12, child: _FpsBadge()),

            // standalone 로딩 텍스트
            if (isLoadingStandalone)
              Positioned(
                left: 0,
                right: 0,
                bottom: 56,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: GeckoColors.primaryLight,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _steps[_loadStage.clamp(0, _steps.length - 1)].title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _steps[_loadStage.clamp(0, _steps.length - 1)].subtitle,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.55),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            if (widget.showControls)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _ControlBar(enabled: !isLoadingStandalone),
              ),
          ],
        ),
      ),
    );
  }

  List<_Point> _generatePoints({required int seed, required int count}) {
    final rng = math.Random(seed);
    final out = <_Point>[];
    while (out.length < count) {
      double x = rng.nextDouble() * 2 - 1;
      double y = rng.nextDouble() * 2 - 1;
      double z = rng.nextDouble() * 2 - 1;

      final r = math.sqrt(x * x + z * z);
      if (r < 0.25 && rng.nextDouble() < 0.6) continue;
      if (y.abs() < 0.2 && rng.nextDouble() < 0.4) continue;

      final t = (z + 1) / 2;
      final color =
          Color.lerp(const Color(0xFF5DF2D6), const Color(0xFFFF9E40), t)!;

      out.add(_Point(x, y, z, color));
    }
    // 셔플해서 density 컷오프가 균등하게 보이도록
    out.shuffle(rng);
    return out;
  }
}

class _LoadStep {
  final String title;
  final String subtitle;
  const _LoadStep(this.title, this.subtitle);
}

class _Point {
  final double x;
  final double y;
  final double z;
  final Color color;
  const _Point(this.x, this.y, this.z, this.color);
}

class _PointCloudPainter extends CustomPainter {
  final List<_Point> points;
  final int visibleCount;
  final double angle;

  _PointCloudPainter({
    required this.points,
    required this.visibleCount,
    required this.angle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final scale = math.min(size.width, size.height) * 0.42;

    final cosA = math.cos(angle);
    final sinA = math.sin(angle);

    final paint = Paint()..style = PaintingStyle.fill;

    final n = visibleCount.clamp(0, points.length);
    for (var i = 0; i < n; i++) {
      final p = points[i];
      final rx = p.x * cosA + p.z * sinA;
      final rz = -p.x * sinA + p.z * cosA;

      final perspective = 1 / (2.4 - rz);
      final sx = cx + rx * scale * perspective;
      final sy = cy + p.y * scale * perspective * 0.85;

      final depth = (rz + 1) / 2;
      final radius = (1.4 + 1.6 * depth) * perspective * 0.95;
      final alpha = (0.35 + 0.55 * depth).clamp(0.0, 1.0);

      paint.color = p.color.withValues(alpha: alpha);
      canvas.drawCircle(Offset(sx, sy), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PointCloudPainter old) =>
      old.angle != angle ||
      old.visibleCount != visibleCount ||
      old.points != points;
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = Colors.white.withValues(alpha: 0.04)
          ..strokeWidth = 1;

    const step = 28.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) => false;
}

class _StatBadge extends StatelessWidget {
  final bool isLoading;
  final int loadStage;
  final int totalSteps;
  final int vertexCount;

  const _StatBadge({
    required this.isLoading,
    required this.loadStage,
    required this.totalSteps,
    required this.vertexCount,
  });

  String _formatVerts(int n) {
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return n.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color:
                      isLoading
                          ? GeckoColors.warning
                          : GeckoColors.primaryLight,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                isLoading ? 'LOADING' : 'LIVE',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isLoading
                ? '단계 $loadStage / $totalSteps'
                : '${_formatVerts(vertexCount)} verts',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }
}

class _FpsBadge extends StatefulWidget {
  const _FpsBadge();

  @override
  State<_FpsBadge> createState() => _FpsBadgeState();
}

class _FpsBadgeState extends State<_FpsBadge> {
  int _fps = 60;
  bool _alive = true;

  @override
  void initState() {
    super.initState();
    _tick();
  }

  Future<void> _tick() async {
    final rng = math.Random();
    while (_alive && mounted) {
      await Future.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      setState(() => _fps = 56 + rng.nextInt(7));
    }
  }

  @override
  void dispose() {
    _alive = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusSm),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Text(
        '$_fps FPS',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _ControlBar extends StatefulWidget {
  final bool enabled;

  const _ControlBar({required this.enabled});

  @override
  State<_ControlBar> createState() => _ControlBarState();
}

class _ControlBarState extends State<_ControlBar> {
  int _activeIndex = 0;

  static const _items = [
    (Icons.threed_rotation, '회전'),
    (Icons.open_with, '이동'),
    (Icons.route, '경로'),
    (Icons.restart_alt, '리셋'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: GeckoDimensions.md,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Colors.black.withValues(alpha: 0.7), Colors.transparent],
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: List.generate(_items.length, (i) {
          final (icon, label) = _items[i];
          final isActive = i == _activeIndex && i < 3;
          return GestureDetector(
            onTap:
                widget.enabled
                    ? () {
                      if (i == 3) return;
                      setState(() => _activeIndex = i);
                    }
                    : null,
            child: Opacity(
              opacity: widget.enabled ? 1.0 : 0.4,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color:
                          isActive
                              ? GeckoColors.primary
                              : Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(
                        GeckoDimensions.radiusMd,
                      ),
                    ),
                    child: Icon(
                      icon,
                      color:
                          isActive
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.75),
                      size: 22,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      color:
                          isActive
                              ? GeckoColors.primaryLight
                              : Colors.white.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
