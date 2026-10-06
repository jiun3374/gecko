import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/local_viewer_server.dart';

void main() {
  test('모델 응답에 교차 출처 격리 헤더(COOP/COEP)가 붙는다 — 뷰어 정렬 워커 공유 메모리용', () async {
    final dir = await Directory.systemTemp.createTemp('lvs');
    addTearDown(() => dir.delete(recursive: true));
    final ply = File('${dir.path}/model.ply')..writeAsBytesSync([1, 2, 3]);

    final server = LocalViewerServer()..plyPath = ply.path;
    final port = await server.start();
    addTearDown(server.stop);

    final client = HttpClient();
    addTearDown(client.close);
    final res =
        await (await client.get('127.0.0.1', port, '/model.ply')).close();
    await res.drain<void>();

    expect(res.statusCode, 200);
    expect(res.headers.value('cross-origin-opener-policy'), 'same-origin');
    expect(res.headers.value('cross-origin-embedder-policy'), 'require-corp');
  });
}
