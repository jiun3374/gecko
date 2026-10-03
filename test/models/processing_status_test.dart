import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/processing_status.dart';

void main() {
  test('views_url 파싱 — 없으면 null', () {
    final a = ProcessingStatusResponse.fromJson({
      'job_id': 'j1',
      'status': 'completed',
      'model_url': '/jobs/j1/model',
      'cameras_url': '/jobs/j1/cameras',
      'views_url': '/jobs/j1/views',
    });
    expect(a.camerasUrl, '/jobs/j1/cameras');
    expect(a.viewsUrl, '/jobs/j1/views');

    final c = ProcessingStatusResponse.fromJson({'job_id': 'j3', 'status': 'queued'});
    expect(c.viewsUrl, isNull);
    expect(c.message, isNull);
  });

  test('실패 상태면 message를 실패 이유로 쓴다 (gs_docker 형식)', () {
    final f = ProcessingStatusResponse.fromJson({
      'job_id': 'j4',
      'status': 'failed',
      'message': '위치 계산에 성공한 이미지가 2장뿐입니다.',
    });
    expect(f.isFailed, isTrue);
    expect(f.errorMessage, '위치 계산에 성공한 이미지가 2장뿐입니다.');
    final ok = ProcessingStatusResponse.fromJson({'job_id': 'j5', 'status': 'running', 'message': '학습 중'});
    expect(ok.errorMessage, isNull);
  });

  test('학습 스냅샷 필드', () {
    final s = ProcessingStatusResponse.fromJson({
      'job_id': 'j6',
      'status': 'running',
      'snapshot_url': '/jobs/j6/snapshot',
      'snapshot_iteration': 3000,
    });
    expect(s.snapshotUrl, '/jobs/j6/snapshot');
    expect(s.snapshotIteration, 3000);
  });
}
