import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/models/budget_category.dart';
import 'package:gecko/repositories/project_repository.dart';

void main() {
  test('create persists to firestore with member; provider sees it', () async {
    final db = FakeFirebaseFirestore();
    final p = ProjectProvider(repo: ProjectRepository(db: db))
      ..bindUser('uidA');
    final id = await p.createProject('현장A');
    await Future.delayed(const Duration(milliseconds: 80));
    final doc = await db.collection('projects').doc(id).get();
    expect((doc.data()!['members'] as List).contains('uidA'), true);
    expect(doc.data()!['name'], '현장A');
    expect(p.getProject(id)?.name, '현장A');
  });

  test('member B sees a shared project after addMember (연결)', () async {
    final db = FakeFirebaseFirestore();
    final repo = ProjectRepository(db: db);
    final a = ProjectProvider(repo: repo)..bindUser('uidA');
    final id = await a.createProject('공유현장');
    await repo.addMember(id, 'uidB');
    final b = ProjectProvider(repo: ProjectRepository(db: db))
      ..bindUser('uidB');
    await Future.delayed(const Duration(milliseconds: 120));
    expect(b.getProject(id)?.name, '공유현장');
  });

  test('budget edit by one syncs to the shared doc', () async {
    final db = FakeFirebaseFirestore();
    final a = ProjectProvider(repo: ProjectRepository(db: db))
      ..bindUser('uidA');
    final id = await a.createProject('현장');
    await Future.delayed(const Duration(milliseconds: 80));
    await a.setBudgetCategory(
      id,
      BudgetCategory(name: '전기', spent: 100, total: 200),
    );
    await Future.delayed(const Duration(milliseconds: 80));
    final doc = await db.collection('projects').doc(id).get();
    final cats = (doc.data()!['budgetCategories'] as List);
    expect(cats.first['name'], '전기');
  });

  test('redeemInvite connects a client', () async {
    final db = FakeFirebaseFirestore();
    final repo = ProjectRepository(db: db);
    final a = ProjectProvider(repo: repo)..bindUser('uidA');
    final id = await a.createProject('초대현장');
    await repo.createInvite(id, 'AB12CD');
    final pid = await repo.redeemInvite('AB12CD', 'uidB');
    expect(pid, id);
    final b = ProjectProvider(repo: ProjectRepository(db: db))
      ..bindUser('uidB');
    await Future.delayed(const Duration(milliseconds: 120));
    expect(b.getProject(id)?.name, '초대현장');
  });
}
