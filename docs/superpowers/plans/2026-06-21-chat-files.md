# 채팅·파일 공유 Implementation Plan (Plan 6 / 2차)

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans.

**Goal:** 와이어프레임 ⑫채팅 및 파일 공유·⑬채팅방 목록·⑭채팅방·⑮파일 보관함을 로컬 목업으로 구현한다. 채팅방 = 프로젝트 1개당 1개(시공사↔고객). 백엔드 없음 — 역할 스위처로 양쪽 입력 시뮬레이션.

**Architecture:** `ChatMessage` 모델(projectId 기준 방) + `ChatProvider`(로컬 저장 키 'chat_messages'). 보낸 사람 = 현재 사용자. 첨부는 file_picker로 경로+이름 저장(목업). 채팅 탭(양 역할) → 방 목록 → 채팅방. 파일 보관함 = 전체 첨부 집계.

## Global Constraints
- 색상 하드코딩 금지. 파이프라인/저장키 무손상. 한국어 존댓말. `flutter analyze` 신규 0건. 브랜치 `feature/platform-skeleton`.
- 채팅은 양 역할 모두 사용. 보낸이 역할은 메시지에 기록되어 말풍선 좌/우가 갈린다.

---

### Task 1: ChatMessage 모델 + 저장소 + ChatProvider

**Files:**
- Create: `lib/models/chat_message.dart`, `lib/features/chat/chat_provider.dart`
- Modify: `lib/services/local_storage_service.dart`, `lib/main.dart`(등록)
- Test: `test/features/chat_provider_test.dart`

**Interfaces:**
- `class ChatMessage { String id, projectId, senderName; UserRole senderRole; String text; DateTime sentAt; String? attachmentName, attachmentPath; toJson/fromJson }`
- Storage: `Future<List<ChatMessage>> loadChatMessages()`, `Future<void> saveChatMessages(List)` (키 'chat_messages').
- `ChatProvider extends ChangeNotifier`: `Future<void> loadAll()`; `List<ChatMessage> forProject(String projectId)`(시간 오름차순); `ChatMessage? lastFor(String projectId)`; `Future<void> send(ChatMessage)`; `List<ChatMessage> attachments()`(첨부 있는 것만, 최신순).

- [ ] **Step 1: 실패 테스트**

```dart
// test/features/chat_provider_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/chat/chat_provider.dart';
import 'package:gecko/models/chat_message.dart';
import 'package:gecko/models/user_role.dart';

ChatMessage _m(String id, String pid, {String? att}) => ChatMessage(
    id: id, projectId: pid, senderName: 'x', senderRole: UserRole.contractor,
    text: 't', sentAt: DateTime(2025, 1, int.parse(id.substring(1))), attachmentName: att);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('send/forProject/last/attachments persist', () async {
    final p = ChatProvider();
    await p.loadAll();
    await p.send(_m('m1', 'p1'));
    await p.send(_m('m2', 'p1', att: 'a.pdf'));
    await p.send(_m('m3', 'p2'));
    expect(p.forProject('p1').length, 2);
    expect(p.lastFor('p1')!.id, 'm2');
    expect(p.attachments().length, 1);

    final p2 = ChatProvider();
    await p2.loadAll();
    expect(p2.forProject('p1').length, 2);
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현**

`lib/models/chat_message.dart`:

```dart
import 'user_role.dart';

/// 채팅 메시지(로컬). projectId = 채팅방(프로젝트당 1개).
class ChatMessage {
  final String id;
  final String projectId;
  final String senderName;
  final UserRole senderRole;
  final String text;
  final DateTime sentAt;
  final String? attachmentName;
  final String? attachmentPath;

  ChatMessage({
    required this.id, required this.projectId, required this.senderName,
    required this.senderRole, required this.text, required this.sentAt,
    this.attachmentName, this.attachmentPath,
  });

  Map<String, dynamic> toJson() => {
        'id': id, 'projectId': projectId, 'senderName': senderName,
        'senderRole': senderRole.name, 'text': text, 'sentAt': sentAt.toIso8601String(),
        'attachmentName': attachmentName, 'attachmentPath': attachmentPath,
      };
  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String, projectId: j['projectId'] as String,
        senderName: j['senderName'] as String, senderRole: userRoleFromName(j['senderRole'] as String?),
        text: j['text'] as String, sentAt: DateTime.parse(j['sentAt'] as String),
        attachmentName: j['attachmentName'] as String?, attachmentPath: j['attachmentPath'] as String?);
}
```

`local_storage_service.dart` — import `chat_message.dart`, 키 `static const _chatKey = 'chat_messages';`, 메서드:

```dart
  // ── Chat ──
  Future<List<ChatMessage>> loadChatMessages() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_chatKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).map((e) => ChatMessage.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveChatMessages(List<ChatMessage> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_chatKey, jsonEncode(items.map((e) => e.toJson()).toList()));
  }
```

`lib/features/chat/chat_provider.dart`:

```dart
import 'package:flutter/foundation.dart';
import '../../models/chat_message.dart';
import '../../services/local_storage_service.dart';

class ChatProvider extends ChangeNotifier {
  final LocalStorageService _storage;
  List<ChatMessage> _items = [];
  ChatProvider({LocalStorageService? storage}) : _storage = storage ?? LocalStorageService();

  Future<void> loadAll() async {
    _items = await _storage.loadChatMessages();
    notifyListeners();
  }

  List<ChatMessage> forProject(String projectId) =>
      _items.where((m) => m.projectId == projectId).toList()
        ..sort((a, b) => a.sentAt.compareTo(b.sentAt));

  ChatMessage? lastFor(String projectId) {
    final list = forProject(projectId);
    return list.isEmpty ? null : list.last;
  }

  List<ChatMessage> attachments() =>
      _items.where((m) => m.attachmentName != null && m.attachmentName!.isNotEmpty).toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));

  Future<void> send(ChatMessage m) async {
    _items.add(m);
    await _storage.saveChatMessages(_items);
    notifyListeners();
  }
}
```

`main.dart` — import + `ChangeNotifierProvider(create: (_) => ChatProvider()..loadAll())`.

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 커밋** — `git add lib/models/chat_message.dart lib/features/chat/chat_provider.dart lib/services/local_storage_service.dart lib/main.dart test/features/chat_provider_test.dart && git commit -m "feat: ChatMessage 모델 + ChatProvider + 저장/등록"`

---

### Task 2: ⑭ 채팅방 화면

**Files:**
- Create: `lib/features/chat/chat_room_screen.dart`
- Modify: `lib/app.dart` (`/project/:id/chat`)

**Interfaces:** `ChatRoomScreen({required String projectId})` — 말풍선(현재 사용자 우측/primary, 상대 좌측/surface) + 입력바(텍스트 + 파일 첨부 + 전송).

- [ ] **Step 1: 구현**

```dart
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../models/chat_message.dart';
import '../auth/auth_provider.dart';
import '../projects/project_provider.dart';
import 'chat_provider.dart';

class ChatRoomScreen extends StatefulWidget {
  final String projectId;
  const ChatRoomScreen({super.key, required this.projectId});
  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> {
  final _ctl = TextEditingController();
  String? _pendingName;
  String? _pendingPath;

  @override
  void dispose() { _ctl.dispose(); super.dispose(); }

  Future<void> _attach() async {
    final r = await FilePicker.platform.pickFiles();
    if (r != null && r.files.isNotEmpty) {
      setState(() { _pendingName = r.files.first.name; _pendingPath = r.files.first.path; });
    }
  }

  void _send() {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final text = _ctl.text.trim();
    if (text.isEmpty && _pendingName == null) return;
    context.read<ChatProvider>().send(ChatMessage(
      id: const Uuid().v4(), projectId: widget.projectId,
      senderName: user.name, senderRole: user.role, text: text,
      sentAt: DateTime.now(), attachmentName: _pendingName, attachmentPath: _pendingPath));
    _ctl.clear();
    setState(() { _pendingName = null; _pendingPath = null; });
  }

  String _time(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final project = context.watch<ProjectProvider>().getProject(widget.projectId);
    final user = context.watch<AuthProvider>().currentUser;
    final msgs = context.watch<ChatProvider>().forProject(widget.projectId);

    return Scaffold(
      appBar: AppBar(title: Text(project?.name ?? '채팅')),
      body: Column(children: [
        Expanded(
          child: msgs.isEmpty
              ? const Center(child: Text('첫 메시지를 보내보세요'))
              : ListView.builder(
                  padding: const EdgeInsets.all(GeckoDimensions.md),
                  itemCount: msgs.length,
                  itemBuilder: (context, i) => _Bubble(
                    m: msgs[i], mine: msgs[i].senderRole == user?.role, time: _time(msgs[i].sentAt)),
                ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.all(GeckoDimensions.sm),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              boxShadow: [BoxShadow(color: GeckoColors.shadowTint.withValues(alpha: 0.08),
                  blurRadius: 16, offset: const Offset(0, -4))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_pendingName != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    const Icon(Icons.attach_file, size: 16),
                    const SizedBox(width: 4),
                    Expanded(child: Text(_pendingName!, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12))),
                    IconButton(icon: const Icon(Icons.close, size: 16),
                        onPressed: () => setState(() { _pendingName = null; _pendingPath = null; })),
                  ]),
                ),
              Row(children: [
                IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: _attach),
                Expanded(child: TextField(controller: _ctl,
                    decoration: const InputDecoration(hintText: '메시지를 입력하세요', isDense: true),
                    onSubmitted: (_) => _send())),
                const SizedBox(width: 4),
                IconButton.filled(icon: const Icon(Icons.send), onPressed: _send),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage m; final bool mine; final String time;
  const _Bubble({required this.m, required this.mine, required this.time});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = mine ? cs.primary : cs.surfaceContainerHighest;
    final fg = mine ? Colors.white : cs.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        Text('${m.senderName} · ${m.senderRole.label}', style: TextStyle(fontSize: 11, color: cs.onSurface.withValues(alpha: 0.5))),
        const SizedBox(height: 2),
        Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.72),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(GeckoDimensions.radiusLg)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (m.attachmentName != null)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.insert_drive_file_outlined, size: 16, color: fg),
                const SizedBox(width: 4),
                Flexible(child: Text(m.attachmentName!, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600))),
              ]),
            if (m.text.isNotEmpty) Text(m.text, style: TextStyle(color: fg, height: 1.35)),
          ]),
        ),
        const SizedBox(height: 2),
        Text(time, style: TextStyle(fontSize: 10, color: cs.onSurface.withValues(alpha: 0.4))),
      ]),
    );
  }
}
```

> `user_role.dart`의 `label` 확장 사용 — `senderRole.label`. import는 chat_message.dart 통해 전이되지 않으므로 필요시 `import '../../models/user_role.dart';` 추가.

- [ ] **Step 2: 라우트** — `app.dart` import + `/project/:id` children에 `GoRoute(path: 'chat', builder: (c,s) => ChatRoomScreen(projectId: s.pathParameters['id']!))`. 프로젝트 상세 '채팅'/허브 등 기존 '준비 중' 진입을 `/project/$id/chat`로 교체(있으면).
- [ ] **Step 3: 분석** — `flutter analyze lib/features/chat lib/app.dart` → 0.
- [ ] **Step 4: 커밋** — `git add lib/features/chat/chat_room_screen.dart lib/app.dart && git commit -m "feat: 채팅방(⑭) 말풍선+입력+첨부"`

---

### Task 3: ⑫⑬ 채팅 탭(방 목록) + ⑮ 파일 보관함

**Files:**
- Create: `lib/features/chat/chat_tab_screen.dart`, `lib/features/chat/file_vault_screen.dart`
- Modify: `lib/features/shell/main_shell.dart`(채팅 탭 → ChatTabScreen, 양 역할), `lib/app.dart`(`/files`)

**Interfaces:** `ChatTabScreen` — 프로젝트별 채팅방 카드(마지막 메시지·시간) + 파일 보관함 진입. `FileVaultScreen` — 첨부 전체(필터 전체/이미지/문서/기타).

- [ ] **Step 1: ChatTabScreen**

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/utils/relative_time.dart';
import '../../core/widgets/fade_slide_in.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../projects/project_provider.dart';
import 'chat_provider.dart';

class ChatTabScreen extends StatelessWidget {
  const ChatTabScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final projects = context.watch<ProjectProvider>().projects;
    final chat = context.watch<ChatProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('채팅'), actions: [
        IconButton(icon: const Icon(Icons.folder_outlined), tooltip: '파일 보관함',
            onPressed: () => context.push('/files')),
        const SizedBox(width: 4),
      ]),
      body: GeckoBackdrop(
        child: projects.isEmpty
            ? const Center(child: Text('채팅할 프로젝트가 없습니다'))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.md,
                    GeckoDimensions.md, GeckoDimensions.xxl),
                itemCount: projects.length,
                separatorBuilder: (_, __) => const SizedBox(height: GeckoDimensions.sm),
                itemBuilder: (context, i) {
                  final p = projects[i];
                  final last = chat.lastFor(p.id);
                  final cs = Theme.of(context).colorScheme;
                  return FadeSlideIn(index: i, child: SoftCard(
                    onTap: () => context.push('/project/${p.id}/chat'),
                    child: Row(children: [
                      CircleAvatar(backgroundColor: cs.primary.withValues(alpha: 0.14),
                          child: Text(p.name.characters.first, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700))),
                      const SizedBox(width: GeckoDimensions.md),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(last?.text.isNotEmpty == true ? last!.text
                            : last?.attachmentName != null ? '📎 ${last!.attachmentName}' : '대화를 시작하세요',
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.6))),
                      ])),
                      if (last != null)
                        Text(relativeTime(last.sentAt), style: TextStyle(fontSize: 11, color: cs.onSurface.withValues(alpha: 0.45))),
                    ]),
                  ));
                },
              ),
      ),
    );
  }
}
```

- [ ] **Step 2: FileVaultScreen**

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';
import '../../core/widgets/soft_card.dart';
import '../../models/chat_message.dart';
import 'chat_provider.dart';

enum _Kind { all, image, doc, etc }

class FileVaultScreen extends StatefulWidget {
  const FileVaultScreen({super.key});
  @override
  State<FileVaultScreen> createState() => _FileVaultScreenState();
}

class _FileVaultScreenState extends State<FileVaultScreen> {
  _Kind _filter = _Kind.all;

  bool _match(ChatMessage m) {
    if (_filter == _Kind.all) return true;
    final n = (m.attachmentName ?? '').toLowerCase();
    final isImg = n.endsWith('.jpg') || n.endsWith('.jpeg') || n.endsWith('.png') || n.endsWith('.gif');
    final isDoc = n.endsWith('.pdf') || n.endsWith('.doc') || n.endsWith('.docx') ||
        n.endsWith('.xls') || n.endsWith('.xlsx') || n.endsWith('.ppt') || n.endsWith('.pptx');
    return switch (_filter) {
      _Kind.image => isImg,
      _Kind.doc => isDoc,
      _Kind.etc => !isImg && !isDoc,
      _Kind.all => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final all = context.watch<ChatProvider>().attachments();
    final list = all.where(_match).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('파일 보관함')),
      body: GeckoBackdrop(
        child: Column(children: [
          SizedBox(height: 52, child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: GeckoDimensions.md, vertical: GeckoDimensions.sm),
            children: [
              _chip('전체', _Kind.all), _chip('이미지', _Kind.image), _chip('문서', _Kind.doc), _chip('기타', _Kind.etc),
            ],
          )),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('공유된 파일이 없습니다'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(GeckoDimensions.md, GeckoDimensions.sm,
                        GeckoDimensions.md, GeckoDimensions.xxl),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: GeckoDimensions.sm),
                    itemBuilder: (context, i) {
                      final m = list[i];
                      final cs = Theme.of(context).colorScheme;
                      return SoftCard(child: Row(children: [
                        Icon(Icons.insert_drive_file_outlined, color: cs.primary),
                        const SizedBox(width: GeckoDimensions.md),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(m.attachmentName!, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${m.senderName} · ${m.sentAt.year}-${m.sentAt.month.toString().padLeft(2, '0')}-${m.sentAt.day.toString().padLeft(2, '0')}',
                              style: TextStyle(fontSize: 11, color: cs.onSurface.withValues(alpha: 0.55))),
                        ])),
                      ]));
                    },
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _chip(String label, _Kind k) => Padding(
        padding: const EdgeInsets.only(right: GeckoDimensions.xs),
        child: ChoiceChip(label: Text(label), selected: _filter == k, onSelected: (_) => setState(() => _filter = k)));
}
```

- [ ] **Step 3: 탭 + 라우트** — `main_shell.dart` import + 두 역할 채팅 탭 `page: ComingSoonScreen(title: '채팅'...)` → `page: ChatTabScreen()`. `app.dart` import + 최상위 `GoRoute(path: '/files', builder: (c,s) => const FileVaultScreen())`.
- [ ] **Step 4: 분석** — `flutter analyze lib` → 기존 info 외 0.
- [ ] **Step 5: 커밋** — `git add lib/features/chat lib/features/shell/main_shell.dart lib/app.dart && git commit -m "feat: 채팅 탭(⑫⑬)+파일 보관함(⑮)"`

---

### Task 4: 통합 검증

- [ ] **Step 1:** `flutter analyze` → 기존 info 외 0.
- [ ] **Step 2:** `flutter test` → 전체 PASS.
- [ ] **Step 3: 파이프라인 무손상** — `git diff --stat ca95c38 HEAD -- lib/services/api_service.dart lib/repositories/ lib/features/upload/ lib/features/processing/ lib/features/viewer/` 비어 있음.
- [ ] **Step 4: 수동** — 채팅 탭→프로젝트 방→메시지/파일 전송→역할 전환 후 상대로 답장(말풍선 좌우 갈림)→파일 보관함에서 첨부 확인.

---

## Self-Review
- **⑫⑬⑭⑮ 커버**: Task 3/3/2/3 ✅. 방 목록·말풍선·입력·첨부·보관함 필터 ✅.
- **목업 한계**: 실시간/상대방 없음 — 역할 스위처로 양쪽 시뮬레이션(말풍선 좌/우 = senderRole 비교). 첨부는 file_picker 경로+이름(미리보기/다운로드는 목업).
- **타입 일관성**: ChatMessage, ChatProvider(forProject/lastFor/attachments/send/loadAll), 라우트 `/project/:id/chat`, `/files` 일치.
- **20화면 완성**: 본 플랜으로 와이어프레임 ⑫~⑮ 채움 → 채팅까지 전 화면 구현 완료.
