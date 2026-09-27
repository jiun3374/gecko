// test/services/batch_uploader_test.dart
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/services/batch_uploader.dart';

DioException http(int status) => DioException(
      requestOptions: RequestOptions(path: '/x'),
      response: Response(requestOptions: RequestOptions(path: '/x'), statusCode: status),
      type: DioExceptionType.badResponse,
    );

DioException network() => DioException(
      requestOptions: RequestOptions(path: '/x'),
      type: DioExceptionType.connectionError,
    );

class FakeUploadApi implements ScanUploadApi {
  int createCalls = 0;
  final batches = <List<String>>[];
  Set<String> received = {};
  String? poses;
  int? processedIterations;
  int maxBatch = 1 << 30; // 이보다 크면 413
  final failures = <DioException>[]; // uploadPhotoBatch에서 순서대로 던짐
  int badRequestOn = -1;

  @override
  Future<String> createScan() async {
    createCalls++;
    return 'scan_new';
  }

  @override
  Future<void> uploadPhotoBatch(String scanId, List<String> photoPaths) async {
    if (photoPaths.length > maxBatch) throw http(413);
    if (failures.isNotEmpty) throw failures.removeAt(0);
    if (batches.length == badRequestOn) throw http(400);
    batches.add(photoPaths);
  }

  DioException? receivedError;

  @override
  Future<Set<String>> getReceivedFiles(String scanId) async {
    if (receivedError != null) throw receivedError!;
    return received;
  }

  @override
  Future<void> uploadPoses(String scanId, String posesPath) async =>
      poses = posesPath;

  @override
  Future<void> startProcessing(String scanId, {required int iterations}) async =>
      processedIterations = iterations;
}

List<String> paths(int n) => [
      for (var i = 1; i <= n; i++)
        '/d/photo_${i.toString().padLeft(3, '0')}.jpg'
    ];

void main() {
  late FakeUploadApi api;
  late List<Duration> delays;
  late BatchUploader uploader;

  setUp(() {
    api = FakeUploadApi();
    delays = [];
    uploader = BatchUploader(api: api, delay: (d) async => delays.add(d));
  });

  test('새 업로드: 20장씩, 진행률, poses, 처리 시작', () async {
    final progress = <String>[];
    String? created;
    final id = await uploader.upload(
      photoPaths: paths(45),
      posesPath: '/d/poses.json',
      iterations: 15000,
      onScanCreated: (s) => created = s,
      onProgress: (d, t) => progress.add('$d/$t'),
    );
    expect(id, 'scan_new');
    expect(created, 'scan_new');
    expect(api.batches.map((b) => b.length), [20, 20, 5]);
    expect(progress, ['0/45', '20/45', '40/45', '45/45']);
    expect(api.poses, '/d/poses.json');
    expect(api.processedIterations, 15000);
  });

  test('이어 올리기: 서버가 받은 파일은 건너뛴다', () async {
    api.received = {for (final p in paths(25)) p.split('/').last};
    final progress = <String>[];
    final id = await uploader.upload(
      existingScanId: 'scan_old',
      photoPaths: paths(45),
      iterations: 15000,
      onProgress: (d, t) => progress.add('$d/$t'),
    );
    expect(id, 'scan_old');
    expect(api.createCalls, 0);
    expect(api.batches.expand((b) => b).length, 20);
    expect(api.batches.first.first, '/d/photo_026.jpg');
    expect(progress.first, '25/45');
    expect(progress.last, '45/45');
  });

  test('서버가 옛 스캔을 잃었으면(404) 새 스캔으로 처음부터 올린다', () async {
    api.receivedError = http(404);
    String? created;
    final id = await uploader.upload(
      existingScanId: 'scan_gone',
      photoPaths: paths(3),
      iterations: 1,
      onScanCreated: (s) => created = s,
    );
    expect(id, 'scan_new');
    expect(created, 'scan_new');
    expect(api.batches.expand((b) => b).length, 3);
  });

  test('네트워크·5xx는 1s, 2s 백오프로 재시도', () async {
    api.failures.addAll([network(), http(503)]);
    await uploader.upload(photoPaths: paths(3), iterations: 1);
    expect(api.batches.length, 1);
    expect(delays, [const Duration(seconds: 1), const Duration(seconds: 2)]);
  });

  test('재시도 3번 넘게 실패하면 에러', () async {
    api.failures.addAll([network(), network(), network(), network()]);
    await expectLater(
        uploader.upload(photoPaths: paths(3), iterations: 1),
        throwsA(isA<DioException>()));
    expect(delays.length, 3);
  });

  test('413이면 배치를 절반으로 줄인다', () async {
    api.maxBatch = 8;
    await uploader.upload(photoPaths: paths(20), iterations: 1);
    expect(api.batches.map((b) => b.length), [5, 5, 5, 5]);
  });

  test('1장에서도 413이면 에러', () async {
    api.maxBatch = 0;
    await expectLater(
        uploader.upload(photoPaths: paths(2), iterations: 1),
        throwsA(isA<DioException>()));
  });

  test('400은 재시도 없이 바로 에러', () async {
    api.badRequestOn = 0;
    await expectLater(
        uploader.upload(photoPaths: paths(2), iterations: 1),
        throwsA(isA<DioException>()));
    expect(delays, isEmpty);
  });
}
