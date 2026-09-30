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
}
