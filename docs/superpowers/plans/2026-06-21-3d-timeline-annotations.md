# 3D 타임라인·주석 Implementation Plan (Plan 3)

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. 체크박스로 추적.

**Goal:** 와이어프레임 ⑩(3D 모델 타임라인 탐색)·⑪(주석 관리)와 3D 모델 탭을 구현한다. 진행축 = 날짜순 3D 스냅샷 타임라인(기존 scan3d 기록 위 뷰), 주석은 고객 작성·시공사 답변(로컬).

**Architecture:** "스냅샷"은 별도 모델을 만들지 않고 기존 `SiteRecord(type:scan3d)`를 날짜순으로 보는 **뷰**로 구현 → 3D 파이프라인·importScan 무손상. 주석은 신규 `Annotation` 모델 + `AnnotationProvider`(로컬 저장, 단일 키 'annotations'). 역할 게이트: 고객=작성, 시공사=답변/상태변경.

**Tech Stack:** Flutter, Provider, GoRouter, SharedPreferences, 기존 디자인 토대 + viewer(WebView, 무손상).

## Global Constraints

- 색상 하드코딩 금지. 3D 파이프라인(api/repo/upload/processing/viewer)·저장키 무손상. 한국어 존댓말. `flutter analyze` 신규 0건. 브랜치 `feature/platform-skeleton`.
- 역할: 주석 작성=고객(`canAddAnnotation`), 답변/상태변경=시공사(`canAnswerAnnotation`). 새 스캔=시공사(`canRunScan`).

---

### Task 1: AnnotationStatus + Annotation 모델

**Files:**
- Create: `lib/models/annotation_status.dart`, `lib/models/annotation.dart`
- Test: `test/models/annotation_test.dart`

**Interfaces:**
- Produces: `enum AnnotationStatus { unresolved, inProgress, resolved }` + `label`(미해결/진행중/완료) + `annotationStatusFromName`. `class Annotation { String id, projectId, title, body; String? locationTag; AnnotationStatus status; String authorName; UserRole authorRole; DateTime createdAt; String? reply; DateTime? replyAt; copyWith/toJson/fromJson }`.

- [ ] **Step 1: 실패 테스트**

```dart
// test/models/annotation_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/annotation.dart';
import 'package:gecko/models/annotation_status.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  test('status label/parse', () {
    expect(AnnotationStatus.unresolved.label, '미해결');
    expect(annotationStatusFromName('resolved'), AnnotationStatus.resolved);
    expect(annotationStatusFromName(null), AnnotationStatus.unresolved);
  });

  test('annotation round-trip + copyWith', () {
    final a = Annotation(
      id: 'a1', projectId: 'p1', title: '균열', body: '벽 균열',
      locationTag: '1F', status: AnnotationStatus.unresolved,
      authorName: '홍길동', authorRole: UserRole.client, createdAt: DateTime(2025, 6, 10));
    final back = Annotation.fromJson(a.toJson());
    expect(back.title, '균열');
    expect(back.authorRole, UserRole.client);
    final replied = a.copyWith(reply: '확인했습니다', status: AnnotationStatus.resolved);
    expect(replied.reply, '확인했습니다');
    expect(replied.status, AnnotationStatus.resolved);
    expect(replied.title, '균열');
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현**

`lib/models/annotation_status.dart`:

```dart
/// 주석 처리 상태.
enum AnnotationStatus { unresolved, inProgress, resolved }

extension AnnotationStatusLabel on AnnotationStatus {
  String get label => switch (this) {
        AnnotationStatus.unresolved => '미해결',
        AnnotationStatus.inProgress => '진행중',
        AnnotationStatus.resolved => '완료',
      };
}

AnnotationStatus annotationStatusFromName(String? name) =>
    AnnotationStatus.values.firstWhere((s) => s.name == name,
        orElse: () => AnnotationStatus.unresolved);
```

`lib/models/annotation.dart`:

```dart
import 'annotation_status.dart';
import 'user_role.dart';

/// 3D 모델/현장에 대한 주석. 고객이 작성(질문), 시공사가 답변.
class Annotation {
  final String id;
  final String projectId;
  String title;
  String body;
  String? locationTag; // 예: '1F', '옥상'
  AnnotationStatus status;
  final String authorName;
  final UserRole authorRole;
  final DateTime createdAt;
  String? reply;
  DateTime? replyAt;

  Annotation({
    required this.id,
    required this.projectId,
    required this.title,
    required this.body,
    this.locationTag,
    this.status = AnnotationStatus.unresolved,
    required this.authorName,
    required this.authorRole,
    required this.createdAt,
    this.reply,
    this.replyAt,
  });

  Annotation copyWith({String? reply, AnnotationStatus? status, DateTime? replyAt}) =>
      Annotation(
        id: id, projectId: projectId, title: title, body: body,
        locationTag: locationTag, status: status ?? this.status,
        authorName: authorName, authorRole: authorRole, createdAt: createdAt,
        reply: reply ?? this.reply, replyAt: replyAt ?? this.replyAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'projectId': projectId, 'title': title, 'body': body,
        'locationTag': locationTag, 'status': status.name,
        'authorName': authorName, 'authorRole': authorRole.name,
        'createdAt': createdAt.toIso8601String(),
        'reply': reply, 'replyAt': replyAt?.toIso8601String(),
      };

  factory Annotation.fromJson(Map<String, dynamic> j) => Annotation(
        id: j['id'] as String, projectId: j['projectId'] as String,
        title: j['title'] as String, body: j['body'] as String,
        locationTag: j['locationTag'] as String?,
        status: annotationStatusFromName(j['status'] as String?),
        authorName: j['authorName'] as String,
        authorRole: userRoleFromName(j['authorRole'] as String?),
        createdAt: DateTime.parse(j['createdAt'] as String),
        reply: j['reply'] as String?,
        replyAt: j['replyAt'] == null ? null : DateTime.parse(j['replyAt'] as String),
      );
}
```

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 커밋** — `git add lib/models/annotation_status.dart lib/models/annotation.dart test/models/annotation_test.dart && git commit -m "feat: Annotation 모델(상태/작성자/답변)"`

---

### Task 2: 저장소 + AnnotationProvider

**Files:**
- Modify: `lib/services/local_storage_service.dart` (annotations 영속화)
- Create: `lib/features/annotations/annotation_provider.dart`
- Test: `test/features/annotation_provider_test.dart`

**Interfaces:**
- Storage: `Future<List<Annotation>> loadAnnotations()`, `Future<void> saveAnnotations(List<Annotation>)` (단일 키 'annotations').
- `AnnotationProvider extends ChangeNotifier`: `Future<void> loadAll()`; `List<Annotation> forProject(String projectId)`; `Future<void> add(Annotation)`; `Future<void> reply(String id, String text, {AnnotationStatus status})`; `Future<void> setStatus(String id, AnnotationStatus)`; `Future<void> remove(String id)`.

- [ ] **Step 1: 실패 테스트**

```dart
// test/features/annotation_provider_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/annotations/annotation_provider.dart';
import 'package:gecko/models/annotation.dart';
import 'package:gecko/models/annotation_status.dart';
import 'package:gecko/models/user_role.dart';

Annotation _mk(String id, String pid) => Annotation(
    id: id, projectId: pid, title: 't', body: 'b',
    authorName: 'x', authorRole: UserRole.client, createdAt: DateTime(2025, 1, 1));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('add/forProject/reply persists', () async {
    final p = AnnotationProvider();
    await p.loadAll();
    await p.add(_mk('a1', 'p1'));
    await p.add(_mk('a2', 'p2'));
    expect(p.forProject('p1').length, 1);
    await p.reply('a1', '답변', status: AnnotationStatus.resolved);
    expect(p.forProject('p1').first.reply, '답변');
    expect(p.forProject('p1').first.status, AnnotationStatus.resolved);

    final p2 = AnnotationProvider();
    await p2.loadAll();
    expect(p2.forProject('p1').first.reply, '답변');
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현**

`local_storage_service.dart` — import `import '../models/annotation.dart';`, 키 `static const _annotationsKey = 'annotations';`, 메서드:

```dart
  // ── Annotations ──
  Future<List<Annotation>> loadAnnotations() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_annotationsKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Annotation.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveAnnotations(List<Annotation> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_annotationsKey, jsonEncode(items.map((e) => e.toJson()).toList()));
  }
```

`lib/features/annotations/annotation_provider.dart`:

```dart
import 'package:flutter/foundation.dart';
import '../../models/annotation.dart';
import '../../models/annotation_status.dart';
import '../../services/local_storage_service.dart';

class AnnotationProvider extends ChangeNotifier {
  final LocalStorageService _storage;
  List<Annotation> _items = [];
  AnnotationProvider({LocalStorageService? storage})
      : _storage = storage ?? LocalStorageService();

  Future<void> loadAll() async {
    _items = await _storage.loadAnnotations();
    notifyListeners();
  }

  List<Annotation> forProject(String projectId) =>
      _items.where((a) => a.projectId == projectId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Future<void> add(Annotation a) async {
    _items.add(a);
    await _persist();
  }

  Future<void> reply(String id, String text,
      {AnnotationStatus status = AnnotationStatus.resolved}) async {
    _replace(id, (a) => a.copyWith(reply: text, status: status, replyAt: DateTime.now()));
    await _persist();
  }

  Future<void> setStatus(String id, AnnotationStatus status) async {
    _replace(id, (a) => a.copyWith(status: status));
    await _persist();
  }

  Future<void> remove(String id) async {
    _items.removeWhere((a) => a.id == id);
    await _persist();
  }

  void _replace(String id, Annotation Function(Annotation) f) {
    final i = _items.indexWhere((a) => a.id == id);
    if (i != -1) _items[i] = f(_items[i]);
  }

  Future<void> _persist() async {
    await _storage.saveAnnotations(_items);
    notifyListeners();
  }
}
```

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 전역 등록** — `main.dart`에 `ChangeNotifierProvider(create: (_) => AnnotationProvider()..loadAll())` 추가(import 포함).
- [ ] **Step 6: 커밋** — `git add lib/services/local_storage_service.dart lib/features/annotations/annotation_provider.dart lib/main.dart test/features/annotation_provider_test.dart && git commit -m "feat: AnnotationProvider + 주석 로컬 영속화 + 전역 등록"`

---

### Task 3: ⑪ 주석 관리 화면

**Files:**
- Create: `lib/features/annotations/annotation_screen.dart`
- Modify: `lib/app.dart` (`/project/:id/annotations`)

**Interfaces:**
- Consumes: `AnnotationProvider`, `AuthProvider`(role/name), `RolePermissions`, `Uuid`, `GeckoDialog`, `StatusBadge` 톤의 칩, `relativeTime`.
- Produces: `AnnotationScreen({required String projectId})` — 필터(전체/미해결/진행중/완료), 카드 리스트, 새 주석 FAB(고객), 답변 다이얼로그(시공사).

- [ ] **Step 1: 구현**

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/utils/relative_time.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/gecko_dialog.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/annotation.dart';
import '../../models/annotation_status.dart';
import '../auth/auth_provider.dart';
import 'annotation_provider.dart';

class AnnotationScreen extends StatefulWidget {
  final String projectId;
  const AnnotationScreen({super.key, required this.projectId});
  @override
  State<AnnotationScreen> createState() => _AnnotationScreenState();
}

class _AnnotationScreenState extends State<AnnotationScreen> {
  AnnotationStatus? _filter;

  Color _statusColor(AnnotationStatus s) => switch (s) {
        AnnotationStatus.unresolved => GeckoColors.warning,
        AnnotationStatus.inProgress => GeckoColors.info,
        AnnotationStatus.resolved => GeckoColors.success,
      };

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final canAdd = user?.role.canAddAnnotation ?? false;
    final canAnswer = user?.role.canAnswerAnnotation ?? false;
    final all = context.watch<AnnotationProvider>().forProject(widget.projectId);
    final list = _filter == null ? all : all.where((a) => a.status == _filter).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('주석 관리')),
      body: GeckoBackdrop(
        child: Column(children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: GeckoDimensions.md, vertical: GeckoDimensions.sm),
              children: [
                _chip('전체', null),
                for (final s in AnnotationStatus.values) _chip(s.label, s),
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('주석이 없습니다'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.sm,
                        GeckoDimensions.md, GeckoDimensions.xxl + GeckoDimensions.xl),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: GeckoDimensions.sm),
                    itemBuilder: (context, i) => FadeSlideIn(
                      index: i,
                      child: _AnnotationCard(
                        a: list[i], color: _statusColor(list[i].status),
                        onTap: canAnswer ? () => _replyDialog(list[i]) : null),
                    ),
                  ),
          ),
        ]),
      ),
      floatingActionButton: canAdd
          ? FloatingActionButton.extended(
              onPressed: _addDialog, icon: const Icon(Icons.add_comment_outlined),
              label: const Text('새 주석'))
          : null,
    );
  }

  Widget _chip(String label, AnnotationStatus? s) => Padding(
        padding: const EdgeInsets.only(right: GeckoDimensions.xs),
        child: ChoiceChip(label: Text(label), selected: _filter == s, onSelected: (_) => setState(() => _filter = s)),
      );

  void _addDialog() {
    final title = TextEditingController();
    final body = TextEditingController();
    final loc = TextEditingController();
    final user = context.read<AuthProvider>().currentUser!;
    showGeckoDialog(
      context: context,
      builder: (ctx) => GeckoDialog(
        title: '새 주석', icon: Icons.add_comment_outlined, iconColor: GeckoColors.roseGold,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, autofocus: true, decoration: const InputDecoration(labelText: '주석 제목')),
          const SizedBox(height: GeckoDimensions.sm),
          TextField(controller: body, maxLines: 3, decoration: const InputDecoration(labelText: '주석 내용')),
          const SizedBox(height: GeckoDimensions.sm),
          TextField(controller: loc, decoration: const InputDecoration(labelText: '위치 태그 (예: 1F, 옥상)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(
            onPressed: () {
              if (title.text.trim().isEmpty) return;
              context.read<AnnotationProvider>().add(Annotation(
                    id: const Uuid().v4(), projectId: widget.projectId,
                    title: title.text.trim(), body: body.text.trim(),
                    locationTag: loc.text.trim().isEmpty ? null : loc.text.trim(),
                    authorName: user.name, authorRole: user.role, createdAt: DateTime.now()));
              Navigator.pop(ctx);
            },
            child: const Text('등록')),
        ],
      ),
    );
  }

  void _replyDialog(Annotation a) {
    final reply = TextEditingController(text: a.reply ?? '');
    AnnotationStatus status = a.status;
    showGeckoDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => GeckoDialog(
          title: '답변 등록', icon: Icons.reply_outlined, iconColor: GeckoColors.roseGold,
          message: a.title,
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: reply, maxLines: 3, autofocus: true,
                decoration: const InputDecoration(labelText: '답변 내용')),
            const SizedBox(height: GeckoDimensions.sm),
            Wrap(spacing: GeckoDimensions.xs, children: [
              for (final s in AnnotationStatus.values)
                ChoiceChip(label: Text(s.label), selected: status == s,
                    onSelected: (_) => setLocal(() => status = s)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
            FilledButton(
              onPressed: () {
                context.read<AnnotationProvider>().reply(a.id, reply.text.trim(), status: status);
                Navigator.pop(ctx);
              },
              child: const Text('저장')),
          ],
        ),
      ),
    );
  }
}

class _AnnotationCard extends StatelessWidget {
  final Annotation a; final Color color; final VoidCallback? onTap;
  const _AnnotationCard({required this.a, required this.color, this.onTap});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SoftCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(GeckoDimensions.radiusFull)),
            child: Text(a.status.label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ]),
        if (a.body.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(a.body, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: cs.onSurface.withValues(alpha: 0.7))),
        ],
        const SizedBox(height: GeckoDimensions.sm),
        Row(children: [
          if (a.locationTag != null) ...[
            Icon(Icons.place_outlined, size: 14, color: cs.onSurface.withValues(alpha: 0.5)),
            const SizedBox(width: 2),
            Text(a.locationTag!, style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.6))),
            const SizedBox(width: GeckoDimensions.sm),
          ],
          Text('${a.authorName} · ${relativeTime(a.createdAt)}',
              style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.5))),
        ]),
        if (a.reply != null && a.reply!.isNotEmpty) ...[
          const SizedBox(height: GeckoDimensions.sm),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(GeckoDimensions.sm),
            decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.reply, size: 16, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(child: Text(a.reply!, style: const TextStyle(fontSize: 13))),
            ]),
          ),
        ],
      ]),
    );
  }
}
```

- [ ] **Step 2: 라우트** — `app.dart` import + `/project/:id` children에 `GoRoute(path: 'annotations', builder: (c,s) => AnnotationScreen(projectId: s.pathParameters['id']!))`.
- [ ] **Step 3: 분석** — `flutter analyze lib/features/annotations lib/app.dart` → 0.
- [ ] **Step 4: 커밋** — `git add lib/features/annotations lib/app.dart && git commit -m "feat: 주석 관리 화면(⑪) 고객 작성·시공사 답변"`

---

### Task 4: ⑩ 3D 모델 타임라인 + 3D 모델 탭

**Files:**
- Create: `lib/features/models/model_timeline_screen.dart`
- Create: `lib/features/models/models_tab_screen.dart`
- Modify: `lib/features/shell/main_shell.dart` (3D 모델 탭 → ModelsTabScreen), `lib/app.dart` (`/project/:id/timeline`)

**Interfaces:**
- Consumes: `ProjectProvider`(projects, scan3d 기록), `RolePermissions`, `relativeTime`, `SoftCard`, `RecordType`.
- Produces: `ModelsTabScreen`(프로젝트 선택 → 타임라인) ; `ModelTimelineScreen({required String projectId})` — 날짜순 3D 기록 타임라인, 탭→`/viewer/:recordId`, 주석 진입, (시공사)새 스캔→`/project/:id/stages`, 비교→`/compare/:projectId`.

- [ ] **Step 1: ModelTimelineScreen 구현** — `project.allRecords.where(scan3d)` 날짜 오름차순. 각 항목: 날짜·라벨(caption)·상태. 모델 있으면 탭→뷰어.

```dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/role_permissions.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/record_type.dart';
import '../../models/site_record.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';

class ModelTimelineScreen extends StatelessWidget {
  final String projectId;
  const ModelTimelineScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(projectId);
    final canScan = context.watch<AuthProvider>().currentUser?.role.canRunScan ?? false;
    final scans = (project?.allRecords ?? [])
        .where((r) => r.type == RecordType.scan3d).toList()
      ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));

    return Scaffold(
      appBar: AppBar(title: const Text('3D 모델 타임라인'), actions: [
        IconButton(
          icon: const Icon(Icons.comment_outlined), tooltip: '주석',
          onPressed: () => context.push('/project/$projectId/annotations')),
        IconButton(
          icon: const Icon(Icons.compare_outlined), tooltip: '전/후 비교',
          onPressed: () => context.push('/compare/$projectId')),
      ]),
      body: GeckoBackdrop(
        child: scans.isEmpty
            ? const Center(child: Text('아직 3D 스캔이 없습니다'))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.md,
                    GeckoDimensions.md, GeckoDimensions.xxl + GeckoDimensions.xl),
                itemCount: scans.length,
                itemBuilder: (context, i) => FadeSlideIn(
                  index: i,
                  child: _TimelineTile(
                    record: scans[i], isLast: i == scans.length - 1,
                    onTap: scans[i].hasModel ? () => context.push('/viewer/${scans[i].id}') : null),
                ),
              ),
      ),
      floatingActionButton: canScan
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/project/$projectId/stages'),
              icon: const Icon(Icons.add), label: const Text('새 스캔'))
          : null,
    );
  }
}

class _TimelineTile extends StatelessWidget {
  final SiteRecord record; final bool isLast; final VoidCallback? onTap;
  const _TimelineTile({required this.record, required this.isLast, this.onTap});
  String _date(DateTime d) =>
      '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Column(children: [
          Container(width: 14, height: 14, margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: record.hasModel ? cs.primary : cs.onSurface.withValues(alpha: 0.25),
              border: Border.all(color: cs.surface, width: 2))),
          if (!isLast) Expanded(child: Container(width: 2, color: cs.primary.withValues(alpha: 0.2))),
        ]),
        const SizedBox(width: GeckoDimensions.md),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: GeckoDimensions.md),
            child: SoftCard(
              onTap: onTap,
              child: Row(children: [
                _thumb(context, record),
                const SizedBox(width: GeckoDimensions.md),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(record.caption ?? '3D 스캔', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${_date(record.capturedAt)} · ${record.phase.label}',
                      style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.6))),
                ])),
                if (record.hasModel)
                  Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.4))
                else
                  Text('처리 중', style: TextStyle(fontSize: 11, color: GeckoColors.warning)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _thumb(BuildContext context, SiteRecord r) {
    final cs = Theme.of(context).colorScheme;
    if (r.thumbnailPath != null && File(r.thumbnailPath!).existsSync()) {
      return ClipRRect(borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd),
          child: Image.file(File(r.thumbnailPath!), width: 48, height: 48, fit: BoxFit.cover));
    }
    return Container(width: 48, height: 48,
        decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(GeckoDimensions.radiusMd)),
        child: Icon(Icons.view_in_ar, color: cs.primary));
  }
}
```

- [ ] **Step 2: ModelsTabScreen 구현** — 프로젝트 목록 → 타임라인 진입.

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../projects/project_provider.dart';

class ModelsTabScreen extends StatelessWidget {
  const ModelsTabScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>().projects;
    return Scaffold(
      appBar: AppBar(title: const Text('3D 모델')),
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
                  final scanCount = p.allRecords.where((r) => r.isScan).length;
                  return FadeSlideIn(
                    index: i,
                    child: SoftCard(
                      onTap: () => context.push('/project/${p.id}/timeline'),
                      child: Row(children: [
                        Container(width: 44, height: 44,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: cs.primary.withValues(alpha: 0.12)),
                          child: Icon(Icons.view_in_ar_outlined, color: cs.primary)),
                        const SizedBox(width: GeckoDimensions.md),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          const SizedBox(height: 2),
                          Text('3D 스캔 $scanCount개',
                              style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.55))),
                        ])),
                        Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.4)),
                      ]),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
```

- [ ] **Step 3: 라우트 + 탭 연결** — `app.dart`에 `/project/:id` children에 `GoRoute(path: 'timeline', builder: (c,s) => ModelTimelineScreen(projectId: s.pathParameters['id']!))` + import. `main_shell.dart` 두 역할의 `3D 모델` 탭 `page: ComingSoonScreen(title: '3D 모델'...)` → `page: ModelsTabScreen()` (+ import).

- [ ] **Step 4: 분석** — `flutter analyze lib/features/models lib/features/shell lib/app.dart` → 0.
- [ ] **Step 5: 커밋** — `git add lib/features/models lib/features/shell/main_shell.dart lib/app.dart && git commit -m "feat: 3D 모델 타임라인(⑩) + 3D 모델 탭"`

---

### Task 5: 프로젝트 상세 → 3D/주석 진입 연결

**Files:**
- Modify: `lib/features/projects/project_detail_screen.dart` (`_ActionButtons`)

- [ ] **Step 1:** `_ActionButtons`의 두 번째 버튼('채팅 준비 중')을 주석/타임라인 진입으로 교체. 첫 버튼 '3D 모델·기록 보기'를 타임라인으로:

```dart
class _ActionButtons extends StatelessWidget {
  final String projectId;
  final bool canEdit;
  const _ActionButtons({required this.projectId, required this.canEdit});
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox(width: double.infinity, height: 50, child: FilledButton.icon(
        onPressed: () => context.push('/project/$projectId/timeline'),
        icon: const Icon(Icons.view_in_ar_outlined), label: const Text('3D 모델 타임라인'))),
      const SizedBox(height: GeckoDimensions.sm),
      Row(children: [
        Expanded(child: OutlinedButton.icon(
          onPressed: () => context.push('/project/$projectId/stages'),
          icon: const Icon(Icons.layers_outlined), label: const Text('공정·기록'))),
        const SizedBox(width: GeckoDimensions.sm),
        Expanded(child: OutlinedButton.icon(
          onPressed: () => context.push('/project/$projectId/annotations'),
          icon: const Icon(Icons.comment_outlined), label: const Text('주석'))),
      ]),
    ]);
  }
}
```

- [ ] **Step 2: 분석** — `flutter analyze lib/features/projects/project_detail_screen.dart` → 0.
- [ ] **Step 3: 커밋** — `git add lib/features/projects/project_detail_screen.dart && git commit -m "feat: 상세에서 3D 타임라인·공정·주석 진입 연결"`

---

### Task 6: 통합 검증

- [ ] **Step 1:** `flutter analyze` → 기존 info 외 0.
- [ ] **Step 2:** `flutter test` → 전체 PASS.
- [ ] **Step 3: 파이프라인 무손상** — `git diff --stat ca95c38 HEAD -- lib/services/api_service.dart lib/repositories/ lib/features/upload/upload_provider.dart lib/features/processing/processing_provider.dart lib/features/viewer/` 가 비어 있음 확인.
- [ ] **Step 4:** 수동(실기기): 시공사로 스캔(공정·기록→3D 스캔→파이프라인)→완료 후 타임라인에 누적 확인. 고객으로 전환→주석 작성, 시공사로 전환→답변. 3D 모델 탭→프로젝트→타임라인.

---

## Self-Review

- **⑩/⑪/3D탭 커버**: Task 4/3/4 ✅. 타임라인=기존 scan3d 기록 뷰(파이프라인 무손상) ✅. 주석 역할 분기(고객 작성/시공사 답변) ✅.
- **⑦ 뷰어 상세/⑧⑨ 업로드·스캔**: 기존 viewer/capture/upload 파이프라인 그대로 사용(타임라인·공정에서 진입). 뷰어 화면 자체 개조는 무손상 원칙상 보류(2차).
- **Placeholder 스캔**: 실제 코드만. 비교(`/compare`)는 기존 사진 전/후 — 3D 동기화 비교는 2차.
- **타입 일관성**: `Annotation`/`AnnotationStatus`/`AnnotationProvider`(forProject/add/reply/setStatus/remove), `ModelTimelineScreen({projectId})`, `ModelsTabScreen`, 라우트 `/project/:id/{timeline,annotations,stages}` 일치.
