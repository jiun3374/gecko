import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/budget_category.dart';
import 'package:gecko/models/project.dart';
import 'package:gecko/models/schedule_item.dart';
import 'package:gecko/models/schedule_status.dart';

void main() {
  test('budget category remaining/over', () {
    final c = BudgetCategory(name: '전기', spent: 8100000, total: 8000000);
    expect(c.remaining, -100000);
    expect(c.over, true);
  });

  test('schedule status parse', () {
    expect(ScheduleStatus.completed.label, '완료');
    expect(scheduleStatusFromName('planned'), ScheduleStatus.planned);
    expect(scheduleStatusFromName(null), ScheduleStatus.planned);
  });

  test('project budget/schedule round-trip + derived', () {
    final p = Project(
      id: 'p',
      name: 'n',
      createdAt: DateTime(2025, 1, 1),
      budgetCategories: [
        BudgetCategory(name: 'A', spent: 100, total: 300),
        BudgetCategory(name: 'B', spent: 200, total: 200),
      ],
      scheduleItems: [
        ScheduleItem(id: 's1', name: '기초', status: ScheduleStatus.completed),
        ScheduleItem(id: 's2', name: '골조', status: ScheduleStatus.inProgress),
      ],
    );
    final back = Project.fromJson(p.toJson());
    expect(back.budgetTotal, 500);
    expect(back.budgetSpent, 300);
    expect(back.budgetRemaining, 200);
    expect(back.scheduleProgress, 0.5);
    expect(back.scheduleItems.first.name, '기초');
  });
}
