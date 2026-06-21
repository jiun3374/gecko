# 예산·일정 관리 Implementation Plan (Plan 4 / 2차)

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans.

**Goal:** 와이어프레임 ⑯관리 탭(전체 현황)·⑰예산 대시보드·⑱일정 관리를 구현한다. 시공사=편집, 고객=읽기 전용. 백엔드 없이 로컬 데이터.

**Architecture:** `Project`에 `budgetCategories`/`scheduleItems` 옵셔널 리스트 추가(직렬화). `ProjectProvider`에 편집/샘플시드 메서드. 시공사 '관리' 탭 = ManagementTabScreen(전체 현황 + 프로젝트 → 관리 허브). 허브에서 예산/일정 화면. 고객은 프로젝트 상세에서 읽기 전용 진입. 역할은 `RolePermissions.canEditBudgetSchedule`.

**Tech Stack:** Flutter, Provider, GoRouter, 기존 디자인 토대.

## Global Constraints
- 색상 하드코딩 금지. 파이프라인·저장키 무손상(단 'projects' 키에 필드 추가 — 하위호환 유지). 한국어 존댓말. `flutter analyze` 신규 0건. 브랜치 `feature/platform-skeleton`.
- 금액은 원 단위 `int`. 편집/추가/삭제 = 시공사만. 고객 화면은 편집 위젯 숨김.

---

### Task 1: 모델 — BudgetCategory / ScheduleItem(+상태) + Project 확장

**Files:**
- Create: `lib/models/budget_category.dart`, `lib/models/schedule_status.dart`, `lib/models/schedule_item.dart`
- Modify: `lib/models/project.dart`
- Test: `test/models/management_models_test.dart`

**Interfaces:**
- `class BudgetCategory { String name; int spent; int total; int get remaining; bool get over; toJson/fromJson }`
- `enum ScheduleStatus { completed, inProgress, planned }` + label(완료/진행중/예정) + `scheduleStatusFromName`
- `class ScheduleItem { String id, name; DateTime? startDate, endDate; ScheduleStatus status; toJson/fromJson }`
- Project: `List<BudgetCategory> budgetCategories; List<ScheduleItem> scheduleItems;` + getters `int get budgetTotal/budgetSpent`, `int get budgetRemaining`, `double get scheduleProgress`(completed/total).

- [ ] **Step 1: 실패 테스트**

```dart
// test/models/management_models_test.dart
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
      id: 'p', name: 'n', createdAt: DateTime(2025, 1, 1),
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
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현**

`lib/models/budget_category.dart`:

```dart
/// 예산 카테고리 한 항목. 금액은 원 단위 정수.
class BudgetCategory {
  String name;
  int spent;
  int total;

  BudgetCategory({required this.name, required this.spent, required this.total});

  int get remaining => total - spent;
  bool get over => spent > total;

  Map<String, dynamic> toJson() => {'name': name, 'spent': spent, 'total': total};
  factory BudgetCategory.fromJson(Map<String, dynamic> j) => BudgetCategory(
        name: j['name'] as String,
        spent: (j['spent'] as num).toInt(),
        total: (j['total'] as num).toInt(),
      );
}
```

`lib/models/schedule_status.dart`:

```dart
enum ScheduleStatus { completed, inProgress, planned }

extension ScheduleStatusLabel on ScheduleStatus {
  String get label => switch (this) {
        ScheduleStatus.completed => '완료',
        ScheduleStatus.inProgress => '진행중',
        ScheduleStatus.planned => '예정',
      };
}

ScheduleStatus scheduleStatusFromName(String? name) =>
    ScheduleStatus.values.firstWhere((s) => s.name == name,
        orElse: () => ScheduleStatus.planned);
```

`lib/models/schedule_item.dart`:

```dart
import 'schedule_status.dart';

/// 시공 단계별 일정 한 항목.
class ScheduleItem {
  final String id;
  String name;
  DateTime? startDate;
  DateTime? endDate;
  ScheduleStatus status;

  ScheduleItem({
    required this.id,
    required this.name,
    this.startDate,
    this.endDate,
    this.status = ScheduleStatus.planned,
  });

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name,
        'startDate': startDate?.toIso8601String(),
        'endDate': endDate?.toIso8601String(),
        'status': status.name,
      };

  factory ScheduleItem.fromJson(Map<String, dynamic> j) => ScheduleItem(
        id: j['id'] as String, name: j['name'] as String,
        startDate: j['startDate'] == null ? null : DateTime.parse(j['startDate'] as String),
        endDate: j['endDate'] == null ? null : DateTime.parse(j['endDate'] as String),
        status: scheduleStatusFromName(j['status'] as String?),
      );
}
```

`project.dart` — import 두 개 추가(`budget_category.dart`, `schedule_item.dart`), 필드/생성자/초기화/직렬화/게터:

필드(참여자 옆):

```dart
  List<BudgetCategory> budgetCategories;
  List<ScheduleItem> scheduleItems;
```

생성자 파라미터(participants 옆):

```dart
    List<BudgetCategory>? budgetCategories,
    List<ScheduleItem>? scheduleItems,
```

초기화 리스트:

```dart
        budgetCategories = budgetCategories ?? [],
        scheduleItems = scheduleItems ?? [],
```

게터(currentStageLabel 아래):

```dart
  int get budgetTotal => budgetCategories.fold(0, (s, c) => s + c.total);
  int get budgetSpent => budgetCategories.fold(0, (s, c) => s + c.spent);
  int get budgetRemaining => budgetTotal - budgetSpent;

  /// 일정 진행률 = 완료 단계 비율.
  double get scheduleProgress {
    if (scheduleItems.isEmpty) return 0.0;
    final done = scheduleItems.where((s) => s.status == ScheduleStatus.completed).length;
    return done / scheduleItems.length;
  }
```

toJson 추가:

```dart
        'budgetCategories': budgetCategories.map((e) => e.toJson()).toList(),
        'scheduleItems': scheduleItems.map((e) => e.toJson()).toList(),
```

fromJson 추가:

```dart
        budgetCategories: (json['budgetCategories'] as List?)
                ?.map((e) => BudgetCategory.fromJson(e as Map<String, dynamic>)).toList() ?? [],
        scheduleItems: (json['scheduleItems'] as List?)
                ?.map((e) => ScheduleItem.fromJson(e as Map<String, dynamic>)).toList() ?? [],
```

import는 `schedule_status.dart`도 게터에서 쓰므로 추가.

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 커밋** — `git add lib/models/budget_category.dart lib/models/schedule_status.dart lib/models/schedule_item.dart lib/models/project.dart test/models/management_models_test.dart && git commit -m "feat: 예산/일정 모델 + Project 확장"`

---

### Task 2: ProjectProvider — 예산/일정 편집 + 샘플 시드

**Files:**
- Modify: `lib/features/projects/project_provider.dart`
- Test: `test/features/project_provider_mgmt_test.dart`

**Interfaces:**
- `Future<void> setBudgetCategory(String projectId, BudgetCategory c, {int? index})` (index null=추가, 아니면 교체)
- `Future<void> removeBudgetCategory(String projectId, int index)`
- `Future<void> setScheduleItem(String projectId, ScheduleItem item)` (id 같으면 교체, 없으면 추가)
- `Future<void> removeScheduleItem(String projectId, String itemId)`
- `Future<void> seedSampleManagement(String projectId)` (데모용 기본 예산/일정 채우기 — 이미 있으면 무시)

- [ ] **Step 1: 실패 테스트**

```dart
// test/features/project_provider_mgmt_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/models/budget_category.dart';
import 'package:gecko/models/schedule_item.dart';
import 'package:gecko/models/schedule_status.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('budget add/replace/remove', () async {
    final p = ProjectProvider();
    final id = await p.createProject('A');
    await p.setBudgetCategory(id, BudgetCategory(name: '전기', spent: 1, total: 2));
    expect(p.getProject(id)!.budgetCategories.length, 1);
    await p.setBudgetCategory(id, BudgetCategory(name: '전기', spent: 5, total: 2), index: 0);
    expect(p.getProject(id)!.budgetCategories.first.spent, 5);
    await p.removeBudgetCategory(id, 0);
    expect(p.getProject(id)!.budgetCategories, isEmpty);
  });

  test('schedule upsert by id', () async {
    final p = ProjectProvider();
    final id = await p.createProject('A');
    await p.setScheduleItem(id, ScheduleItem(id: 's1', name: '기초'));
    await p.setScheduleItem(id, ScheduleItem(id: 's1', name: '기초', status: ScheduleStatus.completed));
    expect(p.getProject(id)!.scheduleItems.length, 1);
    expect(p.getProject(id)!.scheduleItems.first.status, ScheduleStatus.completed);
  });

  test('seedSampleManagement fills when empty', () async {
    final p = ProjectProvider();
    final id = await p.createProject('A');
    await p.seedSampleManagement(id);
    expect(p.getProject(id)!.budgetCategories, isNotEmpty);
    expect(p.getProject(id)!.scheduleItems, isNotEmpty);
    final n = p.getProject(id)!.budgetCategories.length;
    await p.seedSampleManagement(id); // 재호출 무시
    expect(p.getProject(id)!.budgetCategories.length, n);
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현** — `project_provider.dart` import 추가(`budget_category.dart`, `schedule_item.dart`, `schedule_status.dart`), 클래스에 추가:

```dart
  Future<void> setBudgetCategory(String projectId, BudgetCategory c, {int? index}) async {
    final p = getProject(projectId);
    if (p == null) return;
    if (index == null) {
      p.budgetCategories.add(c);
    } else if (index >= 0 && index < p.budgetCategories.length) {
      p.budgetCategories[index] = c;
    }
    await _persist();
  }

  Future<void> removeBudgetCategory(String projectId, int index) async {
    final p = getProject(projectId);
    if (p == null) return;
    if (index >= 0 && index < p.budgetCategories.length) {
      p.budgetCategories.removeAt(index);
      await _persist();
    }
  }

  Future<void> setScheduleItem(String projectId, ScheduleItem item) async {
    final p = getProject(projectId);
    if (p == null) return;
    final i = p.scheduleItems.indexWhere((s) => s.id == item.id);
    if (i == -1) {
      p.scheduleItems.add(item);
    } else {
      p.scheduleItems[i] = item;
    }
    await _persist();
  }

  Future<void> removeScheduleItem(String projectId, String itemId) async {
    final p = getProject(projectId);
    if (p == null) return;
    p.scheduleItems.removeWhere((s) => s.id == itemId);
    await _persist();
  }

  /// 데모용 기본 예산/일정 채우기. 이미 있으면 그대로 둔다.
  Future<void> seedSampleManagement(String projectId) async {
    final p = getProject(projectId);
    if (p == null) return;
    var changed = false;
    if (p.budgetCategories.isEmpty) {
      p.budgetCategories.addAll([
        BudgetCategory(name: '철골·구조', spent: 12400000, total: 14000000),
        BudgetCategory(name: '전기·설비', spent: 8100000, total: 8000000),
        BudgetCategory(name: '내장·마감', spent: 6200000, total: 9000000),
        BudgetCategory(name: '외장·방수', spent: 4500000, total: 5500000),
      ]);
      changed = true;
    }
    if (p.scheduleItems.isEmpty) {
      p.scheduleItems.addAll([
        ScheduleItem(id: _uuid.v4(), name: '기초 공사', status: ScheduleStatus.completed,
            startDate: DateTime(2025, 3, 1), endDate: DateTime(2025, 3, 21)),
        ScheduleItem(id: _uuid.v4(), name: '골조 공사', status: ScheduleStatus.inProgress,
            startDate: DateTime(2025, 3, 22), endDate: DateTime(2025, 4, 18)),
        ScheduleItem(id: _uuid.v4(), name: '전기·배관 공사', status: ScheduleStatus.planned,
            startDate: DateTime(2025, 4, 19), endDate: DateTime(2025, 5, 9)),
        ScheduleItem(id: _uuid.v4(), name: '내장 마감', status: ScheduleStatus.planned,
            startDate: DateTime(2025, 5, 10), endDate: DateTime(2025, 6, 6)),
      ]);
      changed = true;
    }
    if (changed) await _persist();
  }
```

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 커밋** — `git add lib/features/projects/project_provider.dart test/features/project_provider_mgmt_test.dart && git commit -m "feat: ProjectProvider 예산/일정 편집 + 샘플 시드"`

---

### Task 3: 금액 포맷 유틸

**Files:**
- Create: `lib/core/utils/money.dart`
- Test: `test/core/money_test.dart`

**Interfaces:** `String wonFmt(int won)` → '₩ 1,234,000' (천 단위 콤마).

- [ ] **Step 1: 실패 테스트**

```dart
// test/core/money_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/core/utils/money.dart';

void main() {
  test('won format with commas', () {
    expect(wonFmt(0), '₩ 0');
    expect(wonFmt(1234000), '₩ 1,234,000');
    expect(wonFmt(-100000), '-₩ 100,000');
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현**

```dart
// lib/core/utils/money.dart
/// 원 단위 금액을 '₩ 1,234,000' 형태로. 음수면 '-₩ ...'.
String wonFmt(int won) {
  final neg = won < 0;
  final digits = won.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return '${neg ? '-' : ''}₩ $buf';
}
```

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 커밋** — `git add lib/core/utils/money.dart test/core/money_test.dart && git commit -m "feat: 금액 포맷 유틸 wonFmt"`

---

### Task 4: ⑰ 예산 대시보드 화면

**Files:**
- Create: `lib/features/management/budget_screen.dart`
- Modify: `lib/app.dart` (`/project/:id/budget`)

**Interfaces:** `BudgetScreen({required String projectId})` — 요약(총/집행/잔여) + 카테고리별 progress + 초과/잔여 + (시공사)편집(추가/수정/삭제 + 샘플 채우기).

- [ ] **Step 1: 구현**

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/budget_category.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';

class BudgetScreen extends StatelessWidget {
  final String projectId;
  const BudgetScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    final canEdit = context.watch<AuthProvider>().currentUser?.role.canEditBudgetSchedule ?? false;
    if (project == null) {
      return Scaffold(appBar: AppBar(title: const Text('예산')), body: const Center(child: Text('현장을 찾을 수 없습니다')));
    }
    final cats = project.budgetCategories;
    final overCount = cats.where((c) => c.over).length;

    return Scaffold(
      appBar: AppBar(title: const Text('예산 대시보드'), actions: [
        if (canEdit && cats.isEmpty)
          TextButton(
            onPressed: () => context.read<ProjectProvider>().seedSampleManagement(projectId),
            child: const Text('샘플 채우기')),
      ]),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.md,
              GeckoDimensions.md, GeckoDimensions.xxl + GeckoDimensions.xl),
          children: [
            SoftCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('예산 요약', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: GeckoDimensions.sm),
              _sumRow(context, '총 예산', wonFmt(project.budgetTotal), null),
              _sumRow(context, '집행액', wonFmt(project.budgetSpent), null),
              _sumRow(context, '잔여', wonFmt(project.budgetRemaining),
                  project.budgetRemaining < 0 ? GeckoColors.error : GeckoColors.success),
              if (overCount > 0) ...[
                const SizedBox(height: GeckoDimensions.sm),
                Text('예산 초과 $overCount건', style: const TextStyle(color: GeckoColors.error, fontWeight: FontWeight.w700)),
              ],
            ])),
            const SizedBox(height: GeckoDimensions.md),
            if (cats.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: GeckoDimensions.xl),
                child: Center(child: Text('등록된 예산 항목이 없습니다')))
            else
              SoftCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('카테고리별 지출 현황', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: GeckoDimensions.sm),
                for (var i = 0; i < cats.length; i++)
                  _catRow(context, cats[i], canEdit ? () => _editDialog(context, i, cats[i]) : null),
              ])),
          ],
        ),
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: () => _editDialog(context, null, null),
              icon: const Icon(Icons.add), label: const Text('항목 추가'))
          : null,
    );
  }

  Widget _sumRow(BuildContext context, String k, String v, Color? color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [
      Text(k, style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
      const Spacer(),
      Text(v, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
    ]));

  Widget _catRow(BuildContext context, BudgetCategory c, VoidCallback? onTap) {
    final cs = Theme.of(context).colorScheme;
    final ratio = c.total == 0 ? 0.0 : (c.spent / c.total).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            Text('${wonFmt(c.spent)} / ${wonFmt(c.total)}',
                style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.6))),
          ]),
          const SizedBox(height: 4),
          ClipRRect(borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
            child: LinearProgressIndicator(value: ratio, minHeight: 7,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation(c.over ? GeckoColors.error : cs.primary))),
        ]),
      ),
    );
  }

  void _editDialog(BuildContext context, int? index, BudgetCategory? existing) {
    final name = TextEditingController(text: existing?.name ?? '');
    final spent = TextEditingController(text: existing?.spent.toString() ?? '');
    final total = TextEditingController(text: existing?.total.toString() ?? '');
    showGeckoDialog(
      context: context,
      builder: (ctx) => GeckoDialog(
        title: index == null ? '예산 항목 추가' : '예산 항목 수정',
        icon: Icons.account_balance_wallet_outlined, iconColor: GeckoColors.roseGold,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: '카테고리')),
          const SizedBox(height: GeckoDimensions.sm),
          TextField(controller: spent, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '집행액 (원)')),
          const SizedBox(height: GeckoDimensions.sm),
          TextField(controller: total, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '예산 (원)')),
        ]),
        actions: [
          if (index != null)
            TextButton(
              onPressed: () { context.read<ProjectProvider>().removeBudgetCategory(projectId, index); Navigator.pop(ctx); },
              child: const Text('삭제', style: TextStyle(color: GeckoColors.error))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) return;
              context.read<ProjectProvider>().setBudgetCategory(
                projectId,
                BudgetCategory(name: name.text.trim(),
                  spent: int.tryParse(spent.text.trim()) ?? 0,
                  total: int.tryParse(total.text.trim()) ?? 0),
                index: index);
              Navigator.pop(ctx);
            },
            child: const Text('저장')),
        ],
      ),
    );
  }
}
```

- [ ] **Step 2: 라우트** — `app.dart` import + `/project/:id` children에 `GoRoute(path: 'budget', builder: (c,s) => BudgetScreen(projectId: s.pathParameters['id']!))`.
- [ ] **Step 3: 분석** — `flutter analyze lib/features/management lib/app.dart` → 0.
- [ ] **Step 4: 커밋** — `git add lib/features/management/budget_screen.dart lib/app.dart && git commit -m "feat: 예산 대시보드(⑰)"`

---

### Task 5: ⑱ 일정 관리 화면

**Files:**
- Create: `lib/features/management/schedule_screen.dart`
- Modify: `lib/app.dart` (`/project/:id/schedule`)

**Interfaces:** `ScheduleScreen({required String projectId})` — 전체 진행률 + 단계별 일정(상태 색) + (시공사)추가/수정/삭제 + 샘플 채우기.

- [ ] **Step 1: 구현**

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/schedule_item.dart';
import '../../models/schedule_status.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';

class ScheduleScreen extends StatelessWidget {
  final String projectId;
  const ScheduleScreen({super.key, required this.projectId});

  Color _color(ScheduleStatus s) => switch (s) {
        ScheduleStatus.completed => GeckoColors.success,
        ScheduleStatus.inProgress => GeckoColors.info,
        ScheduleStatus.planned => GeckoColors.warning,
      };
  String _fmt(DateTime? d) => d == null ? '' :
      '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    final canEdit = context.watch<AuthProvider>().currentUser?.role.canEditBudgetSchedule ?? false;
    if (project == null) {
      return Scaffold(appBar: AppBar(title: const Text('일정')), body: const Center(child: Text('현장을 찾을 수 없습니다')));
    }
    final items = project.scheduleItems;

    return Scaffold(
      appBar: AppBar(title: const Text('일정 관리'), actions: [
        if (canEdit && items.isEmpty)
          TextButton(
            onPressed: () => context.read<ProjectProvider>().seedSampleManagement(projectId),
            child: const Text('샘플 채우기')),
      ]),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.md,
              GeckoDimensions.md, GeckoDimensions.xxl + GeckoDimensions.xl),
          children: [
            SoftCard(child: Row(children: [
              const Text('전체 진행률', style: TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              Text('${(project.scheduleProgress * 100).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            ])),
            const SizedBox(height: GeckoDimensions.md),
            if (items.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: GeckoDimensions.xl),
                child: Center(child: Text('등록된 일정이 없습니다')))
            else
              for (final s in items) _itemCard(context, s, canEdit),
          ],
        ),
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: () => _editDialog(context, null),
              icon: const Icon(Icons.add), label: const Text('단계 추가'))
          : null,
    );
  }

  Widget _itemCard(BuildContext context, ScheduleItem s, bool canEdit) {
    final color = _color(s.status);
    final range = [_fmt(s.startDate), _fmt(s.endDate)].where((e) => e.isNotEmpty).join(' – ');
    return Padding(
      padding: const EdgeInsets.only(bottom: GeckoDimensions.sm),
      child: SoftCard(
        onTap: canEdit ? () => _editDialog(context, s) : null,
        child: Row(children: [
          Container(width: 10, height: 10,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
          const SizedBox(width: GeckoDimensions.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (range.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(range, style: TextStyle(fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
            ],
          ])),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull)),
            child: Text(s.status.label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ]),
      ),
    );
  }

  void _editDialog(BuildContext context, ScheduleItem? existing) {
    final name = TextEditingController(text: existing?.name ?? '');
    ScheduleStatus status = existing?.status ?? ScheduleStatus.planned;
    showGeckoDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => GeckoDialog(
          title: existing == null ? '단계 추가' : '단계 수정',
          icon: Icons.event_outlined, iconColor: GeckoColors.roseGold,
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: '단계명 (예: 골조 공사)')),
            const SizedBox(height: GeckoDimensions.sm),
            Wrap(spacing: GeckoDimensions.xs, children: [
              for (final s in ScheduleStatus.values)
                ChoiceChip(label: Text(s.label), selected: status == s, onSelected: (_) => setLocal(() => status = s)),
            ]),
          ]),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () { context.read<ProjectProvider>().removeScheduleItem(projectId, existing.id); Navigator.pop(ctx); },
                child: const Text('삭제', style: TextStyle(color: GeckoColors.error))),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) return;
                context.read<ProjectProvider>().setScheduleItem(projectId, ScheduleItem(
                  id: existing?.id ?? const Uuid().v4(),
                  name: name.text.trim(), status: status,
                  startDate: existing?.startDate, endDate: existing?.endDate));
                Navigator.pop(ctx);
              },
              child: const Text('저장')),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: 라우트** — `app.dart` import + `/project/:id` children에 `GoRoute(path: 'schedule', builder: (c,s) => ScheduleScreen(projectId: s.pathParameters['id']!))`.
- [ ] **Step 3: 분석** — 0.
- [ ] **Step 4: 커밋** — `git add lib/features/management/schedule_screen.dart lib/app.dart && git commit -m "feat: 일정 관리(⑱)"`

---

### Task 6: ⑯ 관리 탭(전체 현황) + 허브 + 상세 진입

**Files:**
- Create: `lib/features/management/management_tab_screen.dart`, `lib/features/management/project_manage_hub.dart`
- Modify: `lib/features/shell/main_shell.dart` (시공사 '관리' 탭 → ManagementTabScreen), `lib/app.dart` (`/project/:id/manage` 허브), `lib/features/projects/project_detail_screen.dart` (예산·일정 진입 추가)

**Interfaces:**
- `ManagementTabScreen` — 전체 현황(진행중/완료/보류 카운트) + 프로젝트 리스트 → `/project/:id/manage`.
- `ProjectManageHub({projectId})` — 예산/일정 진입 카드(보고서는 'Plan 5' 안내).

- [ ] **Step 1: ManagementTabScreen**

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/project_status.dart';
import '../projects/project_provider.dart';

class ManagementTabScreen extends StatelessWidget {
  const ManagementTabScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>().projects;
    int countOf(ProjectStatus s) => projects.where((p) => p.status == s).length;
    return Scaffold(
      appBar: AppBar(title: const Text('관리')),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.md,
              GeckoDimensions.md, GeckoDimensions.xxl),
          children: [
            FadeSlideIn(index: 0, child: SoftCard(child: Row(children: [
              _stat(context, '진행 중', countOf(ProjectStatus.inProgress), GeckoColors.info),
              _stat(context, '완료', countOf(ProjectStatus.completed), GeckoColors.success),
              _stat(context, '보류', countOf(ProjectStatus.onHold), GeckoColors.warning),
            ]))),
            const SizedBox(height: GeckoDimensions.lg),
            Text('프로젝트별 관리', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: GeckoDimensions.sm),
            if (projects.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: GeckoDimensions.xl),
                child: Center(child: Text('프로젝트가 없습니다')))
            else
              for (var i = 0; i < projects.length; i++) ...[
                FadeSlideIn(index: 1 + i, child: SoftCard(
                  onTap: () => context.push('/project/${projects[i].id}/manage'),
                  child: Row(children: [
                    Expanded(child: Text(projects[i].name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700))),
                    Text('예산 집행 ${projects[i].budgetTotal == 0 ? 0 : ((projects[i].budgetSpent / projects[i].budgetTotal) * 100).round()}%',
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
                    const SizedBox(width: 6),
                    Icon(Icons.chevron_right, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4)),
                  ]))),
                const SizedBox(height: GeckoDimensions.sm),
              ],
          ],
        ),
      ),
    );
  }

  Widget _stat(BuildContext context, String label, int n, Color color) => Expanded(
    child: Column(children: [
      Text('$n', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color)),
      const SizedBox(height: 2),
      Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
    ]));
}
```

- [ ] **Step 2: ProjectManageHub**

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';

class ProjectManageHub extends StatelessWidget {
  final String projectId;
  const ProjectManageHub({super.key, required this.projectId});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget tile(IconData icon, String title, String sub, VoidCallback onTap) => SoftCard(
      onTap: onTap,
      child: Row(children: [
        Container(width: 44, height: 44,
          decoration: BoxDecoration(shape: BoxShape.circle, color: cs.primary.withValues(alpha: 0.12)),
          child: Icon(icon, color: cs.primary)),
        const SizedBox(width: GeckoDimensions.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.55))),
        ])),
        Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.4)),
      ]));
    return Scaffold(
      appBar: AppBar(title: const Text('프로젝트 관리')),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(GeckoDimensions.md),
          children: [
            tile(Icons.account_balance_wallet_outlined, '예산 대시보드', '예산 집행 현황과 카테고리별 지출',
                () => context.push('/project/$projectId/budget')),
            const SizedBox(height: GeckoDimensions.sm),
            tile(Icons.event_note_outlined, '일정 관리', '시공 단계별 일정과 진행률',
                () => context.push('/project/$projectId/schedule')),
            const SizedBox(height: GeckoDimensions.sm),
            tile(Icons.description_outlined, '알림·보고서', '준비 중입니다',
                () => ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('보고서·알림은 준비 중입니다')))),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 3: 라우트 + 탭 + 상세** —
  - `app.dart`: import 둘 + `/project/:id` children에 `GoRoute(path: 'manage', builder: (c,s) => ProjectManageHub(projectId: s.pathParameters['id']!))`.
  - `main_shell.dart`: 시공사 '관리' 탭 `page: ComingSoonScreen(title: '관리'...)` → `page: ManagementTabScreen()` (+ import).
  - `project_detail_screen.dart` `_ActionButtons` 주석 버튼 행 아래에 예산·일정 진입 한 줄 추가(양 역할 — 고객은 화면에서 읽기전용):

```dart
      const SizedBox(height: GeckoDimensions.sm),
      SizedBox(width: double.infinity, height: 50, child: OutlinedButton.icon(
        onPressed: () => context.push('/project/$projectId/manage'),
        icon: const Icon(Icons.dashboard_outlined), label: const Text('예산·일정 관리'))),
```

- [ ] **Step 4: 분석** — `flutter analyze lib` → 기존 info 외 0.
- [ ] **Step 5: 커밋** — `git add lib/features/management lib/features/shell/main_shell.dart lib/features/projects/project_detail_screen.dart lib/app.dart && git commit -m "feat: 관리 탭(⑯ 전체현황)+허브+상세 진입, 예산·일정 연결"`

---

### Task 7: 통합 검증

- [ ] **Step 1:** `flutter analyze` → 기존 info 외 0.
- [ ] **Step 2:** `flutter test` → 전체 PASS.
- [ ] **Step 3: 파이프라인 무손상** — `git diff --stat ca95c38 HEAD -- lib/services/api_service.dart lib/repositories/ lib/features/upload/ lib/features/processing/ lib/features/viewer/` 비어 있음.
- [ ] **Step 4: 수동** — 시공사: 관리 탭→프로젝트→허브→예산(샘플 채우기→항목 수정/초과 표시)·일정(샘플→단계 상태 변경). 고객 전환: 상세→예산·일정 관리(편집 FAB/버튼 없음=읽기전용) 확인.

---

## Self-Review
- **⑯/⑰/⑱ 커버**: Task 6/4/5 ✅. 전체현황 카운트·카테고리 progress·초과표시·단계 상태색 ✅.
- **역할**: 편집/추가/삭제/샘플/FAB = `canEditBudgetSchedule`(시공사)만, 고객 읽기전용 ✅.
- **보고서·알림(⑲⑳)·전체현황의 멀티 프로젝트 카드 디테일**: Plan 5(의도된 분할). 허브에 '준비 중' 안내.
- **하위호환**: 기존 'projects' JSON에 budgetCategories/scheduleItems 없으면 빈 리스트(fromJson 기본값) — 무손상.
- **타입 일관성**: BudgetCategory/ScheduleItem/ScheduleStatus, setBudgetCategory/removeBudgetCategory/setScheduleItem/removeScheduleItem/seedSampleManagement, wonFmt, 라우트 `/project/:id/{budget,schedule,manage}` 일치.
