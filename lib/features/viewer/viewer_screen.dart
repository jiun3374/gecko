import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../services/local_viewer_server.dart';
import '../home/home_provider.dart';
import 'viewer_provider.dart';

class ViewerScreen extends StatelessWidget {
  final String scanId;

  const ViewerScreen({super.key, required this.scanId});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ViewerProvider(),
      child: _ViewerBody(scanId: scanId),
    );
  }
}

class _ViewerBody extends StatefulWidget {
  final String scanId;

  const _ViewerBody({required this.scanId});

  @override
  State<_ViewerBody> createState() => _ViewerBodyState();
}

class _ViewerBodyState extends State<_ViewerBody> {
  InAppWebViewController? _webController;
  final _server = LocalViewerServer();
  int? _serverPort;

  // ───── 임시 웨이포인트 테스트 UI (thinning은 Flutter에서) ─────
  // viewer.html: getWaypoints() pull → 균일 thinning → moveToWaypointIndex()
  static const int _waypointTargetCount = 24; // 추려낼 목표 개수
  List<_WaypointRef> _waypoints = [];
  int _currentWaypoint = -1;
  bool _waypointsFetched = false;

  /// 'walk'(걷기) | 'drone'(드론) | 'free'(자유 시점: 제한 없이 회전·확대·이동). 로드 후 뷰어가 고른 모드로 맞춘다.
  String _viewMode = 'walk';

  /// 284개를 _waypointTargetCount 개로 균일 간격(stride) 추림.
  /// 거리/각도 기반 추림은 정식 구현 때 교체 예정 — 지금은 동작 검증용.
  List<_WaypointRef> _thinWaypoints(List<_WaypointRef> all, int target) {
    if (all.length <= target) return all;
    final stride = all.length / target;
    final out = <_WaypointRef>[];
    for (double i = 0; i < all.length; i += stride) {
      out.add(all[i.floor()]);
    }
    return out;
  }

  Future<void> _loadWaypoints() async {
    final controller = _webController;
    if (controller == null) return;
    try {
      final result = await controller.evaluateJavascript(
        source: 'window.getWaypoints && window.getWaypoints();',
      );
      if (result is! List) return;
      final all = result
          .whereType<Map>()
          .map((m) => _WaypointRef(
                index: (m['index'] as num?)?.toInt() ?? 0,
                id: m['id']?.toString() ?? '',
              ))
          .toList();
      final thinned = _thinWaypoints(all, _waypointTargetCount);
      if (!mounted) return;
      setState(() {
        _waypoints = thinned;
        _currentWaypoint = thinned.isEmpty ? -1 : 0;
      });
    } catch (e) {
      debugPrint('[waypoints] 로드 실패: $e');
    }
  }

  void _goToWaypoint(int listPos) {
    if (listPos < 0 || listPos >= _waypoints.length) return;
    setState(() => _currentWaypoint = listPos);
    _webController?.evaluateJavascript(
      source: 'window.moveToWaypointIndex(${_waypoints[listPos].index});',
    );
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(_initServer);
  }

  Future<void> _initServer() async {
    if (!mounted) return;
    final session =
        context.read<HomeProvider>().getSession(widget.scanId);
    final modelPath = session?.modelPath;
    final camerasPath = session?.camerasPath;

    context.read<ViewerProvider>().loadModel(
          modelPath,
          camerasPath: camerasPath,
        );

    if (modelPath == null) {
      context.read<ViewerProvider>().onViewerStatus(
            '모델 경로가 없습니다',
            isError: true,
          );
      return;
    }
    final entityType = FileSystemEntity.typeSync(modelPath);
    if (entityType == FileSystemEntityType.directory) {
      context.read<ViewerProvider>().onViewerStatus(
            'GS 번들(.bytes 5개)은 지원하지 않습니다. 새 영상으로 처리해주세요.',
            isError: true,
          );
      return;
    }
    if (entityType == FileSystemEntityType.notFound) {
      context.read<ViewerProvider>().onViewerStatus(
            '모델 파일을 찾을 수 없습니다: $modelPath',
            isError: true,
          );
      return;
    }

    _server.plyPath = modelPath;
    _server.camerasPath = camerasPath;
    try {
      final port = await _server.start();
      if (!mounted) return;
      setState(() => _serverPort = port);
    } catch (e) {
      if (!mounted) return;
      context.read<ViewerProvider>().onViewerStatus(
            '로컬 서버 시작 실패: $e',
            isError: true,
          );
    }
  }

  Future<void> _syncViewMode() async {
    final mode = await _webController?.evaluateJavascript(
      source: 'window.getViewMode ? window.getViewMode() : "walk"',
    );
    if (!mounted || mode is! String) return;
    setState(() => _viewMode = mode);
  }

  void _setViewMode(String mode) {
    setState(() => _viewMode = mode);
    _webController?.evaluateJavascript(
      source: "window.setViewMode && window.setViewMode('$mode');",
    );
  }

  @override
  void dispose() {
    _server.stop();
    super.dispose();
  }

  /// 앱 테마(라이트/다크)를 뷰어 배경·오버레이에 맞춘다.
  void _syncTheme() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    _webController?.evaluateJavascript(
      source: "window.setTheme && window.setTheme('${dark ? 'dark' : 'light'}');",
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTheme();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ViewerProvider>();
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final topInset = MediaQuery.of(context).padding.top;
    final showStatus = !provider.isModelLoaded || provider.errorMessage != null;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: Stack(
        children: [
          if (_serverPort != null)
            InAppWebView(
              initialUrlRequest: URLRequest(
                url: WebUri('http://localhost:$_serverPort/viewer.html'),
              ),
              initialSettings: InAppWebViewSettings(
                transparentBackground: false,
                javaScriptEnabled: true,
                mediaPlaybackRequiresUserGesture: false,
                useShouldOverrideUrlLoading: false,
                supportZoom: false,
              ),
              onWebViewCreated: (controller) {
                _webController = controller;
                controller.addJavaScriptHandler(
                  handlerName: 'viewerStatus',
                  callback: (args) {
                    if (!mounted) return;
                    final arg = args.isNotEmpty ? args.first : null;
                    if (arg is Map) {
                      final msg = arg['message']?.toString() ?? '';
                      final isError = arg['isError'] == true;
                      final provider = context.read<ViewerProvider>();
                      provider.onViewerStatus(msg, isError: isError);
                      // 모델 렌더 완료 시 1회 자동으로 웨이포인트 pull
                      // ('이동 완료'는 웨이포인트 이동 메시지라 제외)
                      if (!_waypointsFetched &&
                          provider.isModelLoaded &&
                          !msg.contains('이동')) {
                        _waypointsFetched = true;
                        Future.delayed(
                          const Duration(milliseconds: 400),
                          () {
                            _loadWaypoints();
                            _syncViewMode();
                          },
                        );
                      }
                    }
                  },
                );
              },
              onLoadStop: (controller, url) => _syncTheme(),
              onConsoleMessage: (controller, msg) {
                debugPrint('[WebView] ${msg.message}');
              },
            )
          else
            Center(
              child: CircularProgressIndicator(
                color: dark ? GeckoColors.secondaryLight : GeckoColors.primary,
              ),
            ),

          // 상단: 뒤로 · 제목 · 축 보정 · 리셋
          Positioned(
            top: topInset + GeckoDimensions.sm,
            left: GeckoDimensions.md,
            right: GeckoDimensions.md,
            child: Row(
              children: [
                _RoundButton(
                  icon: Icons.arrow_back,
                  tooltip: '뒤로',
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: GeckoDimensions.sm),
                const Expanded(child: _TitleCard(title: '3D 뷰어')),
                const SizedBox(width: GeckoDimensions.sm),
                _RoundButton(
                  icon: Icons.tune,
                  tooltip: '축 보정',
                  onTap: () => _webController?.evaluateJavascript(
                    source: 'window.toggleFlipBar && window.toggleFlipBar();',
                  ),
                ),
                const SizedBox(width: GeckoDimensions.sm),
                _RoundButton(
                  icon: Icons.center_focus_strong_outlined,
                  tooltip: '처음 시점',
                  onTap: () => _webController?.evaluateJavascript(
                    source: 'window.resetCamera && window.resetCamera();',
                  ),
                ),
              ],
            ),
          ),

          // 상태 카드 (로드 중·오류). 로드가 끝나면 사라진다.
          if (showStatus)
            Positioned(
              top: topInset + 64,
              left: GeckoDimensions.md,
              right: GeckoDimensions.md,
              child: _StatusCard(
                message: provider.errorMessage ??
                    provider.statusMessage ??
                    '뷰어 준비 중...',
                isError: provider.errorMessage != null,
              ),
            ),

          // 보기 방식 전환 (걷기 / 드론)
          if (provider.isModelLoaded && provider.errorMessage == null)
            Positioned(
              top: topInset + 64,
              left: 0,
              right: 0,
              child: Center(
                child: _ModeToggle(
                  mode: _viewMode,
                  onChanged: _setViewMode,
                ),
              ),
            ),

          // 하단 촬영 지점 이동 (걷기 모드로 그 자리에 선다)
          if (_waypoints.isNotEmpty)
            Positioned(
              left: GeckoDimensions.md,
              right: GeckoDimensions.md,
              bottom: MediaQuery.of(context).padding.bottom + GeckoDimensions.md,
              child: _WaypointCard(
                index: _currentWaypoint,
                total: _waypoints.length,
                onChanged: _goToWaypoint,
              ),
            ),
        ],
      ),
    );
  }
}

/// thinning 후 남은 웨이포인트 참조. index는 viewer.html 원본 배열 인덱스
/// (moveToWaypointIndex에 그대로 전달).
class _WaypointRef {
  final int index;
  final String id;

  const _WaypointRef({required this.index, required this.id});
}

// ───── 뷰어 오버레이 (앱 플랫 테마: 흰 카드 + 1px 보더, 차콜 버튼, 블루 포인트) ─────

BoxDecoration _cardDecoration(BuildContext context, {double radius = GeckoDimensions.radiusMd}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: Theme.of(context).colorScheme.surface.withValues(alpha: dark ? 0.92 : 0.96),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: dark ? GeckoColors.darkDivider : GeckoColors.border),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
          onTap: onTap,
          child: Container(
            width: 42,
            height: 42,
            decoration: _cardDecoration(context, radius: GeckoDimensions.radiusFull),
            child: Icon(icon, size: 20, color: Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ),
    );
  }
}

class _TitleCard extends StatelessWidget {
  const _TitleCard({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      alignment: Alignment.center,
      decoration: _cardDecoration(context, radius: GeckoDimensions.radiusFull),
      child: Text(
        title,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: GeckoDimensions.md, vertical: GeckoDimensions.sm + 2),
      decoration: _cardDecoration(context),
      child: Row(
        children: [
          if (isError)
            const Icon(Icons.error_outline, size: 18, color: GeckoColors.error)
          else
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: GeckoColors.secondary),
            ),
          const SizedBox(width: GeckoDimensions.sm + 2),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: isError ? GeckoColors.error : cs.onSurface,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 걷기 / 드론 보기 전환. 선택된 쪽이 차콜(다크는 블루)로 채워진다.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.mode, required this.onChanged});

  final String mode;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? GeckoColors.secondary : GeckoColors.primary;

    Widget item(String value, IconData icon, String label) {
      final selected = mode == value;
      return GestureDetector(
        onTap: selected ? null : () => onChanged(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? fill : Colors.transparent,
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: selected ? GeckoColors.surface : cs.onSurface),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    color: selected ? GeckoColors.surface : cs.onSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: _cardDecoration(context, radius: GeckoDimensions.radiusFull),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        item('walk', Icons.directions_walk, '걷기'),
        item('drone', Icons.flight_outlined, '드론'),
        item('free', Icons.threed_rotation, '자유'),
      ]),
    );
  }
}

/// 촬영 지점 이동 카드: 라벨 + 슬라이더 + 이전/다음.
class _WaypointCard extends StatelessWidget {
  const _WaypointCard({
    required this.index,
    required this.total,
    required this.onChanged,
  });

  final int index;
  final int total;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = dark ? GeckoColors.darkTextSecondary : GeckoColors.textSecondary;
    final current = index.clamp(0, total - 1);
    return Container(
      padding: const EdgeInsets.fromLTRB(GeckoDimensions.sm, GeckoDimensions.sm,
          GeckoDimensions.sm, GeckoDimensions.xs),
      decoration: _cardDecoration(context),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            color: cs.onSurface,
            tooltip: '이전 지점',
            onPressed: index > 0 ? () => onChanged(index - 1) : null,
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('촬영 지점',
                        style: TextStyle(color: muted, fontSize: 12)),
                    Text(
                      index < 0 ? '$total곳' : '${current + 1} / $total',
                      style: TextStyle(
                          color: cs.onSurface,
                          fontSize: 12,
                          fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: GeckoColors.secondary,
                    inactiveTrackColor: (dark ? GeckoColors.darkDivider : GeckoColors.divider),
                    thumbColor: GeckoColors.secondary,
                    overlayColor: GeckoColors.secondary.withValues(alpha: 0.12),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  ),
                  child: Slider(
                    value: current.toDouble(),
                    min: 0,
                    max: (total - 1).toDouble(),
                    divisions: total > 1 ? total - 1 : null,
                    onChanged: (v) => onChanged(v.round()),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            color: cs.onSurface,
            tooltip: '다음 지점',
            onPressed: index < total - 1 ? () => onChanged(index + 1) : null,
          ),
        ],
      ),
    );
  }
}
