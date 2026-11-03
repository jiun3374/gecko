import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../services/local_viewer_server.dart';
import '../../services/media_service.dart';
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

  // ───── 임시 웨이포인트 테스트 UI (thinning은 Flutter에서) ─────
  // viewer.html: getWaypoints() pull → 균일 thinning → moveToWaypointIndex()
  static const int _waypointTargetCount = 24; // 추려낼 목표 개수
  List<_WaypointRef> _waypoints = [];
  int _currentWaypoint = -1;
  bool _waypointsFetched = false;

  /// 'walk'(걷기, 서버 views.start 사진 자리에서 시작) | 'free'(자유 시점: 제한 없이 회전·확대·이동).
  String _viewMode = 'walk';

  bool _isPipVisible = false; // PIP 창 On/Off 여부
  bool _isPipExpanded = false; // PIP 창 전체 화면 확장 여부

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
    // 뷰어에서만 가로 보기 허용(자동 회전 또는 상단 버튼)
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    Future.microtask(_initServer);
  }

  // PIP JS 전달 helper
  void _updatePipModeInJs() {
    final mode = !_isPipVisible ? 'off' : (_isPipExpanded ? 'full' : 'mini');
    _webController?.evaluateJavascript(
      source: "window.setPipMode && window.setPipMode('$mode');",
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
    setState(() => _isPipExpanded = !_isPipExpanded);
    _updatePipModeInJs();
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
    // 닫기 버튼(44dp)의 가로 중앙에 맞추고, 헤더 아래 8dp 간격을 둔다.
    final centerX = headerOrigin.dx + header.size.width - 22;
    final top = headerOrigin.dy + header.size.height + GeckoDimensions.sm;
    _webController?.evaluateJavascript(
      source: 'window.setPipCompassAnchor && window.setPipCompassAnchor('
          '$centerX, $top, ${viewport.size.width}, ${viewport.size.height});',
    );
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
    setState(() => _viewMode = mode == 'drone' ? 'free' : mode);
  }

  void _setViewMode(String mode) {
    setState(() => _viewMode = mode);
    _webController?.evaluateJavascript(
      source: "window.setViewMode && window.setViewMode('$mode');",
    );
  }

  @override
  void dispose() {
    // 뷰어를 나가면 앱은 다시 세로 고정
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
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

  final _dockKey = GlobalKey();
  double _lastInset = -1;

  /// 로드 직후 진단 문구를 8초 동안 보여준다
  bool _infoVisible = false;
  String? _infoShown;

  /// 조작 패널 높이를 뷰어에 알려 조이스틱·안내를 그 위에 둔다.
  void _syncControlInsets() {
    if (!mounted) return;
    final box = _dockKey.currentContext?.findRenderObject() as RenderBox?;
    final pad = MediaQuery.of(context).padding;
    final bottom = (box?.size.height ?? 0) + pad.bottom + GeckoDimensions.md;
    if ((bottom - _lastInset).abs() < 1) return;
    _lastInset = bottom;
    _webController?.evaluateJavascript(
      source: 'window.setControlInsets && window.setControlInsets($bottom, ${pad.left});',
    );
  }

  /// 가로/세로 보기 전환(자동 회전이 꺼져 있어도 동작).
  void _toggleOrientation() {
    final landscape = MediaQuery.of(context).orientation == Orientation.landscape;
    SystemChrome.setPreferredOrientations(landscape
        ? const [DeviceOrientation.portraitUp]
        : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    _lastInset = -1;
  }

  bool _savingPly = false;

  /// 보고 있는 모델(PLY)을 폰의 Download/Gecko 폴더로 복사한다. PC로 옮기거나 다른 뷰어에서 열 때.
  Future<void> _savePly() async {
    final session = context.read<HomeProvider>().getSession(widget.scanId);
    final path = session?.modelPath;
    final messenger = ScaffoldMessenger.of(context);
    if (path == null || !File(path).existsSync()) {
      messenger.showSnackBar(const SnackBar(content: Text('저장할 모델 파일이 없어요')));
      return;
    }
    final t = session!.createdAt;
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}';
    final fileName = 'gecko_${session.name}_$stamp.ply';
    setState(() => _savingPly = true);
    try {
      final where = await MediaService().saveToDownloads(path, fileName: fileName);
      messenger.showSnackBar(SnackBar(content: Text('저장했어요: $where')));
    } on MediaSaveException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('저장 실패: ${e.message}')));
    } finally {
      if (mounted) setState(() => _savingPly = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ViewerProvider>();
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final mq = MediaQuery.of(context);
    final pad = mq.padding;
    final landscape = mq.orientation == Orientation.landscape;
    final showStatus = !provider.isModelLoaded || provider.errorMessage != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncControlInsets();
      _syncPipCompassAnchor();
    });
    final info = provider.loadInfo;
    if (info != null && info != _infoShown) {
      _infoShown = info;
      _infoVisible = true;
      Future.delayed(const Duration(seconds: 8), () {
        if (mounted) setState(() => _infoVisible = false);
      });
    }

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: Stack(
        children: [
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

          // 상단: 뒤로 · (빈 공간) · 도면 · PLY 저장 · 가로/세로. 제목 카드·축 보정은 뺐다(모델을 가림).
          // 도면 전체 화면일 때는 전용 헤더(축소 · 제목 · 닫기).
          Positioned(
            top: pad.top + GeckoDimensions.sm,
            left: pad.left + GeckoDimensions.md,
            right: pad.right + GeckoDimensions.md,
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
                      Expanded(
                        child: Container(
                          height: 44,
                          alignment: Alignment.center,
                          decoration: _cardDecoration(context, radius: GeckoDimensions.radiusFull),
                          child: Text('도면 뷰 (Top-View)', style: theme.textTheme.titleSmall),
                        ),
                      ),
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
                        icon: Icons.arrow_back_ios_new,
                        tooltip: '뒤로',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const Spacer(),
                      _RoundButton(
                        icon: _isPipVisible ? Icons.map : Icons.map_outlined,
                        tooltip: 'PIP 도면 On/Off',
                        iconColor: _isPipVisible
                            ? (dark ? GeckoColors.secondaryLight : GeckoColors.primary)
                            : null,
                        onTap: _togglePipVisibility,
                      ),
                      const SizedBox(width: GeckoDimensions.sm),
                      _RoundButton(
                        icon: _savingPly ? Icons.hourglass_top : Icons.download,
                        tooltip: 'PLY 파일 저장',
                        onTap: _savingPly ? null : _savePly,
                      ),
                      const SizedBox(width: GeckoDimensions.sm),
                      _RoundButton(
                        icon: landscape
                            ? Icons.stay_current_portrait
                            : Icons.stay_current_landscape,
                        tooltip: landscape ? '세로로 보기' : '가로로 보기',
                        onTap: _toggleOrientation,
                      ),
                    ],
                  ),
          ),

          // 상태 카드 (로드 중·오류). 로드가 끝나면 사라진다.
          if (showStatus)
            Positioned(
              top: pad.top + 64,
              left: pad.left + GeckoDimensions.md,
              right: pad.right + GeckoDimensions.md,
              child: _StatusCard(
                message: provider.errorMessage ??
                    provider.statusMessage ??
                    '뷰어 준비 중...',
                isError: provider.errorMessage != null,
              ),
            ),

          // 로드 진단(방향 출처 · AR 걷기 정합) — 8초
          if (!showStatus && _infoVisible && provider.loadInfo != null && !_isPipExpanded)
            Positioned(
              top: pad.top + 64,
              left: pad.left + GeckoDimensions.md,
              right: pad.right + GeckoDimensions.md,
              child: _StatusCard(message: provider.loadInfo!, isError: false, spinner: false),
            ),

          // 하단 조작 패널: 보기 방식 · 처음 시점 · 촬영 지점 이동 (도면 전체 화면일 때는 숨김)
          if (provider.isModelLoaded && provider.errorMessage == null && !_isPipExpanded)
            Positioned(
              left: pad.left + GeckoDimensions.md,
              right: pad.right + GeckoDimensions.md,
              bottom: pad.bottom + GeckoDimensions.md,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: landscape ? 560 : 520),
                  child: _ControlDock(
                    key: _dockKey,
                    landscape: landscape,
                    mode: _viewMode,
                    onMode: _setViewMode,
                    onReset: () => _webController?.evaluateJavascript(
                      source: 'window.resetCamera && window.resetCamera();',
                    ),
                    waypointIndex: _currentWaypoint,
                    waypointTotal: _waypoints.length,
                    onWaypoint: _goToWaypoint,
                  ),
                ),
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

// ───── 뷰어 오버레이 (앱 플랫 테마, 반투명: 모델이 카드 뒤로 비친다) ─────

/// 뷰어 위 카드. 배경은 서피스 색을 옅게만 깔아(라이트 0.35 / 다크 0.45) 모델을 가리지 않고,
/// 그림자 없이 얇은 보더만 둬서 글자 가독성은 유지한다.
BoxDecoration _cardDecoration(BuildContext context, {double radius = 20}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: Theme.of(context).colorScheme.surface.withValues(alpha: dark ? 0.45 : 0.35),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: (dark ? GeckoColors.darkDivider : GeckoColors.border).withValues(alpha: 0.6),
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, this.onTap, this.iconColor});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: _cardDecoration(context, radius: GeckoDimensions.radiusFull),
            child: Icon(icon, size: 19, color: iconColor ?? Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.message, required this.isError, this.spinner = true});

  final String message;
  final bool isError;
  final bool spinner;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: GeckoDimensions.md, vertical: GeckoDimensions.sm + 2),
      decoration: _cardDecoration(context, radius: GeckoDimensions.radiusLg),
      child: Row(
        children: [
          if (isError)
            const Icon(Icons.error_outline, size: 18, color: GeckoColors.error)
          else if (!spinner)
            const Icon(Icons.info_outline, size: 18, color: GeckoColors.secondary)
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

/// 하단 조작 패널(배경 없음). 세로: [보기 방식 | 처음 시점] / [촬영 지점 이동] 두 줄, 가로: 한 줄.
class _ControlDock extends StatelessWidget {
  const _ControlDock({
    super.key,
    required this.landscape,
    required this.mode,
    required this.onMode,
    required this.onReset,
    required this.waypointIndex,
    required this.waypointTotal,
    required this.onWaypoint,
  });

  final bool landscape;
  final String mode;
  final ValueChanged<String> onMode;
  final VoidCallback onReset;
  final int waypointIndex;
  final int waypointTotal;
  final ValueChanged<int> onWaypoint;

  @override
  Widget build(BuildContext context) {
    final reset = _DockIconButton(
      icon: Icons.center_focus_strong_outlined,
      label: '처음 시점',
      onTap: onReset,
    );
    final toggle = _ModeToggle(mode: mode, onChanged: onMode);
    final scrub = waypointTotal > 0
        ? _WaypointScrubber(index: waypointIndex, total: waypointTotal, onChanged: onWaypoint)
        : null;

    // 배경 없이(투명) 조작 요소만 띄운다 — 모델을 가리지 않게
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: landscape
          ? Row(children: [
              toggle,
              const SizedBox(width: 6),
              reset,
              if (scrub != null) ...[
                const _DockDivider(),
                Expanded(child: scrub),
              ],
            ])
          : Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [toggle, const Spacer(), reset]),
              if (scrub != null) ...[
                const SizedBox(height: 4),
                scrub,
              ],
            ]),
    );
  }
}

class _DockDivider extends StatelessWidget {
  const _DockDivider();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 1,
      height: 28,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: dark ? GeckoColors.darkDivider : GeckoColors.divider,
    );
  }
}

class _DockIconButton extends StatelessWidget {
  const _DockIconButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: cs.onSurface),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cs.onSurface)),
          ]),
        ),
      ),
    );
  }
}

/// 걷기 / 자유 시점 전환. 선택된 쪽이 차콜(다크는 블루) 알약으로 미끄러진다.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.mode, required this.onChanged});

  final String mode;
  final ValueChanged<String> onChanged;

  static const double _w = 78;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? GeckoColors.secondary : GeckoColors.primary;
    final track =
        (dark ? GeckoColors.darkSurfaceVariant : GeckoColors.surfaceVariant).withValues(alpha: 0.55);
    final walk = mode == 'walk';

    Widget item(String value, IconData icon, String label) {
      final on = mode == value;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: on ? null : () => onChanged(value),
        child: SizedBox(
          width: _w,
          height: 36,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 16, color: on ? GeckoColors.surface : cs.onSurface),
            const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: on ? GeckoColors.surface : cs.onSurface,
                )),
          ]),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: Stack(children: [
        AnimatedPositioned(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          left: walk ? 0 : _w,
          top: 0,
          bottom: 0,
          width: _w,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
            ),
          ),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          item('walk', Icons.directions_walk, '걷기'),
          item('free', Icons.threed_rotation, '자유'),
        ]),
      ]),
    );
  }
}

/// 촬영 지점 이동: ‹ 슬라이더 › + 'N / M'
class _WaypointScrubber extends StatelessWidget {
  const _WaypointScrubber({required this.index, required this.total, required this.onChanged});

  final int index;
  final int total;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final current = index.clamp(0, total - 1);
    return Row(children: [
      IconButton(
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.chevron_left),
        color: cs.onSurface,
        tooltip: '이전 지점',
        onPressed: index > 0 ? () => onChanged(index - 1) : null,
      ),
      Expanded(
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            activeTrackColor: GeckoColors.secondary,
            inactiveTrackColor: dark ? GeckoColors.darkDivider : GeckoColors.divider,
            thumbColor: GeckoColors.secondary,
            overlayColor: GeckoColors.secondary.withValues(alpha: 0.12),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: current.toDouble(),
            min: 0,
            max: total > 1 ? (total - 1).toDouble() : 1,
            divisions: total > 1 ? total - 1 : null,
            onChanged: total > 1 ? (v) => onChanged(v.round()) : null,
          ),
        ),
      ),
      SizedBox(
        width: 44,
        child: Text(
          index < 0 ? '$total곳' : '${current + 1}/$total',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: cs.onSurface),
        ),
      ),
      IconButton(
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.chevron_right),
        color: cs.onSurface,
        tooltip: '다음 지점',
        onPressed: index < total - 1 ? () => onChanged(index + 1) : null,
      ),
    ]);
  }
}
