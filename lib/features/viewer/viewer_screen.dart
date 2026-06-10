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
  int _totalWaypointCount = 0; // thinning 전 원본 개수 (라벨용)
  int _currentWaypoint = -1;
  bool _waypointsFetched = false;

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
        _totalWaypointCount = all.length;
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

  @override
  void dispose() {
    _server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ViewerProvider>();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('3D 뷰어'),
        actions: [
          IconButton(
            icon: const Icon(Icons.route),
            tooltip: '웨이포인트 불러오기',
            onPressed: _loadWaypoints,
          ),
          IconButton(
            icon: const Icon(Icons.restart_alt),
            tooltip: '카메라 리셋',
            onPressed: () {
              _webController?.evaluateJavascript(
                source: 'window.resetCamera && window.resetCamera();',
              );
            },
          ),
        ],
      ),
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
                          _loadWaypoints,
                        );
                      }
                    }
                  },
                );
              },
              onConsoleMessage: (controller, msg) {
                debugPrint('[WebView] ${msg.message}');
              },
            )
          else
            Container(
              color: const Color(0xFF1A1A2E),
              child: const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            ),

          // 상단 상태 패널 (디버그용, 모델 로드 완료되면 자동 숨김)
          if (!provider.isModelLoaded || provider.errorMessage != null)
            Positioned(
              top: 90,
              left: GeckoDimensions.md,
              right: GeckoDimensions.md,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (provider.errorMessage != null
                          ? GeckoColors.error
                          : Colors.black)
                      .withValues(alpha: 0.75),
                  borderRadius:
                      BorderRadius.circular(GeckoDimensions.radiusSm),
                ),
                child: Text(
                  provider.errorMessage ??
                      provider.statusMessage ??
                      '뷰어 준비 중...',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ),

          // 하단 웨이포인트 컨트롤 (임시 테스트 UI)
          if (_waypoints.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  GeckoDimensions.md,
                  10,
                  GeckoDimensions.md,
                  MediaQuery.of(context).padding.bottom + 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(GeckoDimensions.radiusMd),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '웨이포인트 ${_currentWaypoint + 1} / ${_waypoints.length}'
                      '  (원본 $_totalWaypointCount개 추림)',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                      ),
                    ),
                    Slider(
                      value: _currentWaypoint
                          .clamp(0, _waypoints.length - 1)
                          .toDouble(),
                      min: 0,
                      max: (_waypoints.length - 1).toDouble(),
                      divisions: _waypoints.length > 1
                          ? _waypoints.length - 1
                          : null,
                      activeColor: GeckoColors.primary,
                      onChanged: (v) => _goToWaypoint(v.round()),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.skip_previous,
                              color: Colors.white),
                          tooltip: '이전',
                          onPressed: _currentWaypoint > 0
                              ? () => _goToWaypoint(_currentWaypoint - 1)
                              : null,
                        ),
                        IconButton(
                          icon: const Icon(Icons.skip_next,
                              color: Colors.white),
                          tooltip: '다음',
                          onPressed:
                              _currentWaypoint < _waypoints.length - 1
                                  ? () => _goToWaypoint(_currentWaypoint + 1)
                                  : null,
                        ),
                      ],
                    ),
                  ],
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
