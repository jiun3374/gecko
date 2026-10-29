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
  final _webViewKey = GlobalKey();
  final _pipHeaderKey = GlobalKey();
  final _server = LocalViewerServer();
  int? _serverPort;

  static const int _waypointTargetCount = 24;
  List<_WaypointRef> _waypoints = [];
  int _currentWaypoint = -1;
  bool _waypointsFetched = false;

  String _viewMode = 'walk';
  bool _isPipVisible = false; // PIP 창 On/Off 여부
  bool _isPipExpanded = false; // PIP 창 전체 화면 확장 여부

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
          .map(
            (m) => _WaypointRef(
          index: (m['index'] as num?)?.toInt() ?? 0,
          id: m['id']?.toString() ?? '',
        ),
      )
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

  // PIP JS 전달 helper
  void _updatePipModeInJs() {
    if (!_isPipVisible) {
      _webController?.evaluateJavascript(
        source: "window.setPipMode && window.setPipMode('off');",
      );
      return;
    }
    if (_isPipExpanded) {
      _webController?.evaluateJavascript(
        source: "window.setPipMode && window.setPipMode('full');",
      );
      return;
    }
    _webController?.evaluateJavascript(
      source: "window.setPipMode && window.setPipMode('mini');",
    );
  }

  // 상단 지도 버튼 클릭 시: On/Off 토글
  void _togglePipVisibility() {
    setState(() {
      _isPipVisible = !_isPipVisible;
      if (!_isPipVisible) {
        _isPipExpanded = false; // 꺼지면 전체 화면 모드도 해제
      }
    });
    _updatePipModeInJs();
  }

  // PIP 창 내부 조작 시: 확대/축소 토글
  void _togglePipExpand() {
    setState(() {
      _isPipExpanded = !_isPipExpanded;
    });
    _updatePipModeInJs();
  }

  Future<void> _initServer() async {
    if (!mounted) return;
    final session = context.read<HomeProvider>().getSession(widget.scanId);
    final modelPath = session?.modelPath;
    final camerasPath = session?.camerasPath;

    context.read<ViewerProvider>().loadModel(
      modelPath,
      camerasPath: camerasPath,
    );

    if (modelPath == null) {
      context.read<ViewerProvider>().onViewerStatus('모델 경로가 없습니다', isError: true);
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
      context.read<ViewerProvider>().onViewerStatus('모델 파일을 찾을 수 없습니다: $modelPath', isError: true);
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
      context.read<ViewerProvider>().onViewerStatus('로컬 서버 시작 실패: $e', isError: true);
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

  void _syncTheme() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    _webController?.evaluateJavascript(
      source: "window.setTheme && window.setTheme('${dark ? 'dark' : 'light'}');",
    );
  }

  // Flutter 헤더는 WebView 위에 겹쳐진다. 실제 배치 결과를 웹 나침반에 전달한다.
  void _syncPipCompassAnchor() {
    if (!mounted || !_isPipExpanded) return;
    final header = _pipHeaderKey.currentContext?.findRenderObject();
    final viewport = _webViewKey.currentContext?.findRenderObject();
    if (header is! RenderBox || viewport is! RenderBox ||
        !header.hasSize || !viewport.hasSize || viewport.size.isEmpty) {
      return;
    }
    final origin = viewport.localToGlobal(Offset.zero);
    final headerOrigin = header.localToGlobal(Offset.zero) - origin;
    // 닫기 버튼(42dp)의 가로 중앙에 맞추고, 헤더 아래 8dp 간격을 둔다.
    final centerX = headerOrigin.dx + header.size.width - 21;
    final top = headerOrigin.dy + header.size.height + GeckoDimensions.sm;
    _webController?.evaluateJavascript(
      source: 'window.setPipCompassAnchor && window.setPipCompassAnchor('
          '$centerX, $top, ${viewport.size.width}, ${viewport.size.height});',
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
    if (_isPipExpanded) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncPipCompassAnchor());
    }

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: Stack(
        children: [
          // 1. 메인 WebView (3D Viewer)
          if (_serverPort != null)
            InAppWebView(
              key: _webViewKey,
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
                      if (!_waypointsFetched && provider.isModelLoaded && !msg.contains('이동')) {
                        _waypointsFetched = true;
                        Future.delayed(const Duration(milliseconds: 400), () {
                          _loadWaypoints();
                          _syncViewMode();
                        });
                      }
                    }
                  },
                );
                controller.addJavaScriptHandler(
                  handlerName: 'pipStateChanged',
                  callback: (args) {
                    if (!mounted) return;
                    final arg = args.isNotEmpty ? args.first : null;
                    if (arg is Map) {
                      final mode = arg['mode']?.toString();
                      setState(() {
                        if (mode == 'off') {
                          _isPipVisible = false;
                          _isPipExpanded = false;
                        } else if (mode == 'mini') {
                          _isPipVisible = true;
                          _isPipExpanded = false;
                        } else if (mode == 'full') {
                          _isPipVisible = true;
                          _isPipExpanded = true;
                        }
                      });
                    }
                  },
                );
              },
              onLoadStop: (controller, url) {
                _syncTheme();
                _syncPipCompassAnchor();
              },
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

          // 2. 상단 UI 바 (전체화면 도면 뷰 모드일 때는 전용 도면 헤더 바 표시)
          Positioned(
            top: topInset + GeckoDimensions.sm,
            left: GeckoDimensions.md,
            right: GeckoDimensions.md,
            child: _isPipExpanded
                ? Row(
                    key: _pipHeaderKey,
                    children: [
                      _RoundButton(
                        icon: Icons.fullscreen_exit,
                        tooltip: '도면 축소',
                        onTap: _togglePipExpand,
                      ),
                      const SizedBox(width: GeckoDimensions.sm),
                      const Expanded(child: _TitleCard(title: '도면 뷰 (Top-View)')),
                      const SizedBox(width: GeckoDimensions.sm),
                      _RoundButton(
                        icon: Icons.close,
                        tooltip: '도면 닫기',
                        onTap: _togglePipVisibility,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      _RoundButton(
                        icon: Icons.arrow_back,
                        tooltip: '뒤로',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: GeckoDimensions.sm),
                      const Expanded(child: _TitleCard(title: '3D 뷰어')),
                      const SizedBox(width: GeckoDimensions.sm),

                      // 지도 버튼: PIP 도면 On/Off 전용 토글
                      _RoundButton(
                        icon: _isPipVisible ? Icons.map : Icons.map_outlined,
                        tooltip: 'PIP 도면 On/Off',
                        iconColor: _isPipVisible ? (dark ? GeckoColors.secondaryLight : GeckoColors.primary) : null,
                        onTap: _togglePipVisibility,
                      ),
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

          // 3. 상태 카드 (로드 중/오류)
          if (showStatus)
            Positioned(
              top: topInset + 64,
              left: GeckoDimensions.md,
              right: GeckoDimensions.md,
              child: _StatusCard(
                message: provider.errorMessage ?? provider.statusMessage ?? '뷰어 준비 중...',
                isError: provider.errorMessage != null,
              ),
            ),

          // 4. 메인 공간 모드 전환 (_ModeToggle) - 전체화면 도면 모드가 아닐 때만 표시
          if (provider.isModelLoaded && provider.errorMessage == null && !_isPipExpanded)
            Positioned(
              top: topInset + 64,
              left: 0,
              right: 0,
              child: Center(
                child: _ModeToggle(mode: _viewMode, onChanged: _setViewMode),
              ),
            ),

          // 5. 하단 촬영 지점 슬라이더 - 전체화면 도면 모드가 아닐 때만 표시
          if (_waypoints.isNotEmpty && !_isPipExpanded)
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

class _WaypointRef {
  final int index;
  final String id;

  const _WaypointRef({required this.index, required this.id});
}

BoxDecoration _cardDecoration(
    BuildContext context, {
      double radius = GeckoDimensions.radiusMd,
    }) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: Theme.of(context).colorScheme.surface.withValues(alpha: dark ? 0.92 : 0.96),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: dark ? GeckoColors.darkDivider : GeckoColors.border,
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    this.iconColor,
    this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color? iconColor;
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
            child: Icon(
              icon,
              size: 20,
              color: iconColor ?? Theme.of(context).colorScheme.onSurface,
            ),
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
        horizontal: GeckoDimensions.md,
        vertical: GeckoDimensions.sm + 2,
      ),
      decoration: _cardDecoration(context),
      child: Row(
        children: [
          if (isError)
            const Icon(Icons.error_outline, size: 18, color: GeckoColors.error)
          else
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: GeckoColors.secondary,
              ),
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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? GeckoColors.surface : cs.onSurface,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: selected ? GeckoColors.surface : cs.onSurface,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: _cardDecoration(context, radius: GeckoDimensions.radiusFull),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item('walk', Icons.directions_walk, '걷기'),
          item('drone', Icons.flight_outlined, '드론'),
          item('free', Icons.threed_rotation, '자유'),
        ],
      ),
    );
  }
}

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
      padding: const EdgeInsets.fromLTRB(
        GeckoDimensions.sm,
        GeckoDimensions.sm,
        GeckoDimensions.sm,
        GeckoDimensions.xs,
      ),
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
                    Text('촬영 지점', style: TextStyle(color: muted, fontSize: 12)),
                    Text(
                      index < 0 ? ' $total곳' : '${current + 1} / $total',
                      style: TextStyle(
                        color: cs.onSurface,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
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
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                    ),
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
