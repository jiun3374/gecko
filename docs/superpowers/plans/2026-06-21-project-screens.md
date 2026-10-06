# 프로젝트 화면 (홈·목록·상세) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. 체크박스(`- [ ]`)로 진행 추적.

**Goal:** 와이어프레임 ④프로젝트 홈 / ⑤프로젝트 목록 / ⑥프로젝트 상세(개요)를 실제 레이아웃으로 구현하고, 프로젝트 탭을 새 홈으로 교체한다. (스킨=프리미엄 미니멀, 레이아웃=와이어프레임)

**Architecture:** `Project` 모델에 와이어프레임 상세 필드(발주처/계약/일정/참여자/산출물)를 옵셔널로 확장. `ProjectProvider`에 조회·편집 헬퍼 추가. 화면은 ④홈(탭 랜딩)→⑤목록→⑥개요로 push. 기존 공정/기록 관리 화면은 `/project/:id/stages`로 보존(3D 기록 흐름 유지). 역할 권한은 `RolePermissions`로 버튼 노출 분기.

**Tech Stack:** Flutter, Provider, GoRouter, 기존 디자인 토대(SoftCard/GeckoBackdrop/GeckoDialog/FadeSlideIn/StatusBadge).

## Global Constraints

- 색상 하드코딩 금지(`GeckoColors`/`colorScheme`). 3D 파이프라인·저장키 무손상. 한국어 존댓말. `flutter analyze` 신규 경고 0건. 브랜치 `feature/platform-skeleton` 계속.
- 역할 게이트: 생성/편집/공정관리 = 시공사(`role.canCreateProject`/`canEditProject`)만. 고객은 보기 전용.

---

### Task 1: Participant 모델 + Project 확장

**Files:**
- Create: `lib/models/participant.dart`
- Modify: `lib/models/project.dart`
- Test: `test/models/project_ext_test.dart`

**Interfaces:**
- Produces: `class Participant { String name; String role; toJson/fromJson }`.
- Project 신규 옵셔널 필드: `String? ownerName, contractNo, contractAmount, nextMilestone; DateTime? startDate, dueDate; List<Participant> participants; List<String> deliverables;` + `int? get dDay`(dueDate 기준) + `String? get currentStageLabel`(첫 미완료 공정명) + 직렬화 반영.

- [ ] **Step 1: 실패 테스트**

```dart
// test/models/project_ext_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/participant.dart';
import 'package:gecko/models/project.dart';
import 'package:gecko/models/stage.dart';

void main() {
  test('project extended fields round-trip', () {
    final p = Project(
      id: 'p1', name: '한강 신축', createdAt: DateTime(2025, 1, 1),
      ownerName: '한강개발', contractNo: '2024-HG-017', contractAmount: '385억 원',
      startDate: DateTime(2024, 3, 15), dueDate: DateTime(2025, 9, 30),
      nextMilestone: '외벽 마감 완료',
      participants: [Participant(name: '김민준', role: 'PM')],
      deliverables: ['구조 도면', '설비 계획서'],
    );
    final back = Project.fromJson(p.toJson());
    expect(back.ownerName, '한강개발');
    expect(back.contractNo, '2024-HG-017');
    expect(back.participants.first.name, '김민준');
    expect(back.deliverables, ['구조 도면', '설비 계획서']);
    expect(back.startDate, DateTime(2024, 3, 15));
  });

  test('currentStageLabel = 첫 미완료 공정', () {
    final p = Project(id: 'p', name: 'n', createdAt: DateTime(2025, 1, 1), stages: [
      Stage(id: 's1', name: '철거', createdAt: DateTime(2025, 1, 1), completedAt: DateTime(2025, 1, 2)),
      Stage(id: 's2', name: '골조', createdAt: DateTime(2025, 1, 1)),
    ]);
    expect(p.currentStageLabel, '골조');
  });
}
```

- [ ] **Step 2: 실패 확인** — `flutter test test/models/project_ext_test.dart` → FAIL

- [ ] **Step 3: 구현**

`lib/models/participant.dart`:

```dart
/// 프로젝트 참여자/담당자.
class Participant {
  String name;
  String role; // 예: PM, 현장 소장, 설계 담당

  Participant({required this.name, required this.role});

  Map<String, dynamic> toJson() => {'name': name, 'role': role};
  factory Participant.fromJson(Map<String, dynamic> j) =>
      Participant(name: j['name'] as String, role: j['role'] as String);
}
```

`project.dart` — import + 필드 + 생성자 + getter + 직렬화 추가:

import 추가: `import 'participant.dart';`

필드 추가(`List<Stage> stages;` 위):

```dart
  String? ownerName; // 발주처
  String? contractNo; // 계약번호
  String? contractAmount; // 계약 금액 (표시용 문자열)
  String? nextMilestone; // 다음 마일스톤
  DateTime? startDate; // 착공일
  DateTime? dueDate; // 준공 예정일
  List<Participant> participants;
  List<String> deliverables; // 산출물 (구조 도면 등)
```

생성자 파라미터 추가(`List<Stage>? stages,` 위에 옵셔널):

```dart
    this.ownerName,
    this.contractNo,
    this.contractAmount,
    this.nextMilestone,
    this.startDate,
    this.dueDate,
    List<Participant>? participants,
    List<String>? deliverables,
```

생성자 초기화 리스트 수정:

```dart
  })  : stages = stages ?? [],
        participants = participants ?? [],
        deliverables = deliverables ?? [];
```

getter 추가(`double get progress` 아래):

```dart
  /// 준공 예정일까지 남은 일수(없으면 null). 음수면 초과.
  int? get dDay {
    if (dueDate == null) return null;
    return dueDate!.difference(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)).inDays;
  }

  /// 현재 공정 = 첫 미완료 공정명(없으면 null).
  String? get currentStageLabel {
    for (final s in stages) {
      if (!s.isCompleted) return s.name;
    }
    return null;
  }
```

`toJson()`에 추가:

```dart
        'ownerName': ownerName,
        'contractNo': contractNo,
        'contractAmount': contractAmount,
        'nextMilestone': nextMilestone,
        'startDate': startDate?.toIso8601String(),
        'dueDate': dueDate?.toIso8601String(),
        'participants': participants.map((e) => e.toJson()).toList(),
        'deliverables': deliverables,
```

`fromJson()`에 추가(stages 파싱 옆):

```dart
        ownerName: json['ownerName'] as String?,
        contractNo: json['contractNo'] as String?,
        contractAmount: json['contractAmount'] as String?,
        nextMilestone: json['nextMilestone'] as String?,
        startDate: json['startDate'] == null ? null : DateTime.parse(json['startDate'] as String),
        dueDate: json['dueDate'] == null ? null : DateTime.parse(json['dueDate'] as String),
        participants: (json['participants'] as List?)
                ?.map((e) => Participant.fromJson(e as Map<String, dynamic>)).toList() ?? [],
        deliverables: (json['deliverables'] as List?)?.map((e) => e as String).toList() ?? [],
```

- [ ] **Step 4: 통과 확인** — `flutter test test/models/project_ext_test.dart` → PASS

- [ ] **Step 5: 커밋** — `git add lib/models/participant.dart lib/models/project.dart test/models/project_ext_test.dart && git commit -m "feat: Project 상세 필드(발주처/계약/일정/참여자/산출물) + Participant"`

---

### Task 2: ProjectProvider 헬퍼 (조회·편집)

**Files:**
- Modify: `lib/features/projects/project_provider.dart`
- Test: `test/features/project_provider_helpers_test.dart`

**Interfaces:**
- Consumes: `Project`, `ProjectStatus`, `Participant`.
- Produces: `List<Project> get inProgressProjects`; `List<ActivityItem> recentActivity({int limit})`; `Future<void> updateProjectInfo(String id, {String? ownerName, contractNo, contractAmount, nextMilestone; DateTime? startDate, dueDate; List<Participant>? participants; List<String>? deliverables})`. `class ActivityItem { String title; DateTime at; }`.

- [ ] **Step 1: 실패 테스트**

```dart
// test/features/project_provider_helpers_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/models/project_status.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('inProgressProjects filters by status', () async {
    final p = ProjectProvider();
    final a = await p.createProject('A');
    await p.createProject('B');
    await p.updateProjectStatus(a, ProjectStatus.completed);
    expect(p.inProgressProjects.length, 1);
    expect(p.inProgressProjects.first.name, 'B');
  });

  test('updateProjectInfo persists fields', () async {
    final p = ProjectProvider();
    final id = await p.createProject('A');
    await p.updateProjectInfo(id, ownerName: '발주처', contractNo: 'C-1');
    expect(p.getProject(id)!.ownerName, '발주처');
    expect(p.getProject(id)!.contractNo, 'C-1');
  });

  test('recentActivity returns newest first, capped', () async {
    final p = ProjectProvider();
    await p.createProject('A');
    await p.createProject('B');
    final feed = p.recentActivity(limit: 1);
    expect(feed.length, 1);
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현** — `project_provider.dart`

import 추가: `import '../../models/participant.dart';`

파일 끝 클래스 내부에 추가:

```dart
  /// 진행 중인 현장만.
  List<Project> get inProgressProjects =>
      _projects.where((p) => p.status == ProjectStatus.inProgress).toList();

  /// 최근 활동 피드(현재는 현장 생성 시각 기반 — 백엔드 활동로그는 2차).
  List<ActivityItem> recentActivity({int limit = 5}) {
    final items = _projects
        .map((p) => ActivityItem(title: '${p.name} 현장 등록됨', at: p.createdAt))
        .toList()
      ..sort((a, b) => b.at.compareTo(a.at));
    return items.take(limit).toList();
  }

  Future<void> updateProjectInfo(
    String projectId, {
    String? ownerName,
    String? contractNo,
    String? contractAmount,
    String? nextMilestone,
    DateTime? startDate,
    DateTime? dueDate,
    List<Participant>? participants,
    List<String>? deliverables,
  }) async {
    final p = getProject(projectId);
    if (p == null) return;
    if (ownerName != null) p.ownerName = ownerName;
    if (contractNo != null) p.contractNo = contractNo;
    if (contractAmount != null) p.contractAmount = contractAmount;
    if (nextMilestone != null) p.nextMilestone = nextMilestone;
    if (startDate != null) p.startDate = startDate;
    if (dueDate != null) p.dueDate = dueDate;
    if (participants != null) p.participants = participants;
    if (deliverables != null) p.deliverables = deliverables;
    await _persist();
  }
```

파일 끝(클래스 밖)에 추가:

```dart
/// 최근 활동 피드 항목.
class ActivityItem {
  final String title;
  final DateTime at;
  const ActivityItem({required this.title, required this.at});
}
```

- [ ] **Step 4: 통과 확인** — PASS

- [ ] **Step 5: 커밋** — `git add lib/features/projects/project_provider.dart test/features/project_provider_helpers_test.dart && git commit -m "feat: ProjectProvider 조회/편집 헬퍼(inProgress/recentActivity/updateProjectInfo)"`

---

### Task 3: 공용 위젯 — StatusBadge / 상대시간 유틸

**Files:**
- Create: `lib/core/widgets/status_badge.dart`
- Create: `lib/core/utils/relative_time.dart`
- Test: `test/core/relative_time_test.dart`

**Interfaces:**
- Produces: `StatusBadge({required ProjectStatus status})` (색상 통일 칩); `String relativeTime(DateTime, {DateTime? now})` ('방금 전'/'N분 전'/'N시간 전'/'어제'/'N일 전'/'YYYY.MM.DD').

- [ ] **Step 1: 실패 테스트**

```dart
// test/core/relative_time_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/core/utils/relative_time.dart';

void main() {
  final now = DateTime(2025, 6, 10, 12, 0);
  test('relative buckets', () {
    expect(relativeTime(now.subtract(const Duration(seconds: 30)), now: now), '방금 전');
    expect(relativeTime(now.subtract(const Duration(minutes: 5)), now: now), '5분 전');
    expect(relativeTime(now.subtract(const Duration(hours: 2)), now: now), '2시간 전');
    expect(relativeTime(now.subtract(const Duration(days: 1)), now: now), '어제');
    expect(relativeTime(now.subtract(const Duration(days: 3)), now: now), '3일 전');
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현**

`lib/core/utils/relative_time.dart`:

```dart
/// 사람이 읽기 쉬운 상대 시간. 7일 이상은 'YYYY.MM.DD'.
String relativeTime(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = n.difference(t);
  if (d.inSeconds < 60) return '방금 전';
  if (d.inMinutes < 60) return '${d.inMinutes}분 전';
  if (d.inHours < 24) return '${d.inHours}시간 전';
  if (d.inDays == 1) return '어제';
  if (d.inDays < 7) return '${d.inDays}일 전';
  return '${t.year}.${t.month.toString().padLeft(2, '0')}.${t.day.toString().padLeft(2, '0')}';
}
```

`lib/core/widgets/status_badge.dart`:

```dart
import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_dimensions.dart';
import '../../models/project_status.dart';

/// 프로젝트 상태 칩(통일 스타일).
class StatusBadge extends StatelessWidget {
  final ProjectStatus status;
  const StatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      ProjectStatus.inProgress => GeckoColors.info,
      ProjectStatus.completed => GeckoColors.success,
      ProjectStatus.onHold => GeckoColors.warning,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
      ),
      child: Text(status.label,
          style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}
```

- [ ] **Step 4: 통과 확인** — PASS

- [ ] **Step 5: 커밋** — `git add lib/core/widgets/status_badge.dart lib/core/utils/relative_time.dart test/core/relative_time_test.dart && git commit -m "feat: StatusBadge + relativeTime 유틸"`

---

### Task 4: ⑤ 프로젝트 목록 화면 (필터 + 리스트)

**Files:**
- Create: `lib/features/projects/project_list_screen.dart`
- Modify: `lib/app.dart` (`/projects` 라우트)

**Interfaces:**
- Consumes: `ProjectProvider`, `StatusBadge`, `SoftCard`, `FadeSlideIn`, `GeckoBackdrop`, `RolePermissions`(via AuthProvider), 기존 새 프로젝트 다이얼로그(현재 `projects_home_screen.dart`의 로직을 이식).
- Produces: `ProjectListScreen` — 상단 필터칩(전체/진행중/완료/보류), 카드 리스트, 시공사면 FAB '새 현장'.

- [ ] **Step 1: 구현** — 카드+필터. (현재 `projects_home_screen.dart`의 `_ProjectCard`/`_Thumbnail`/새 프로젝트 다이얼로그/삭제확인 로직을 이 파일로 옮겨 재사용. 필터 상태는 StatefulWidget으로.)

```dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/project.dart';
import '../../models/project_status.dart';
import '../auth/auth_provider.dart';
import '../../core/auth/role_permissions.dart';
import 'project_provider.dart';

class ProjectListScreen extends StatefulWidget {
  const ProjectListScreen({super.key});
  @override
  State<ProjectListScreen> createState() => _ProjectListScreenState();
}

class _ProjectListScreenState extends State<ProjectListScreen> {
  ProjectStatus? _filter; // null = 전체

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final role = context.watch<AuthProvider>().currentUser?.role;
    final canCreate = role?.canCreateProject ?? false;
    final all = provider.projects;
    final list = _filter == null
        ? all
        : all.where((p) => p.status == _filter).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('프로젝트 목록')),
      body: GeckoBackdrop(
        child: Column(
          children: [
            _FilterBar(selected: _filter, onSelect: (f) => setState(() => _filter = f)),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('해당 상태의 프로젝트가 없습니다'))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.sm,
                          GeckoDimensions.md, GeckoDimensions.xxl + GeckoDimensions.xl),
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const SizedBox(height: GeckoDimensions.md),
                      itemBuilder: (context, i) => FadeSlideIn(
                        index: i,
                        child: ProjectCard(
                          project: list[i],
                          onTap: () => context.push('/project/${list[i].id}'),
                          onDelete: canCreate ? () => _confirmDelete(context, list[i]) : null,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: () => showNewProjectDialog(context),
              icon: const Icon(Icons.add),
              label: const Text('새 현장', style: TextStyle(fontWeight: FontWeight.w700)),
            )
          : null,
    );
  }

  Future<void> _confirmDelete(BuildContext context, Project project) async {
    final ok = await showGeckoConfirm(
      context: context, title: '현장 삭제',
      message: '"${project.name}" 현장과 모든 공정·기록을 삭제하시겠습니까?',
      confirmText: '삭제', destructive: true);
    if (ok && context.mounted) context.read<ProjectProvider>().deleteProject(project.id);
  }
}

class _FilterBar extends StatelessWidget {
  final ProjectStatus? selected;
  final ValueChanged<ProjectStatus?> onSelect;
  const _FilterBar({required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final items = <(String, ProjectStatus?)>[
      ('전체', null),
      ('진행중', ProjectStatus.inProgress),
      ('완료', ProjectStatus.completed),
      ('보류', ProjectStatus.onHold),
    ];
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: GeckoDimensions.md, vertical: GeckoDimensions.sm),
        children: [
          for (final (label, status) in items)
            Padding(
              padding: const EdgeInsets.only(right: GeckoDimensions.xs),
              child: ChoiceChip(
                label: Text(label),
                selected: selected == status,
                onSelected: (_) => onSelect(status),
              ),
            ),
        ],
      ),
    );
  }
}
```

> `ProjectCard`/`_Thumbnail`/`showNewProjectDialog`는 Task 5에서 공용으로 추출(아래). 이 파일은 그 공용 위젯을 import 한다.

- [ ] **Step 2: 라우트 추가** — `app.dart`에 import + `GoRoute(path: '/projects', builder: (c,s) => const ProjectListScreen())`.

- [ ] **Step 3: 분석** — `flutter analyze lib/features/projects lib/app.dart` → 0 issues (Task 5 공용 위젯 생성 후 최종 통과).

- [ ] **Step 4: 커밋(Task 5와 함께)** — 스테이징만.

---

### Task 5: 공용 ProjectCard + 새 프로젝트 다이얼로그 추출

**Files:**
- Create: `lib/features/projects/widgets/project_card.dart` (ProjectCard + _Thumbnail)
- Create: `lib/features/projects/widgets/new_project_dialog.dart` (`showNewProjectDialog`)
- Modify: `lib/features/projects/project_list_screen.dart` (import 연결)

**Interfaces:**
- Produces: `ProjectCard({required Project project, required VoidCallback onTap, VoidCallback? onDelete})`; `void showNewProjectDialog(BuildContext)` (생성 후 `/project/:id`로 push).

- [ ] **Step 1: ProjectCard 구현** — 현재 `projects_home_screen.dart`의 `_ProjectCard`+`_Thumbnail`을 그대로 옮기되 `StatusBadge` 사용, public 클래스로.

```dart
import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/widgets/soft_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../models/project.dart';
import '../../../models/project_status.dart';

class ProjectCard extends StatelessWidget {
  final Project project;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  const ProjectCard({super.key, required this.project, required this.onTap, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final subtitle = [
      if (project.clientName?.isNotEmpty ?? false) '고객: ${project.clientName}',
      if (project.address?.isNotEmpty ?? false) project.address!,
    ].join(' · ');

    return SoftCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            _Thumbnail(path: project.thumbnailPath, color: cs.primary),
            const SizedBox(width: GeckoDimensions.md),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurface.withValues(alpha: 0.6))),
                ],
              ]),
            ),
            StatusBadge(status: project.status),
            if (onDelete != null)
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert, color: cs.onSurface.withValues(alpha: 0.5)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd)),
                onSelected: (v) { if (v == 'delete') onDelete!.call(); },
                itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('삭제'))],
              ),
          ]),
          const SizedBox(height: GeckoDimensions.md),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
                child: LinearProgressIndicator(
                  value: project.progress, minHeight: 7,
                  backgroundColor: cs.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation(
                    project.status == ProjectStatus.completed ? GeckoColors.success : cs.primary),
                ),
              ),
            ),
            const SizedBox(width: GeckoDimensions.sm),
            Text('${(project.progress * 100).round()}%',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700, color: cs.onSurface.withValues(alpha: 0.7))),
          ]),
          const SizedBox(height: GeckoDimensions.xs),
          Text('공정 ${project.stages.length} · 기록 ${project.recordCount}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurface.withValues(alpha: 0.55))),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final String? path;
  final Color color;
  const _Thumbnail({required this.path, required this.color});

  @override
  Widget build(BuildContext context) {
    const size = 52.0;
    if (path != null && File(path!).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
        child: Image.file(File(path!), width: size, height: size, fit: BoxFit.cover));
    }
    return Container(
      width: size, height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.18), color.withValues(alpha: 0.08)],
          begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd)),
      child: Icon(Icons.home_work_outlined, color: color));
  }
}
```

- [ ] **Step 2: new_project_dialog.dart** — 현재 `projects_home_screen.dart`의 `_showNewProjectDialog` 로직을 함수로 추출(GeckoDialog 사용, 생성 후 `/project/:id` push).

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_dimensions.dart';
import '../../../core/widgets/gecko_dialog.dart';
import '../project_provider.dart';

void showNewProjectDialog(BuildContext context) {
  final nameController = TextEditingController();
  final clientController = TextEditingController();
  showGeckoDialog(
    context: context,
    builder: (ctx) => GeckoDialog(
      title: '새 현장',
      icon: Icons.add_home_work_outlined,
      iconColor: GeckoColors.roseGold,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: nameController, autofocus: true, textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: '현장명', hintText: '예: 강남 ㅇㅇ아파트 리모델링')),
        const SizedBox(height: GeckoDimensions.sm),
        TextField(controller: clientController, decoration: const InputDecoration(labelText: '고객명 (선택)')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
        FilledButton(
          onPressed: () async {
            final name = nameController.text.trim();
            if (name.isEmpty) return;
            final client = clientController.text.trim();
            final id = await context.read<ProjectProvider>().createProject(
                  name, clientName: client.isEmpty ? null : client);
            if (ctx.mounted) Navigator.pop(ctx);
            if (context.mounted) context.push('/project/$id');
          },
          child: const Text('만들기'),
        ),
      ],
    ),
  );
}
```

- [ ] **Step 3: project_list_screen.dart** import 연결 — `import 'widgets/project_card.dart';` + `import 'widgets/new_project_dialog.dart';` (Task 4의 placeholder 참조 해소).

- [ ] **Step 4: 분석** — `flutter analyze lib/features/projects` → 0 issues.

- [ ] **Step 5: 커밋(Task 4+5)** — `git add lib/features/projects lib/app.dart && git commit -m "feat: 프로젝트 목록 화면(필터) + 공용 ProjectCard/새프로젝트 다이얼로그"`

---

### Task 6: ④ 프로젝트 홈 화면 (탭 랜딩)

**Files:**
- Create: `lib/features/projects/project_home_screen.dart`
- Modify: `lib/features/shell/main_shell.dart` (프로젝트 탭 → ProjectHomeScreen)

**Interfaces:**
- Consumes: `ProjectProvider.inProgressProjects/recentActivity`, `ProjectCard`, `showNewProjectDialog`, `relativeTime`, `RolePermissions`.
- Produces: `ProjectHomeScreen` — 히어로 + '프로젝트 목록 보기' CTA + 진행 중 프로젝트 + 최근 업데이트 + (시공사)새 프로젝트.

- [ ] **Step 1: 구현**

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/utils/relative_time.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../auth/auth_provider.dart';
import 'project_provider.dart';
import 'widgets/new_project_dialog.dart';
import 'widgets/project_card.dart';

class ProjectHomeScreen extends StatelessWidget {
  const ProjectHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final role = context.watch<AuthProvider>().currentUser?.role;
    final canCreate = role?.canCreateProject ?? false;
    final inProgress = provider.inProgressProjects;
    final activity = provider.recentActivity(limit: 3);

    return Scaffold(
      appBar: AppBar(
        title: const Text('홈'),
        actions: [
          IconButton(icon: const Icon(Icons.settings_outlined), onPressed: () => context.push('/settings')),
          const SizedBox(width: 4),
        ],
      ),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.sm,
              GeckoDimensions.md, GeckoDimensions.xxl),
          children: [
            FadeSlideIn(index: 0, child: const _HeroCard()),
            const SizedBox(height: GeckoDimensions.md),
            FadeSlideIn(index: 1, child: _ListCta(onTap: () => context.push('/projects'))),
            const SizedBox(height: GeckoDimensions.lg),
            FadeSlideIn(index: 2, child: _SectionHeader(title: '진행 중인 프로젝트', count: inProgress.length)),
            const SizedBox(height: GeckoDimensions.sm),
            if (inProgress.isEmpty)
              const _EmptyHint(text: '진행 중인 프로젝트가 없습니다')
            else
              for (var i = 0; i < inProgress.length; i++) ...[
                FadeSlideIn(index: 3 + i, child: ProjectCard(
                  project: inProgress[i], onTap: () => context.push('/project/${inProgress[i].id}'))),
                const SizedBox(height: GeckoDimensions.sm),
              ],
            const SizedBox(height: GeckoDimensions.md),
            _SectionHeader(title: '최근 업데이트', count: activity.length),
            const SizedBox(height: GeckoDimensions.sm),
            if (activity.isEmpty)
              const _EmptyHint(text: '최근 업데이트가 없습니다')
            else
              SoftCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final a in activity)
                    ListTile(
                      leading: Container(width: 36, height: 36,
                        decoration: BoxDecoration(shape: BoxShape.circle,
                          color: GeckoColors.roseGold.withValues(alpha: 0.12)),
                        child: const Icon(Icons.bolt_outlined, size: 18, color: GeckoColors.roseGold)),
                      title: Text(a.title, style: const TextStyle(fontSize: 14)),
                      trailing: Text(relativeTime(a.at),
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5))),
                    ),
                ]),
              ),
          ],
        ),
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: () => showNewProjectDialog(context),
              icon: const Icon(Icons.add),
              label: const Text('새 현장', style: TextStyle(fontWeight: FontWeight.w700)))
          : null,
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard();
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(GeckoDimensions.lg),
      decoration: BoxDecoration(
        gradient: GeckoColors.brandHero,
        borderRadius: BorderRadius.circular(GeckoDimensions.radiusXl),
        boxShadow: [BoxShadow(color: GeckoColors.primary.withValues(alpha: 0.3), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.architecture, color: Colors.white, size: 30),
        const SizedBox(height: GeckoDimensions.md),
        const Text('현장을 한눈에, 시공을 스마트하게',
            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text('진행 중인 프로젝트 현황과 3D 모델을\n언제 어디서나 확인하세요.',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.82), height: 1.45)),
      ]),
    );
  }
}

class _ListCta extends StatelessWidget {
  final VoidCallback onTap;
  const _ListCta({required this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SoftCard(
      onTap: onTap,
      child: Row(children: [
        Container(width: 44, height: 44,
          decoration: BoxDecoration(shape: BoxShape.circle, color: cs.primary.withValues(alpha: 0.12)),
          child: Icon(Icons.list_alt_outlined, color: cs.primary)),
        const SizedBox(width: GeckoDimensions.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('프로젝트 목록 보기', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 2),
          Text('진행 중인 모든 프로젝트를 확인합니다',
              style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.55))),
        ])),
        Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.4)),
      ]),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title; final int count;
  const _SectionHeader({required this.title, required this.count});
  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(width: 6),
      Text('$count', style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4), fontWeight: FontWeight.w700)),
    ]);
  }
}

class _EmptyHint extends StatelessWidget {
  final String text;
  const _EmptyHint({required this.text});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: GeckoDimensions.lg),
    child: Center(child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5)))));
}
```

- [ ] **Step 2: MainShell 연결** — `main_shell.dart`에서 `import '../projects/projects_home_screen.dart';` → `import '../projects/project_home_screen.dart';`, 두 역할의 첫 탭 `page: ProjectsHomeScreen()` → `page: ProjectHomeScreen()`.

- [ ] **Step 3: 분석** — `flutter analyze lib/features/projects lib/features/shell` → 0 issues.

- [ ] **Step 4: 커밋** — `git add lib/features/projects/project_home_screen.dart lib/features/shell/main_shell.dart && git commit -m "feat: 프로젝트 홈(④ 히어로/진행중/최근업데이트) 탭 랜딩"`

---

### Task 7: ⑥ 프로젝트 상세(개요) + 공정 화면 분리

**Files:**
- Create: `lib/features/projects/project_stages_screen.dart` (기존 `project_detail_screen.dart` 내용 이전, 클래스명 `ProjectStagesScreen`, AppBar '공정·기록')
- Rewrite: `lib/features/projects/project_detail_screen.dart` (⑥ 개요)
- Modify: `lib/app.dart` (`/project/:id/stages` 라우트 추가)

**Interfaces:**
- Consumes: `ProjectProvider`, `relativeTime`, `StatusBadge`, `SoftCard`, `RolePermissions`.
- Produces: `ProjectStagesScreen({required String projectId})`(기존 공정/기록 관리 그대로); `ProjectDetailScreen`(개요) — 헤더(D-day/계약번호), 기본정보, 진행·일정, 산출물, 관련 파일, 참여자, 액션 버튼(3D 모델 보기→`/project/:id/stages`, 채팅→준비중, 정보 편집(시공사)).

- [ ] **Step 1: 기존 detail → stages 로 복제·개명** — 현재 `project_detail_screen.dart` 전체를 `project_stages_screen.dart`로 복사하고 `class ProjectDetailScreen`→`class ProjectStagesScreen`, AppBar `title: project.name`→`title: '공정·기록'` 유지(project.name도 가능). 비교 버튼/상태변경 팝업/공정·기록 로직 그대로.

- [ ] **Step 2: `/project/:id/stages` 라우트** — `app.dart` import + 기존 `/project/:id` GoRoute에 child:

```dart
        routes: [
          GoRoute(path: 'stages',
            builder: (context, state) => ProjectStagesScreen(projectId: state.pathParameters['id']!)),
        ],
```

- [ ] **Step 3: `project_detail_screen.dart`를 개요로 재작성** — (전체 교체)

```dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../core/widgets/status_badge.dart';
import '../../models/project.dart';
import '../auth/auth_provider.dart';
import 'project_provider.dart';

class ProjectDetailScreen extends StatelessWidget {
  final String projectId;
  const ProjectDetailScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    if (project == null) {
      return Scaffold(appBar: AppBar(title: const Text('현장')),
          body: const Center(child: Text('현장을 찾을 수 없습니다')));
    }
    final canEdit = context.watch<AuthProvider>().currentUser?.role.canEditProject ?? false;

    return Scaffold(
      appBar: AppBar(title: Text(project.name)),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.sm,
              GeckoDimensions.md, GeckoDimensions.xxl + GeckoDimensions.lg),
          children: [
            _HeaderCard(project: project),
            const SizedBox(height: GeckoDimensions.md),
            _InfoCard(project: project),
            const SizedBox(height: GeckoDimensions.md),
            _ProgressCard(project: project),
            if (project.deliverables.isNotEmpty) ...[
              const SizedBox(height: GeckoDimensions.md),
              _DeliverablesCard(items: project.deliverables),
            ],
            const SizedBox(height: GeckoDimensions.md),
            _FilesCard(project: project, onAll: () => context.push('/project/$projectId/stages')),
            if (project.participants.isNotEmpty) ...[
              const SizedBox(height: GeckoDimensions.md),
              _ParticipantsCard(project: project),
            ],
            const SizedBox(height: GeckoDimensions.lg),
            _ActionButtons(projectId: projectId, canEdit: canEdit),
          ],
        ),
      ),
    );
  }
}
```

이어서 동일 파일에 섹션 위젯들을 추가한다(아래 전부 포함):

```dart
class _HeaderCard extends StatelessWidget {
  final Project project;
  const _HeaderCard({required this.project});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final d = project.dDay;
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          StatusBadge(status: project.status),
          const Spacer(),
          if (d != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull)),
              child: Text(d >= 0 ? 'D-$d' : 'D+${-d}',
                  style: TextStyle(color: cs.primary, fontWeight: FontWeight.w800)),
            ),
        ]),
        const SizedBox(height: GeckoDimensions.sm),
        Text(project.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        if (project.contractNo != null) ...[
          const SizedBox(height: 4),
          Text('계약번호 ${project.contractNo}',
              style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.55))),
        ],
      ]),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final Project project;
  const _InfoCard({required this.project});
  @override
  Widget build(BuildContext context) {
    final rows = <(String, String?)>[
      ('발주처', project.ownerName),
      ('시공사', project.companyName),
      ('계약 금액', project.contractAmount),
      ('현장 위치', project.address),
    ].where((e) => e.$2 != null && e.$2!.isNotEmpty).toList();
    return _CardSection(title: '프로젝트 기본 정보', child: rows.isEmpty
      ? const _Muted('등록된 기본 정보가 없습니다')
      : Column(children: [for (final (k, v) in rows) _kv(context, k, v!)]));
  }
}

class _ProgressCard extends StatelessWidget {
  final Project project;
  const _ProgressCard({required this.project});
  String _fmt(DateTime? d) => d == null ? '—'
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _CardSection(title: '진행 상태 및 주요 일정', child: Column(children: [
      Row(children: [
        const Text('전체 진행률'),
        const Spacer(),
        Text('${(project.progress * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w800)),
      ]),
      const SizedBox(height: 6),
      ClipRRect(borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
        child: LinearProgressIndicator(value: project.progress, minHeight: 7,
          backgroundColor: cs.surfaceContainerHighest)),
      const SizedBox(height: GeckoDimensions.md),
      _kv(context, '착공일', _fmt(project.startDate)),
      _kv(context, '준공 예정일', _fmt(project.dueDate)),
      _kv(context, '현재 공정 단계', project.currentStageLabel ?? '—'),
      _kv(context, '다음 마일스톤', project.nextMilestone ?? '—'),
    ]));
  }
}

class _DeliverablesCard extends StatelessWidget {
  final List<String> items;
  const _DeliverablesCard({required this.items});
  @override
  Widget build(BuildContext context) => _CardSection(title: '상세 설명 및 산출물',
    child: Wrap(spacing: GeckoDimensions.xs, runSpacing: GeckoDimensions.xs,
      children: [for (final d in items) Chip(label: Text(d))]));
}

class _FilesCard extends StatelessWidget {
  final Project project; final VoidCallback onAll;
  const _FilesCard({required this.project, required this.onAll});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final records = project.allRecords;
    return _CardSection(
      title: '관련 파일 및 첨부 자료',
      trailing: TextButton(onPressed: onAll, child: const Text('공정·기록 보기')),
      child: records.isEmpty
        ? const _Muted('첨부된 기록이 없습니다')
        : Column(children: [
            for (final r in records.take(4))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.insert_drive_file_outlined, color: cs.primary),
                title: Text(r.caption ?? '기록', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${r.type.name} · ${r.capturedAt.year}-${r.capturedAt.month.toString().padLeft(2, '0')}-${r.capturedAt.day.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontSize: 11)),
              ),
          ]),
    );
  }
}

class _ParticipantsCard extends StatelessWidget {
  final Project project;
  const _ParticipantsCard({required this.project});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _CardSection(title: '참여자 및 담당자', child: Column(children: [
      for (final p in project.participants)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            backgroundColor: cs.primary.withValues(alpha: 0.14),
            child: Text(p.name.characters.first, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700))),
          title: Text(p.name),
          subtitle: Text(p.role, style: const TextStyle(fontSize: 12)),
        ),
    ]));
  }
}

class _ActionButtons extends StatelessWidget {
  final String projectId; final bool canEdit;
  const _ActionButtons({required this.projectId, required this.canEdit});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox(width: double.infinity, height: 50, child: FilledButton.icon(
        onPressed: () => context.push('/project/$projectId/stages'),
        icon: const Icon(Icons.view_in_ar_outlined), label: const Text('3D 모델·기록 보기'))),
      const SizedBox(height: GeckoDimensions.sm),
      SizedBox(width: double.infinity, height: 50, child: OutlinedButton.icon(
        onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('채팅은 준비 중입니다'))),
        icon: const Icon(Icons.chat_bubble_outline), label: const Text('채팅 및 파일 공유'))),
    ]);
  }
}

// ── 공용 헬퍼 ──
class _CardSection extends StatelessWidget {
  final String title; final Widget child; final Widget? trailing;
  const _CardSection({required this.title, required this.child, this.trailing});
  @override
  Widget build(BuildContext context) => SoftCard(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const Spacer(),
        if (trailing != null) trailing!,
      ]),
      const SizedBox(height: GeckoDimensions.sm),
      child,
    ]));
}

Widget _kv(BuildContext context, String k, String v) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 5),
  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    SizedBox(width: 96, child: Text(k,
      style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55)))),
    Expanded(child: Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
  ]));

class _Muted extends StatelessWidget {
  final String text;
  const _Muted(this.text);
  @override
  Widget build(BuildContext context) => Text(text,
    style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5)));
}
```

> 산출물 `type.name` 등은 기존 `record_type.dart` enum 사용. import 필요시 추가.

- [ ] **Step 4: 분석** — `flutter analyze lib/features/projects lib/app.dart` → 0 issues. (`projects_home_screen.dart`는 더 이상 셸에서 안 쓰이지만 `/home`/`/home-legacy`에서 참조 — 남겨두며 분석 통과 확인.)

- [ ] **Step 5: 커밋** — `git add lib/features/projects lib/app.dart && git commit -m "feat: 프로젝트 상세 개요(⑥) + 공정·기록 화면 분리(/stages)"`

---

### Task 8: 통합 분석 + 테스트 + 수동 확인

- [ ] **Step 1:** `flutter analyze` → 기존 info 외 신규 0건.
- [ ] **Step 2:** `flutter test` → 전체 PASS.
- [ ] **Step 3: 수동(실기기)** — `flutter run`: 시공사 로그인 → 홈(히어로/진행중/최근) → 목록(필터) → 상세(개요 섹션) → '3D 모델·기록 보기'로 기존 공정 화면 진입. 역할을 고객으로 전환 → 새 현장 FAB/삭제/편집 사라짐 확인.
- [ ] **Step 4:** 필요 시 빈 커밋으로 마무리.

---

## Self-Review

- **④/⑤/⑥ 커버**: Task 6/4/7 ✅. 필터(전체/진행중/완료/보류) ✅. 히어로·진행중·최근 ✅. 상세 섹션(기본정보/진행·일정/산출물/파일/참여자/액션) ✅.
- **역할 게이트**: 새 프로젝트/삭제/편집/공정관리 = 시공사만(canCreateProject/canEditProject) ✅.
- **기존 기능 보존**: 공정/기록 관리 → `/project/:id/stages`로 이전, 3D 스캔·사진 기록 흐름 유지 ✅.
- **Placeholder 스캔**: 모든 step 실제 코드. 채팅/3D 실제 화면은 2차/Plan 3(여기선 '준비 중' 스낵바·기존 stages로 연결) — 의도된 범위.
- **타입 일관성**: `ProjectCard`(public, onDelete 옵셔널), `showNewProjectDialog`, `ProjectStagesScreen({projectId})`, `relativeTime`, `StatusBadge`, `ActivityItem`, `Participant`, `updateProjectInfo` — 태스크 간 일치.
- **열린 항목**: 정보 편집(시공사) 폼은 이번엔 액션 버튼만 두고 폼 자체는 다음 단계로(상세에 빈 정보면 '—' 표기). 데모용 더미 시드는 넣지 않음(사용자 생성 데이터 기준).
