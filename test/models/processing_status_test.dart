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

  test('학습 미리보기(preview) 파싱 — 서버 9/30 형식', () {
    final s = ProcessingStatusResponse.fromJson({
      'job_id': 'j6',
      'status': 'running',
      'preview': {
        'step': 3000,
        'total': 15000,
        'index': 4,
        'splat_count': 200000,
        'url': '/jobs/j6/preview?step=3000',
        'views_url': '/jobs/j6/views',
        'steps': [
          {'step': 300, 'url': '/jobs/j6/preview?step=300'},
          {'step': 750, 'url': '/jobs/j6/preview?step=750'},
          {'step': 1500, 'url': '/jobs/j6/preview?step=1500'},
          {'step': 3000, 'url': '/jobs/j6/preview?step=3000'},
        ],
      },
    });
    final p = s.preview!;
    expect(p.step, 3000);
    expect(p.index, 4);
    expect(p.ratio, closeTo(0.2, 1e-9));
    expect(p.url, '/jobs/j6/preview?step=3000');
    expect(p.viewsUrl, '/jobs/j6/views');
    expect(p.stepCount, 4);
    expect(ProcessingStatusResponse.fromJson({'job_id': 'j7', 'status': 'running', 'preview': null}).preview, isNull);
  });
}
