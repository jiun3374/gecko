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
                      context
                          .read<ViewerProvider>()
                          .onViewerStatus(msg, isError: isError);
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
        ],
      ),
    );
  }
}
