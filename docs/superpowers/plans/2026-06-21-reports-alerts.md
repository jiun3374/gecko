# 알림·보고서 Implementation Plan (Plan 5 / 2차)

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans.

**Goal:** 와이어프레임 ⑲알림 및 보고서·⑳보고서 상세를 로컬 목업으로 구현한다. 시공사=알림 전송·보고서 생성, 고객=수신·열람.

**Architecture:** `Project`에 `reports`/`alerts` 리스트 추가. 보고서 "생성"·알림 "전송"은 로컬 레코드 생성(실제 PDF/푸시 없음). ProjectProvider에 추가/삭제/이력. 시공사는 관리 허브에서, 고객은 '알림·보고서' 탭에서 진입(읽기 전용). 역할 `RolePermissions`(시공사 = canEditBudgetSchedule 재사용으로 생성권한 판정).

## Global Constraints
- 색상 하드코딩 금지. 파이프라인/저장키 무손상('projects'에 필드 추가, 하위호환). 한국어 존댓말. `flutter analyze` 신규 0건. 브랜치 `feature/platform-skeleton`.
- 생성/전송 = 시공사만. 고객은 목록·상세 열람만.

---

### Task 1: 모델 — AlertTarget / ProjectAlert / Report + Project 확장

**Files:**
- Create: `lib/models/alert_target.dart`, `lib/models/project_alert.dart`, `lib/models/report.dart`
- Modify: `lib/models/project.dart`
- Test: `test/models/report_models_test.dart`

**Interfaces:**
- `enum AlertTarget { client, all }` + label(고객/전체) + `alertTargetFromName`
- `class ProjectAlert { String id, projectId, stageName; AlertTarget target; String message; DateTime sentAt; toJson/fromJson }`
- `class Report { String id, projectId, title, type, format; String authorName; bool includePhotos; String summary; DateTime createdAt; toJson/fromJson }`
- Project: `List<Report> reports; List<ProjectAlert> alerts;` + 직렬화.

- [ ] **Step 1: 실패 테스트**

```dart
// test/models/report_models_test.dart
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
    final p = Project(id: 'p', name: 'n', createdAt: DateTime(2025, 1, 1),
      reports: [Report(id: 'r1', projectId: 'p', title: '진행 현황 보고서', type: '진행 현황',
        format: 'PDF', authorName: '홍길동', includePhotos: true, summary: '요약',
        createdAt: DateTime(2025, 6, 10))],
      alerts: [ProjectAlert(id: 'a1', projectId: 'p', stageName: '골조 공사',
        target: AlertTarget.client, message: '검수 요청', sentAt: DateTime(2025, 6, 10))]);
    final back = Project.fromJson(p.toJson());
    expect(back.reports.first.title, '진행 현황 보고서');
    expect(back.reports.first.includePhotos, true);
    expect(back.alerts.first.target, AlertTarget.client);
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현**

`lib/models/alert_target.dart`:

```dart
enum AlertTarget { client, all }

extension AlertTargetLabel on AlertTarget {
  String get label => switch (this) {
        AlertTarget.client => '고객',
        AlertTarget.all => '전체',
      };
}

AlertTarget alertTargetFromName(String? name) =>
    AlertTarget.values.firstWhere((t) => t.name == name, orElse: () => AlertTarget.all);
```

`lib/models/project_alert.dart`:

```dart
import 'alert_target.dart';

/// 시공 단계 변경 등 고객/전체에 보낸 알림 레코드(로컬).
class ProjectAlert {
  final String id;
  final String projectId;
  String stageName;
  AlertTarget target;
  String message;
  final DateTime sentAt;

  ProjectAlert({required this.id, required this.projectId, required this.stageName,
    required this.target, required this.message, required this.sentAt});

  Map<String, dynamic> toJson() => {
        'id': id, 'projectId': projectId, 'stageName': stageName,
        'target': target.name, 'message': message, 'sentAt': sentAt.toIso8601String(),
      };
  factory ProjectAlert.fromJson(Map<String, dynamic> j) => ProjectAlert(
        id: j['id'] as String, projectId: j['projectId'] as String,
        stageName: j['stageName'] as String, target: alertTargetFromName(j['target'] as String?),
        message: j['message'] as String, sentAt: DateTime.parse(j['sentAt'] as String));
}
```

`lib/models/report.dart`:

```dart
/// 진행 보고서 레코드(로컬 목업 — 실제 PDF 없음).
class Report {
  final String id;
  final String projectId;
  String title;
  String type;
  String format; // 'PDF' 등
  String authorName;
  bool includePhotos;
  String summary;
  final DateTime createdAt;

  Report({required this.id, required this.projectId, required this.title,
    required this.type, required this.format, required this.authorName,
    required this.includePhotos, required this.summary, required this.createdAt});

  Map<String, dynamic> toJson() => {
        'id': id, 'projectId': projectId, 'title': title, 'type': type,
        'format': format, 'authorName': authorName, 'includePhotos': includePhotos,
        'summary': summary, 'createdAt': createdAt.toIso8601String(),
      };
  factory Report.fromJson(Map<String, dynamic> j) => Report(
        id: j['id'] as String, projectId: j['projectId'] as String,
        title: j['title'] as String, type: j['type'] as String, format: j['format'] as String,
        authorName: j['authorName'] as String, includePhotos: j['includePhotos'] as bool? ?? false,
        summary: j['summary'] as String? ?? '', createdAt: DateTime.parse(j['createdAt'] as String));
}
```

`project.dart` — import 둘, 필드/생성자/초기화/직렬화:

필드(scheduleItems 옆): `List<Report> reports;` `List<ProjectAlert> alerts;`
생성자 옵셔널: `List<Report>? reports,` `List<ProjectAlert>? alerts,`
초기화: `reports = reports ?? [],` `alerts = alerts ?? [],`
toJson: `'reports': reports.map((e) => e.toJson()).toList(),` `'alerts': alerts.map((e) => e.toJson()).toList(),`
fromJson:
```dart
        reports: (json['reports'] as List?)?.map((e) => Report.fromJson(e as Map<String, dynamic>)).toList() ?? [],
        alerts: (json['alerts'] as List?)?.map((e) => ProjectAlert.fromJson(e as Map<String, dynamic>)).toList() ?? [],
```

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 커밋** — `git add lib/models/alert_target.dart lib/models/project_alert.dart lib/models/report.dart lib/models/project.dart test/models/report_models_test.dart && git commit -m "feat: Report/ProjectAlert 모델 + Project 확장"`

---

### Task 2: ProjectProvider — 보고서/알림 + 이력

**Files:**
- Modify: `lib/features/projects/project_provider.dart`
- Test: `test/features/project_provider_reports_test.dart`

**Interfaces:**
- `Future<void> addReport(String projectId, Report)`; `Future<void> removeReport(String projectId, String reportId)`; `Report? findReport(String projectId, String reportId)`
- `Future<void> sendAlert(String projectId, ProjectAlert)`
- `List<CommItem> commsHistory(String projectId)` (alerts+reports 최신순). `class CommItem { String title, subtitle; DateTime at; }`

- [ ] **Step 1: 실패 테스트**

```dart
// test/features/project_provider_reports_test.dart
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
    await p.addReport(id, Report(id: 'r1', projectId: id, title: '진행', type: 't',
      format: 'PDF', authorName: 'x', includePhotos: false, summary: 's',
      createdAt: DateTime(2025, 6, 1)));
    expect(p.findReport(id, 'r1')!.title, '진행');
    await p.sendAlert(id, ProjectAlert(id: 'a1', projectId: id, stageName: '골조',
      target: AlertTarget.client, message: 'm', sentAt: DateTime(2025, 6, 2)));
    expect(p.commsHistory(id).length, 2);
    expect(p.commsHistory(id).first.at, DateTime(2025, 6, 2)); // 최신 우선
    await p.removeReport(id, 'r1');
    expect(p.findReport(id, 'r1'), isNull);
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현** — import(`report.dart`, `project_alert.dart`) + 클래스에 추가:

```dart
  Future<void> addReport(String projectId, Report r) async {
    final p = getProject(projectId);
    if (p == null) return;
    p.reports.add(r);
    await _persist();
  }

  Future<void> removeReport(String projectId, String reportId) async {
    final p = getProject(projectId);
    if (p == null) return;
    p.reports.removeWhere((r) => r.id == reportId);
    await _persist();
  }

  Report? findReport(String projectId, String reportId) {
    final p = getProject(projectId);
    if (p == null) return null;
    final i = p.reports.indexWhere((r) => r.id == reportId);
    return i == -1 ? null : p.reports[i];
  }

  Future<void> sendAlert(String projectId, ProjectAlert a) async {
    final p = getProject(projectId);
    if (p == null) return;
    p.alerts.add(a);
    await _persist();
  }

  /// 알림 전송 + 보고서 생성 이력을 최신순으로 합친 피드.
  List<CommItem> commsHistory(String projectId) {
    final p = getProject(projectId);
    if (p == null) return [];
    final items = <CommItem>[
      for (final a in p.alerts)
        CommItem(title: '${a.stageName} 알림', subtitle: '${a.target.label} · 전송 완료', at: a.sentAt),
      for (final r in p.reports)
        CommItem(title: '${r.title} 생성', subtitle: '${r.format} · 저장 완료', at: r.createdAt),
    ]..sort((x, y) => y.at.compareTo(x.at));
    return items;
  }
```

import `report.dart`/`project_alert.dart` 상단 추가. 파일 끝(클래스 밖)에:

```dart
/// 알림/보고서 합산 이력 항목.
class CommItem {
  final String title;
  final String subtitle;
  final DateTime at;
  const CommItem({required this.title, required this.subtitle, required this.at});
}
```

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 커밋** — `git add lib/features/projects/project_provider.dart test/features/project_provider_reports_test.dart && git commit -m "feat: ProjectProvider 보고서/알림 + 이력"`

---

### Task 3: ⑲ 알림 및 보고서 화면

**Files:**
- Create: `lib/features/reports/reports_screen.dart`
- Modify: `lib/app.dart` (`/project/:id/reports`), `lib/features/management/project_manage_hub.dart`('알림·보고서' → 진입)

**Interfaces:** `ReportsScreen({required String projectId})` — (시공사)단계별 알림 전송 + 보고서 생성 카드, (양 역할)최근 보고서·이력. 보고서 탭→`/project/:id/report/:rid`.

- [ ] **Step 1: 구현**

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/utils/relative_time.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/alert_target.dart';
import '../../models/project_alert.dart';
import '../../models/report.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';

class ReportsScreen extends StatelessWidget {
  final String projectId;
  const ReportsScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    final user = context.watch<AuthProvider>().currentUser;
    final canSend = user?.role.canEditBudgetSchedule ?? false;
    if (project == null) {
      return Scaffold(appBar: AppBar(title: const Text('알림·보고서')),
          body: const Center(child: Text('현장을 찾을 수 없습니다')));
    }
    final history = context.watch<ProjectProvider>().commsHistory(projectId);

    return Scaffold(
      appBar: AppBar(title: const Text('알림·보고서')),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.md,
              GeckoDimensions.md, GeckoDimensions.xxl + GeckoDimensions.lg),
          children: [
            if (canSend) ...[
              SoftCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _cardTitle(context, '단계별 알림 전송'),
                const SizedBox(height: GeckoDimensions.sm),
                FilledButton.icon(
                  onPressed: () => _alertDialog(context, project.stages.map((s) => s.name).toList()),
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text('알림 작성')),
              ])),
              const SizedBox(height: GeckoDimensions.md),
              SoftCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _cardTitle(context, '보고서 생성'),
                const SizedBox(height: GeckoDimensions.sm),
                FilledButton.icon(
                  onPressed: () => _reportDialog(context, user!.name, project.progress),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('보고서 생성')),
              ])),
              const SizedBox(height: GeckoDimensions.md),
            ],
            _cardTitle(context, '최근 생성 보고서'),
            const SizedBox(height: GeckoDimensions.sm),
            if (project.reports.isEmpty)
              const _Muted('생성된 보고서가 없습니다')
            else
              for (final r in project.reports.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: GeckoDimensions.sm),
                  child: SoftCard(
                    onTap: () => context.push('/project/$projectId/report/${r.id}'),
                    child: Row(children: [
                      Icon(Icons.picture_as_pdf_outlined, color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: GeckoDimensions.md),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${_d(r.createdAt)} 생성 · ${r.format}',
                            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
                      ])),
                      const Icon(Icons.chevron_right),
                    ]),
                  ),
                ),
            const SizedBox(height: GeckoDimensions.md),
            _cardTitle(context, '전송 및 생성 이력'),
            const SizedBox(height: GeckoDimensions.sm),
            if (history.isEmpty)
              const _Muted('이력이 없습니다')
            else
              SoftCard(padding: EdgeInsets.zero, child: Column(children: [
                for (final h in history)
                  ListTile(
                    leading: Icon(Icons.history, color: Theme.of(context).colorScheme.primary),
                    title: Text(h.title, style: const TextStyle(fontSize: 14)),
                    subtitle: Text(h.subtitle, style: const TextStyle(fontSize: 12)),
                    trailing: Text(relativeTime(h.at), style: const TextStyle(fontSize: 11)),
                  ),
              ])),
          ],
        ),
      ),
    );
  }

  Widget _cardTitle(BuildContext context, String t) =>
      Text(t, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700));
  String _d(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _alertDialog(BuildContext context, List<String> stages) {
    final stageCtl = TextEditingController(text: stages.isNotEmpty ? stages.first : '');
    final msg = TextEditingController();
    AlertTarget target = AlertTarget.client;
    showGeckoDialog(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => GeckoDialog(
        title: '단계별 알림 전송', icon: Icons.notifications_active_outlined, iconColor: GeckoColors.roseGold,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: stageCtl, decoration: const InputDecoration(labelText: '알림 대상 단계')),
          const SizedBox(height: GeckoDimensions.sm),
          Wrap(spacing: GeckoDimensions.xs, children: [
            for (final t in AlertTarget.values)
              ChoiceChip(label: Text(t.label), selected: target == t, onSelected: (_) => setLocal(() => target = t)),
          ]),
          const SizedBox(height: GeckoDimensions.sm),
          TextField(controller: msg, maxLines: 2, decoration: const InputDecoration(labelText: '알림 메시지')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () {
            if (stageCtl.text.trim().isEmpty) return;
            context.read<ProjectProvider>().sendAlert(projectId, ProjectAlert(
              id: const Uuid().v4(), projectId: projectId, stageName: stageCtl.text.trim(),
              target: target, message: msg.text.trim(), sentAt: DateTime.now()));
            Navigator.pop(ctx);
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('알림을 전송했습니다')));
          }, child: const Text('즉시 전송')),
        ],
      ),
    ));
  }

  void _reportDialog(BuildContext context, String author, double progress) {
    final type = TextEditingController(text: '진행 현황 보고서');
    bool includePhotos = true;
    showGeckoDialog(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => GeckoDialog(
        title: '보고서 생성', icon: Icons.description_outlined, iconColor: GeckoColors.roseGold,
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: type, decoration: const InputDecoration(labelText: '보고서 유형')),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('사진 포함'),
            value: includePhotos, onChanged: (v) => setLocal(() => includePhotos = v)),
          const Text('파일 형식: PDF', style: TextStyle(fontSize: 13)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () {
            final t = type.text.trim().isEmpty ? '진행 현황 보고서' : type.text.trim();
            context.read<ProjectProvider>().addReport(projectId, Report(
              id: const Uuid().v4(), projectId: projectId, title: t, type: t, format: 'PDF',
              authorName: author, includePhotos: includePhotos,
              summary: '전체 진행률 ${(progress * 100).round()}% 기준 자동 생성 보고서입니다.',
              createdAt: DateTime.now()));
            Navigator.pop(ctx);
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('보고서를 생성했습니다')));
          }, child: const Text('생성')),
        ],
      ),
    ));
  }
}

class _Muted extends StatelessWidget {
  final String text;
  const _Muted(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: GeckoDimensions.md),
    child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5))));
}
```

- [ ] **Step 2: 라우트 + 허브 연결** — `app.dart` import + `/project/:id` children에 `GoRoute(path: 'reports', builder: (c,s) => ReportsScreen(projectId: s.pathParameters['id']!))`. 허브의 '알림·보고서' tile onTap을 `() => context.push('/project/$projectId/reports')`로 교체(준비중 스낵바 제거).
- [ ] **Step 3: 분석** — 0.
- [ ] **Step 4: 커밋** — `git add lib/features/reports/reports_screen.dart lib/features/management/project_manage_hub.dart lib/app.dart && git commit -m "feat: 알림 및 보고서 화면(⑲)"`

---

### Task 4: ⑳ 보고서 상세 화면

**Files:**
- Create: `lib/features/reports/report_detail_screen.dart`
- Modify: `lib/app.dart` (`/project/:id/report/:rid`)

**Interfaces:** `ReportDetailScreen({required String projectId, required String reportId})` — 헤더(유형/형식) + 작성일/작성자 + 요약 + 공정 진행률(scheduleItems) + 첨부(목업) + 저장/다운로드(스낵바).

- [ ] **Step 1: 구현**

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/schedule_status.dart';
import '../projects/project_provider.dart';

class ReportDetailScreen extends StatelessWidget {
  final String projectId;
  final String reportId;
  const ReportDetailScreen({super.key, required this.projectId, required this.reportId});

  String _d(DateTime d) => '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final project = provider.getProject(projectId);
    final report = provider.findReport(projectId, reportId);
    if (project == null || report == null) {
      return Scaffold(appBar: AppBar(title: const Text('보고서')),
          body: const Center(child: Text('보고서를 찾을 수 없습니다')));
    }
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('보고서 상세')),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.md,
              GeckoDimensions.md, GeckoDimensions.xxl + GeckoDimensions.lg),
          children: [
            SoftCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(report.title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
                Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull)),
                  child: Text(report.format, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 11))),
              ]),
              const SizedBox(height: GeckoDimensions.sm),
              _kv(context, '작성일', _d(report.createdAt)),
              _kv(context, '작성자', report.authorName),
              _kv(context, '사진 포함', report.includePhotos ? '예' : '아니오'),
            ])),
            const SizedBox(height: GeckoDimensions.md),
            SoftCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('보고서 요약', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(report.summary, style: const TextStyle(height: 1.5)),
            ])),
            const SizedBox(height: GeckoDimensions.md),
            SoftCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('공정 진행률', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: GeckoDimensions.sm),
              _progRow(context, '전체', project.scheduleProgress),
              for (final s in project.scheduleItems)
                _progRow(context, s.name, s.status == ScheduleStatus.completed ? 1.0
                    : s.status == ScheduleStatus.inProgress ? 0.5 : 0.0),
            ])),
            const SizedBox(height: GeckoDimensions.lg),
            SizedBox(width: double.infinity, height: 50, child: FilledButton.icon(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('다운로드는 준비 중입니다'))),
              icon: const Icon(Icons.download_outlined), label: const Text('저장 / 다운로드'))),
          ],
        ),
      ),
    );
  }

  Widget _progRow(BuildContext context, String label, double v) {
    final cs = Theme.of(context).colorScheme;
    return Padding(padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        SizedBox(width: 88, child: Text(label, style: const TextStyle(fontSize: 13))),
        Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull),
          child: LinearProgressIndicator(value: v, minHeight: 6, backgroundColor: cs.surfaceContainerHighest))),
        const SizedBox(width: 8),
        Text('${(v * 100).round()}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      ]));
  }

  Widget _kv(BuildContext context, String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [
      SizedBox(width: 88, child: Text(k, style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55)))),
      Expanded(child: Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
    ]));
}
```

- [ ] **Step 2: 라우트** — `app.dart` import + `/project/:id` children에 `GoRoute(path: 'report/:rid', builder: (c,s) => ReportDetailScreen(projectId: s.pathParameters['id']!, reportId: s.pathParameters['rid']!))`.
- [ ] **Step 3: 분석** — 0.
- [ ] **Step 4: 커밋** — `git add lib/features/reports/report_detail_screen.dart lib/app.dart && git commit -m "feat: 보고서 상세(⑳)"`

---

### Task 5: 고객 '알림·보고서' 탭 연결

**Files:**
- Create: `lib/features/reports/reports_tab_screen.dart`
- Modify: `lib/features/shell/main_shell.dart` (고객 '알림·보고서' 탭 → ReportsTabScreen)

**Interfaces:** `ReportsTabScreen` — 프로젝트 목록 → `/project/:id/reports`(읽기 전용).

- [ ] **Step 1: 구현**

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../projects/project_provider.dart';

class ReportsTabScreen extends StatelessWidget {
  const ReportsTabScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>().projects;
    return Scaffold(
      appBar: AppBar(title: const Text('알림·보고서')),
      body: GeckoBackdrop(
        child: projects.isEmpty
            ? const Center(child: Text('프로젝트가 없습니다'))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.md,
                    GeckoDimensions.md, GeckoDimensions.xxl),
                itemCount: projects.length,
                separatorBuilder: (_, __) => const SizedBox(height: GeckoDimensions.sm),
                itemBuilder: (context, i) {
                  final p = projects[i];
                  final cs = Theme.of(context).colorScheme;
                  return FadeSlideIn(index: i, child: SoftCard(
                    onTap: () => context.push('/project/${p.id}/reports'),
                    child: Row(children: [
                      Container(width: 44, height: 44,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: cs.primary.withValues(alpha: 0.12)),
                        child: Icon(Icons.notifications_outlined, color: cs.primary)),
                      const SizedBox(width: GeckoDimensions.md),
                      Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                      Text('보고서 ${p.reports.length}', style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.55))),
                      const SizedBox(width: 6),
                      Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.4)),
                    ]),
                  ));
                },
              ),
      ),
    );
  }
}
```

- [ ] **Step 2: 탭 연결** — `main_shell.dart` import + 고객 탭 `_Tab(label: '알림·보고서', ... page: ComingSoonScreen(title: '알림·보고서'...))` → `page: ReportsTabScreen()`.
- [ ] **Step 3: 분석** — `flutter analyze lib` → 기존 info 외 0.
- [ ] **Step 4: 커밋** — `git add lib/features/reports/reports_tab_screen.dart lib/features/shell/main_shell.dart && git commit -m "feat: 고객 알림·보고서 탭 연결"`

---

### Task 6: 통합 검증

- [ ] **Step 1:** `flutter analyze` → 기존 info 외 0.
- [ ] **Step 2:** `flutter test` → 전체 PASS.
- [ ] **Step 3: 파이프라인 무손상** — `git diff --stat ca95c38 HEAD -- lib/services/api_service.dart lib/repositories/ lib/features/upload/ lib/features/processing/ lib/features/viewer/` 비어 있음.
- [ ] **Step 4: 수동** — 시공사: 관리→허브→알림·보고서→알림 전송/보고서 생성→이력·최근보고서 확인→보고서 상세. 고객 전환: 알림·보고서 탭→프로젝트→보고서 열람(전송/생성 버튼 없음=읽기전용).

---

## Self-Review
- **⑲/⑳ 커버**: Task 3/4 ✅. 알림 전송·보고서 생성·이력·상세(요약/진행률/다운로드) ✅.
- **역할**: 전송/생성 = `canEditBudgetSchedule`(시공사)만, 고객 열람 전용 ✅. 고객 탭 연결 Task 5 ✅.
- **목업 한계**: 실제 PDF/푸시 없음(스낵바·로컬 레코드). 진행률은 scheduleItems 기반(전체/단계). 첨부 파일 실데이터 없음 — 다운로드 '준비 중'.
- **하위호환**: 'projects' JSON에 reports/alerts 없으면 빈 리스트.
- **타입 일관성**: Report/ProjectAlert/AlertTarget, addReport/removeReport/findReport/sendAlert/commsHistory/CommItem, 라우트 `/project/:id/{reports,report/:rid}` 일치.
