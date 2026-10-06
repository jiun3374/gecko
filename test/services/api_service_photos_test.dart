import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/api_service.dart';

/// 실제 네트워크 대신 요청을 기록하고 job_id를 돌려주는 어댑터.
class RecordingAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    await requestStream?.drain<void>();
    return ResponseBody.fromString(
      jsonEncode({'job_id': 'job_test'}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('api'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('사진 업로드는 POST /jobs/images, files 필드 N개 (서버 gs_docker 계약)', () async {
    final paths = [
      for (var i = 1; i <= 2; i++)
        (File('${dir.path}/photo_00$i.jpg')..writeAsBytesSync([i])).path,
    ];
    final adapter = RecordingAdapter();
    final api = ApiService(baseUrl: 'https://example.test', adapter: adapter);

    final id = await api.createJobFromPhotos(photoPaths: paths);

    expect(id, 'job_test');
    final req = adapter.requests.single;
    expect(req.method, 'POST');
    expect(req.path, '/jobs/images');
    final form = req.data as FormData;
    expect(form.files.map((e) => e.key), ['files', 'files']);
    expect(form.files.map((e) => e.value.filename), [
      'photo_001.jpg',
      'photo_002.jpg',
    ]);
    expect(
      form.fields.map((e) => e.key),
      containsAll(['trainer', 'iterations']),
    );
  });

  test('영상 업로드는 그대로 POST /jobs, file 필드 1개', () async {
    final video = (File('${dir.path}/video.mp4')..writeAsBytesSync([1])).path;
    final adapter = RecordingAdapter();
    final api = ApiService(baseUrl: 'https://example.test', adapter: adapter);

    await api.createJobFromVideo(videoPath: video);

    final req = adapter.requests.single;
    expect(req.path, '/jobs');
    expect((req.data as FormData).files.single.key, 'file');
  });
}
