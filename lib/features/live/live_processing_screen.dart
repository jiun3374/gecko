import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../demo/widgets/fake_point_cloud_viewer.dart';

/// 라이브 처리 화면 — 발표 시연용 (페이크 데이터로 자동 진행).
///
/// 상단 60% : 점이 점점 채워지는 포인트 클라우드 뷰어
/// 하단 40% : 단계 진행률 + 로그 카드 (글래스모피즘)
///
/// 30초에 걸쳐 업로드 → 전처리 → 학습 → 추출 시퀀스 자동 진행.
/// 완료 시 "모델 보기" 버튼이 활성화되며 데모 상세로 이동 가능.
class LiveProcessingScreen extends StatefulWidget {
  const LiveProcessingScreen({super.key});

  @override
  State<LiveProcessingScreen> createState() => _LiveProcessingScreenState();
}

class _LiveProcessingScreenState extends State<LiveProcessingScreen>
    with SingleTickerProviderStateMixin {
  // 시뮬레이션 타이머
  Timer? _ticker;
  int _elapsedMs = 0;
  static const int _totalMs = 30000; // 30초로 압축한 학습 시간

  // 현재 단계 인덱스
  int _stage = 0;
  static const _stages = <_Stage>[
    _Stage('업로드', '영상 파일 전송', Icons.cloud_upload_outlined, 0.0, 0.10),
    _Stage(
      '전처리',
      '프레임 추출 + 카메라 포즈 추정',
      Icons.video_settings_outlined,
      0.10,
      0.25,
    ),
    _Stage(
      '학습',
      'Gaussian Splatting 3,000 iter',
      Icons.auto_awesome_outlined,
      0.25,
      0.92,
    ),
    _Stage('추출', 'PLY 포맷 변환', Icons.architecture_outlined, 0.92, 1.0),
  ];

  // 콘솔 로그 라인들
  final List<_LogLine> _logs = [];
  int _lastLoggedIter = -1;

  @override
  void initState() {
    super.initState();
    _addLog('서버 연결 수립', _LogLevel.info);
    _addLog('스캔 ID: scan_a1f4c · 8.2 MB', _LogLevel.info);
    _addLog('영상 업로드 시작 (1280×720 · 42s)', _LogLevel.info);

    _ticker = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (!mounted) return;
      setState(() {
        _elapsedMs = math.min(_totalMs, _elapsedMs + 80);
        _updateStage();
        _maybeAddIterLog();
      });
      if (_elapsedMs >= _totalMs) {
        _ticker?.cancel();
        _addLog('PLY 추출 완료 · 587,392 verts · 14.8 MB', _LogLevel.success);
      }
    });
  }

  void _updateStage() {
    final p = _elapsedMs / _totalMs;
    int newStage = _stage;
    for (var i = 0; i < _stages.length; i++) {
      if (p >= _stages[i].start && p < _stages[i].end) {
        newStage = i;
        break;
      }
      if (i == _stages.length - 1 && p >= _stages[i].start) {
        newStage = i;
      }
    }
    if (newStage != _stage) {
      _stage = newStage;
      switch (_stage) {
        case 1:
          _addLog('영상 업로드 완료', _LogLevel.success);
          _addLog('FFmpeg 프레임 추출 시작', _LogLevel.info);
        case 2:
          _addLog('COLMAP 카메라 포즈 추정 완료', _LogLevel.success);
          _addLog('gsplat 학습 시작 · target 3,000 iter', _LogLevel.info);
        case 3:
          _addLog('학습 종료 · loss 0.018', _LogLevel.success);
          _addLog('PLY 포맷 변환 중...', _LogLevel.info);
      }
    }
  }

  void _maybeAddIterLog() {
    if (_stage != 2) return;
    // 학습 단계에서만 iter 카운트 로그
    final iter = _currentIter;
    final bucket = (iter ~/ 250) * 250;
    if (bucket > 0 && bucket != _lastLoggedIter) {
      _lastLoggedIter = bucket;
      final verts = (bucket / 3000 * 587392).round();
      _addLog(
        'iter $bucket · ${(verts / 1000).toStringAsFixed(1)}K verts',
        _LogLevel.iter,
      );
    }
  }

  int get _currentIter {
    final stage = _stages[2];
    final p = _elapsedMs / _totalMs;
    if (p < stage.start) return 0;
    if (p >= stage.end) return 3000;
    final t = (p - stage.start) / (stage.end - stage.start);
    return (t * 3000).round();
  }

  /// 점 밀도 (0.0~1.0). 학습 단계 진행에 따라 0 → 1 으로 채워짐.
  double get _density {
    final p = _elapsedMs / _totalMs;
    final stage = _stages[2]; // 학습
    if (p < stage.start) return 0.0;
    if (p >= stage.end) return 1.0;
    final t = (p - stage.start) / (stage.end - stage.start);
    // 살짝 ease-out: 초반에 빨리 채워지다가 둔화
    return Curves.easeOutCubic.transform(t.clamp(0.0, 1.0));
  }

  bool get _isCompleted => _elapsedMs >= _totalMs;

  void _addLog(String message, _LogLevel level) {
    _logs.add(_LogLine(message, level, DateTime.now()));
    if (_logs.length > 30) _logs.removeAt(0);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('거실 스캔', style: TextStyle(fontSize: 16)),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
      ),
      body: GlassBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              // 상단: 라이브 뷰어 (60%)
              Expanded(
                flex: 6,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    GeckoDimensions.md,
                    GeckoDimensions.sm,
                    GeckoDimensions.md,
                    GeckoDimensions.sm,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      GeckoDimensions.radiusLg,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          GeckoDimensions.radiusLg,
                        ),
                        border: Border.all(
                          color: GeckoColors.glassBorderStrong,
                        ),
                      ),
                      child: FakePointCloudViewer(
                        density: _density,
                        showControls: _isCompleted,
                      ),
                    ),
                  ),
                ),
              ),

              // 하단: 진행률 + 로그 카드 (40%)
              Expanded(
                flex: 4,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    GeckoDimensions.md,
                    0,
                    GeckoDimensions.md,
                    GeckoDimensions.md,
                  ),
                  child: GlassCard(
                    padding: const EdgeInsets.all(GeckoDimensions.md),
                    child: _buildProgressPanel(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgressPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StageStepper(stages: _stages, currentIndex: _stage),
        const SizedBox(height: GeckoDimensions.md),
        _ProgressHeader(
          stage: _stages[_stage],
          isCompleted: _isCompleted,
          currentIter: _currentIter,
        ),
        const SizedBox(height: 10),
        _ProgressBar(value: _elapsedMs / _totalMs),
        const SizedBox(height: GeckoDimensions.md),
        Expanded(child: _LogConsole(logs: _logs)),
        if (_isCompleted) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => context.push('/viewer/cube_test'),
              icon: const Icon(Icons.view_in_ar, size: 18),
              label: const Text('모델 자세히 보기'),
              style: FilledButton.styleFrom(
                backgroundColor: GeckoColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ══════════════════════════════════════════════════════════════════════
// Models
// ══════════════════════════════════════════════════════════════════════

class _Stage {
  final String name;
  final String detail;
  final IconData icon;
  final double start; // 진행률 시작 (0~1)
  final double end;
  const _Stage(this.name, this.detail, this.icon, this.start, this.end);
}

enum _LogLevel { info, success, iter }

class _LogLine {
  final String message;
  final _LogLevel level;
  final DateTime time;
  const _LogLine(this.message, this.level, this.time);
}

// ══════════════════════════════════════════════════════════════════════
// Sub-widgets
// ══════════════════════════════════════════════════════════════════════

class _StageStepper extends StatelessWidget {
  final List<_Stage> stages;
  final int currentIndex;

  const _StageStepper({required this.stages, required this.currentIndex});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(stages.length * 2 - 1, (i) {
        if (i.isOdd) {
          final beforeIdx = i ~/ 2;
          final reached = beforeIdx < currentIndex;
          return Expanded(
            child: Container(
              height: 2,
              margin: const EdgeInsets.only(top: 10, left: 4, right: 4),
              color:
                  reached ? GeckoColors.primaryLight : GeckoColors.glassBorder,
            ),
          );
        }
        final idx = i ~/ 2;
        final stage = stages[idx];
        final reached = idx < currentIndex;
        final active = idx == currentIndex;
        return _StageNode(
          icon: stage.icon,
          label: stage.name,
          active: active,
          done: reached,
        );
      }),
    );
  }
}

class _StageNode extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool done;

  const _StageNode({
    required this.icon,
    required this.label,
    required this.active,
    required this.done,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        done
            ? GeckoColors.primaryLight
            : active
            ? GeckoColors.primary
            : GeckoColors.glassTextMuted;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color:
                active
                    ? GeckoColors.primary.withValues(alpha: 0.25)
                    : Colors.transparent,
            border: Border.all(color: color, width: 1.4),
            shape: BoxShape.circle,
          ),
          child: Icon(done ? Icons.check : icon, size: 12, color: color),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 9,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _ProgressHeader extends StatelessWidget {
  final _Stage stage;
  final bool isCompleted;
  final int currentIter;

  const _ProgressHeader({
    required this.stage,
    required this.isCompleted,
    required this.currentIter,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isCompleted ? '완료' : stage.name,
                style: const TextStyle(
                  color: GeckoColors.glassText,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                isCompleted
                    ? '모델 준비 완료'
                    : currentIter > 0 && stage.name == '학습'
                    ? '${stage.detail} · iter $currentIter'
                    : stage.detail,
                style: const TextStyle(
                  color: GeckoColors.glassTextMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        if (!isCompleted)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: GeckoColors.primaryLight,
            ),
          )
        else
          const Icon(
            Icons.check_circle,
            color: GeckoColors.primaryLight,
            size: 22,
          ),
      ],
    );
  }
}

class _ProgressBar extends StatelessWidget {
  final double value;
  const _ProgressBar({required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 6,
      decoration: BoxDecoration(
        color: GeckoColors.glassFill,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: value.clamp(0.0, 1.0),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [GeckoColors.primary, GeckoColors.primaryLight],
            ),
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
            boxShadow: [
              BoxShadow(
                color: GeckoColors.primaryLight.withValues(alpha: 0.4),
                blurRadius: 6,
                spreadRadius: -1,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogConsole extends StatefulWidget {
  final List<_LogLine> logs;
  const _LogConsole({required this.logs});

  @override
  State<_LogConsole> createState() => _LogConsoleState();
}

class _LogConsoleState extends State<_LogConsole> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(covariant _LogConsole old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        border: Border.all(color: GeckoColors.glassBorder),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: ListView.builder(
        controller: _scroll,
        itemCount: widget.logs.length,
        itemBuilder: (_, i) => _LogLineRow(line: widget.logs[i]),
      ),
    );
  }
}

class _LogLineRow extends StatelessWidget {
  final _LogLine line;
  const _LogLineRow({required this.line});

  Color _color() {
    switch (line.level) {
      case _LogLevel.info:
        return GeckoColors.glassTextMuted;
      case _LogLevel.success:
        return GeckoColors.primaryLight;
      case _LogLevel.iter:
        return GeckoColors.secondaryLight;
    }
  }

  String _prefix() {
    switch (line.level) {
      case _LogLevel.info:
        return '·';
      case _LogLevel.success:
        return '✓';
      case _LogLevel.iter:
        return '▸';
    }
  }

  String _ts() {
    final h = line.time.hour.toString().padLeft(2, '0');
    final m = line.time.minute.toString().padLeft(2, '0');
    final s = line.time.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _ts(),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.35),
              fontSize: 10,
              fontFamily: 'monospace',
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _prefix(),
            style: TextStyle(
              color: _color(),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              line.message,
              style: TextStyle(
                color: _color(),
                fontSize: 11,
                fontFamily: 'monospace',
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
