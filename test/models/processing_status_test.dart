import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/processing_status.dart';

void main() {
  test('viewpoints_url을 그대로, 없으면 mobile_bins_url/viewpoints.json으로', () {
    final a = ProcessingStatusResponse.fromJson({
      'job_id': 'j1',
      'status': 'completed',
      'model_url': '/jobs/j1/model',
      'cameras_url': '/jobs/j1/cameras',
      'viewpoints_url': '/jobs/j1/viewpoints',
    });
    expect(a.camerasUrl, '/jobs/j1/cameras');
    expect(a.viewpointsUrl, '/jobs/j1/viewpoints');

    final b = ProcessingStatusResponse.fromJson({
      'job_id': 'j2',
      'status': 'completed',
      'mobile_bins_url': '/jobs/j2/viewer-files',
    });
    expect(b.viewpointsUrl, '/jobs/j2/viewer-files/viewpoints.json');

    final c = ProcessingStatusResponse.fromJson({'job_id': 'j3', 'status': 'queued'});
    expect(c.viewpointsUrl, isNull);
    expect(c.message, isNull);
  });
}
