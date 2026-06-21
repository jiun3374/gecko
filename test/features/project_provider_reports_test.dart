import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/models/alert_target.dart';
import 'package:gecko/models/project_alert.dart';
import 'package:gecko/models/report.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('report add/find/remove + alert + history', () async {
    final p = ProjectProvider();
    final id = await p.createProject('A');
    await p.addReport(
        id,
        Report(
            id: 'r1',
            projectId: id,
            title: '진행',
            type: 't',
            format: 'PDF',
            authorName: 'x',
            includePhotos: false,
            summary: 's',
            createdAt: DateTime(2025, 6, 1)));
    expect(p.findReport(id, 'r1')!.title, '진행');
    await p.sendAlert(
        id,
        ProjectAlert(
            id: 'a1',
            projectId: id,
            stageName: '골조',
            target: AlertTarget.client,
            message: 'm',
            sentAt: DateTime(2025, 6, 2)));
    expect(p.commsHistory(id).length, 2);
    expect(p.commsHistory(id).first.at, DateTime(2025, 6, 2));
    await p.removeReport(id, 'r1');
    expect(p.findReport(id, 'r1'), isNull);
  });
}
