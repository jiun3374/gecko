import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../models/processing_status.dart';
import '../../../services/local_viewer_server.dart';

/// 처리 화면의 학습 미리보기: 서버 단계 PLY 를 천천히 돌려 보여준다.
/// [plyPath] 가 바뀌면(새 단계) 같은 시점에서 장면만 바꿔 점점 선명해지게 한다.
class TrainingPreviewView extends StatefulWidget {
  const TrainingPreviewView({
    super.key,
    required this.plyPath,
    required this.preview,
    required this.progress,
  });

  final String plyPath;
  final TrainingPreview? preview;
  final double progress;

  @override
  State<TrainingPreviewView> createState() => _TrainingPreviewViewState();
}

class _TrainingPreviewViewState extends State<TrainingPreviewView> {
  final _server = LocalViewerServer();
  InAppWebViewController? _web;
  int? _port;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _point(widget.plyPath);
    _server.start().then((p) {
      if (mounted) setState(() => _port = p);
    });
  }

  /// 로컬 서버가 이 PLY 와 같은 폴더의 views.json 을 주도록
  void _point(String ply) {
    _server.plyPath = ply;
    final dir = ply.substring(0, ply.lastIndexOf('/') + 1);
    _server.camerasPath = '${dir}cameras.json';
  }

  @override
  void didUpdateWidget(TrainingPreviewView old) {
    super.didUpdateWidget(old);
    if (old.plyPath != widget.plyPath) {
      _point(widget.plyPath);
      // 같은 주소면 웹뷰가 캐시를 쓸 수 있어 단계로 구분
      final v = widget.preview?.step ?? DateTime.now().millisecondsSinceEpoch;
      _web?.evaluateJavascript(
          source: "window.updatePreview && window.updatePreview('/model.ply?v=$v');");
    }
  }

  @override
  void dispose() {
    _server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final p = widget.preview;
    final label = p == null
        ? '학습 미리보기'
        : '학습 미리보기 · ${p.index}/7단계 (${(p.ratio * 100).round()}%)';
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg),
        border: Border.all(color: dark ? GeckoColors.darkDivider : GeckoColors.border),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AspectRatio(
          aspectRatio: 1,
          child: Stack(children: [
            if (_port != null)
              InAppWebView(
                initialUrlRequest: URLRequest(
                    url: WebUri('http://localhost:$_port/viewer.html?mode=preview')),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  transparentBackground: false,
                  supportZoom: false,
                ),
                onWebViewCreated: (c) {
                  _web = c;
                  c.addJavaScriptHandler(
                    handlerName: 'viewerStatus',
                    callback: (args) {
                      final a = args.isNotEmpty ? args.first : null;
                      if (a is Map && (a['message']?.toString() ?? '').contains('완료') && mounted) {
                        setState(() => _loaded = true);
                      }
                    },
                  );
                },
                onLoadStop: (c, _) => c.evaluateJavascript(
                    source: "window.setTheme && window.setTheme('${dark ? 'dark' : 'light'}');"),
              ),
            if (!_loaded)
              const Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: GeckoColors.secondary),
                ),
              ),
          ]),
        ),
        LinearProgressIndicator(
          value: widget.progress.clamp(0.0, 1.0),
          minHeight: 4,
          color: GeckoColors.secondary,
          backgroundColor: GeckoColors.secondary.withValues(alpha: 0.15),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: GeckoDimensions.md, vertical: GeckoDimensions.sm),
          child: Row(children: [
            const Icon(Icons.auto_awesome, size: 16, color: GeckoColors.secondary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            Text('${(widget.progress * 100).round()}%',
                style: const TextStyle(fontSize: 13, color: GeckoColors.textSecondary)),
          ]),
        ),
      ]),
    );
  }
}
