import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/models/budget_category.dart';
import 'package:gecko/models/schedule_item.dart';
import 'package:gecko/models/schedule_status.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:gecko/repositories/project_repository.dart';

ProjectProvider _provider() =>
    ProjectProvider(repo: ProjectRepository(db: FakeFirebaseFirestore()))
      ..bindUser('u');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('budget add/replace/remove', () async {
    final p = _provider();
    final id = await p.createProject('A');
    await p.setBudgetCategory(
      id,
      BudgetCategory(name: '전기', spent: 1, total: 2),
    );
    expect(p.getProject(id)!.budgetCategories.length, 1);
    await p.setBudgetCategory(
      id,
      BudgetCategory(name: '전기', spent: 5, total: 2),
      index: 0,
    );
    expect(p.getProject(id)!.budgetCategories.first.spent, 5);
    await p.removeBudgetCategory(id, 0);
    expect(p.getProject(id)!.budgetCategories, isEmpty);
  });

  test('schedule upsert by id', () async {
    final p = _provider();
    final id = await p.createProject('A');
    await p.setScheduleItem(id, ScheduleItem(id: 's1', name: '기초'));
    await p.setScheduleItem(
      id,
      ScheduleItem(id: 's1', name: '기초', status: ScheduleStatus.completed),
    );
    expect(p.getProject(id)!.scheduleItems.length, 1);
    expect(
      p.getProject(id)!.scheduleItems.first.status,
      ScheduleStatus.completed,
    );
  });

  test('seedSampleManagement fills when empty', () async {
    final p = _provider();
    final id = await p.createProject('A');
    await p.seedSampleManagement(id);
    expect(p.getProject(id)!.budgetCategories, isNotEmpty);
    expect(p.getProject(id)!.scheduleItems, isNotEmpty);
    final n = p.getProject(id)!.budgetCategories.length;
    await p.seedSampleManagement(id);
    expect(p.getProject(id)!.budgetCategories.length, n);
  });
}
