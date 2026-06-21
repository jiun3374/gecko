import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/models/project_status.dart';
import 'package:gecko/repositories/project_repository.dart';

ProjectProvider _provider() =>
    ProjectProvider(repo: ProjectRepository(db: FakeFirebaseFirestore()))
      ..bindUser('u');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('inProgressProjects filters by status', () async {
    final p = _provider();
    final a = await p.createProject('A');
    await p.createProject('B');
    await p.updateProjectStatus(a, ProjectStatus.completed);
    expect(p.inProgressProjects.length, 1);
    expect(p.inProgressProjects.first.name, 'B');
  });

  test('updateProjectInfo persists fields', () async {
    final p = _provider();
    final id = await p.createProject('A');
    await p.updateProjectInfo(id, ownerName: '발주처', contractNo: 'C-1');
    expect(p.getProject(id)!.ownerName, '발주처');
    expect(p.getProject(id)!.contractNo, 'C-1');
  });

  test('recentActivity returns capped list', () async {
    final p = _provider();
    await p.createProject('A');
    await p.createProject('B');
    final feed = p.recentActivity(limit: 1);
    expect(feed.length, 1);
  });
}
