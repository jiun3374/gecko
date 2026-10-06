import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/alert_target.dart';
import 'package:gecko/models/project.dart';
import 'package:gecko/models/project_alert.dart';
import 'package:gecko/models/report.dart';

void main() {
  test('alert target parse/label', () {
    expect(AlertTarget.client.label, '고객');
    expect(alertTargetFromName('all'), AlertTarget.all);
    expect(alertTargetFromName(null), AlertTarget.all);
  });

  test('project reports/alerts round-trip', () {
    final p = Project(
        id: 'p',
        name: 'n',
        createdAt: DateTime(2025, 1, 1),
        reports: [
          Report(
              id: 'r1',
              projectId: 'p',
              title: '진행 현황 보고서',
              type: '진행 현황',
              format: 'PDF',
              authorName: '홍길동',
              includePhotos: true,
              summary: '요약',
              createdAt: DateTime(2025, 6, 10))
        ],
        alerts: [
          ProjectAlert(
              id: 'a1',
              projectId: 'p',
              stageName: '골조 공사',
              target: AlertTarget.client,
              message: '검수 요청',
              sentAt: DateTime(2025, 6, 10))
        ]);
    final back = Project.fromJson(p.toJson());
    expect(back.reports.first.title, '진행 현황 보고서');
    expect(back.reports.first.includePhotos, true);
    expect(back.alerts.first.target, AlertTarget.client);
  });
}
