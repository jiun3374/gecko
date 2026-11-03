import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/local_viewer_server.dart';

void main() {
  test('뷰어는 스캔 폴더의 room 및 poses 파일을 제공하지 않는다', () async {
    final dir = await Directory.systemTemp.createTemp('lvs');
    addTearDown(() => dir.delete(recursive: true));
    final cameras = File('${dir.path}/cameras.json')..writeAsStringSync('[]');
    for (final name in ['room.json', 'poses.json', 'views.json']) {
      File('${dir.path}/$name').writeAsStringSync('{}');
    }
    final server = LocalViewerServer()..camerasPath = cameras.path;
    final port = await server.start();
    addTearDown(server.stop);
    final client = HttpClient();
    addTearDown(client.close);
    for (final entry in {'room.json': 404, 'poses.json': 404, 'views.json': 200}.entries) {
      final response = await (await client.get('127.0.0.1', port, '/${entry.key}')).close();
      await response.drain<void>();
      expect(response.statusCode, entry.value, reason: entry.key);
    }
  });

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
