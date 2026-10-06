import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;

/// localhost에 임의 포트로 떠서 WebView 뷰어가 필요한 자원을 서빙:
///  - GET /              → viewer.html (asset)
///  - GET /viewer.html   → 위와 동일
///  - GET /lib/<name>    → assets/web/lib/<name>
///  - GET /model.ply     → 현재 [plyPath] 파일 stream
///  - GET /cameras.json  → 현재 [camerasPath] 파일 stream (없으면 404)
///  - GET /views.json    → cameras.json 옆의 views.json (없으면 404)
///
/// base64 data URL로 통째 IPC 전달하던 옛 방식 대비:
///  • 큰 PLY (수백 MB) 도 메모리에 안 띄움 (stream)
///  • UI 쓰레드 freeze 없음
///  • WebView origin이 http://localhost이라 importmap/fetch가 file:// 제약 무관
class LocalViewerServer {
  /// 교차 출처 격리(crossOriginIsolated) — 뷰어의 splat 정렬 워커가 SharedArrayBuffer로
  /// 메모리를 공유해 매 프레임 복사를 줄인다. 모든 자원이 같은 localhost라 영향 없음.
  static const _isolationHeaders = {
    'cross-origin-opener-policy': 'same-origin',
    'cross-origin-embedder-policy': 'require-corp',
  };

  HttpServer? _server;
  String? plyPath;
  String? camerasPath;

  int? get port => _server?.port;
  String? get baseUrl =>
      _server == null ? null : 'http://localhost:${_server!.port}';

  Future<int> start() async {
    if (_server != null) return _server!.port;
    final handler = const shelf.Pipeline().addHandler(_handle);
    _server = await shelf_io.serve(handler, InternetAddress.loopbackIPv4, 0);
    return _server!.port;
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    if (s != null) {
      await s.close(force: true);
    }
  }

  Future<shelf.Response> _handle(shelf.Request req) async {
    final p = req.url.path;
    if (p.isEmpty || p == 'viewer.html') {
      return _serveAsset('assets/web/viewer.html', 'text/html; charset=utf-8');
    }
    if (p.startsWith('lib/')) {
      // assets/web/lib/<name>
      final assetPath = 'assets/web/$p';
      final ext = p.endsWith('.js') ? 'application/javascript' : null;
      return _serveAsset(assetPath, ext ?? 'application/octet-stream');
    }
    if (p == 'model.ply') {
      return _serveFile(plyPath, 'application/octet-stream');
    }
    if (p == 'cameras.json') {
      return _serveFile(camerasPath, 'application/json; charset=utf-8');
    }
    if (p == 'views.json' || p == 'poses.json' || p == 'room.json') {
      // cameras.json 옆(스캔 폴더)에 있는 파일. poses·room 은 AR 촬영 때 앱이 쓴다(걷기 바닥·벽 충돌).
      final c = camerasPath;
      final f = c == null ? null : '${c.substring(0, c.lastIndexOf('/') + 1)}$p';
      return _serveFile(f, 'application/json; charset=utf-8');
    }
    return shelf.Response.notFound('not found: $p');
  }

  Future<shelf.Response> _serveAsset(
    String assetPath,
    String contentType,
  ) async {
    try {
      final data = await rootBundle.load(assetPath);
      return shelf.Response.ok(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        headers: {
          'content-type': contentType,
          'cache-control': 'no-cache',
          ..._isolationHeaders,
        },
      );
    } catch (e) {
      return shelf.Response.notFound('asset not found: $assetPath ($e)');
    }
  }

  Future<shelf.Response> _serveFile(String? path, String contentType) async {
    if (path == null) return shelf.Response.notFound('path not set');
    final file = File(path);
    if (!await file.exists())
      return shelf.Response.notFound('file missing: $path');
    final size = await file.length();
    return shelf.Response.ok(
      file.openRead(),
      headers: {
        'content-type': contentType,
        'content-length': size.toString(),
        'cache-control': 'no-cache',
        'accept-ranges': 'bytes',
        ..._isolationHeaders,
      },
    );
  }
}
