# Firebase Phase 1 — 실인증 + 프로젝트 공유(연결) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans.

**Goal:** 가짜 로그인 → **실제 Firebase Auth**, 로컬 프로젝트 → **Firestore 공유 문서**로 전환하고, **초대코드로 시공사↔고객을 같은 프로젝트에 연결**해 실시간 동기화한다.

**Architecture:** 프로젝트 1개 = Firestore 문서 1개(`projects/{id}` = `Project.toJson()` + `members:[uid]` + `ownerUid`). `ProjectProvider`의 `_persist`만 Firestore 쓰기로, `loadProjects`를 멤버 기준 `snapshots()` 스트림으로 교체 → 기존 메서드(공정/예산/일정/보고서) 무수정 동기화. 인증은 `FirebaseAuth` + `users/{uid}` 프로필. 의존성 주입(FirebaseAuth/FirebaseFirestore)으로 fake로 단위테스트.

**Tech Stack:** firebase_core/auth/cloud_firestore/storage, fake_cloud_firestore, firebase_auth_mocks, Provider, GoRouter.

## Global Constraints
- 색상 하드코딩 금지. 3D 파이프라인(api/repo/upload/processing/viewer) 무손상. 한국어 존댓말. `flutter analyze` 신규 0건. 브랜치 `feature/platform-skeleton`.
- 채팅·주석은 별도 Provider라 Phase 1 범위 밖(Phase 2). 동시쓰기는 last-write-wins(MVP 허용, 문서에 명시).
- 보안규칙(firestore.rules)은 멤버 기반. 배포는 사용자가 콘솔/CLI로.

---

### Task 1: Auth — FirebaseAuth + 프로필

**Files:**
- Modify: `lib/models/app_user.dart` (id=uid, fromMap)
- Rewrite: `lib/features/auth/auth_provider.dart` (FirebaseAuth + Firestore users/{uid})
- Modify: `lib/main.dart` (AuthProvider 생성)
- Test: `test/features/auth_provider_firebase_test.dart`

**Interfaces (유지):** `AuthProvider`: `AppUser? currentUser`, `bool isAuthenticated`, `Future<void> loadFromStorage()`(→ authState 복원), `Future<void> signUp({name,email,company,role,String password})`, `Future<String?> logIn(email,password)`(에러메시지 반환, null=성공), `Future<void> switchRole(role)`, `Future<void> signOut()`. 생성자에 `FirebaseAuth? auth, FirebaseFirestore? db` 주입(기본 .instance).

- [ ] **Step 1: 실패 테스트**

```dart
// test/features/auth_provider_firebase_test.dart
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/auth/auth_provider.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  test('signUp creates account + profile, isAuthenticated', () async {
    final auth = MockFirebaseAuth();
    final db = FakeFirebaseFirestore();
    final p = AuthProvider(auth: auth, db: db);
    await p.signUp(name: '김시공', email: 'a@b.com', password: 'pw123456',
        company: '대한건설', role: UserRole.contractor);
    expect(p.isAuthenticated, true);
    expect(p.currentUser!.role, UserRole.contractor);
    expect(p.currentUser!.name, '김시공');
    final doc = await db.collection('users').doc(p.currentUser!.id).get();
    expect(doc.data()!['name'], '김시공');
  });

  test('switchRole updates profile', () async {
    final p = AuthProvider(auth: MockFirebaseAuth(), db: FakeFirebaseFirestore());
    await p.signUp(name: 'x', email: 'a@b.com', password: 'pw123456', role: UserRole.contractor);
    await p.switchRole(UserRole.client);
    expect(p.currentUser!.role, UserRole.client);
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현**

`app_user.dart` — `id`는 uid. `fromMap`/`toMap` 추가(Firestore용; 기존 toJson/fromJson 유지 가능):

```dart
  factory AppUser.fromMap(String uid, Map<String, dynamic> m) => AppUser(
        id: uid, name: m['name'] as String? ?? '',
        email: m['email'] as String? ?? '', company: m['company'] as String?,
        role: userRoleFromName(m['role'] as String?));
  Map<String, dynamic> toMap() => {'name': name, 'email': email, 'company': company, 'role': role.name};
```

`auth_provider.dart` (전체 교체):

```dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../models/app_user.dart';
import '../../models/user_role.dart';

/// Firebase 인증 + Firestore 프로필(users/{uid}).
class AuthProvider extends ChangeNotifier {
  final FirebaseAuth _auth;
  final FirebaseFirestore _db;
  AppUser? _user;

  AuthProvider({FirebaseAuth? auth, FirebaseFirestore? db})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = db ?? FirebaseFirestore.instance;

  AppUser? get currentUser => _user;
  bool get isAuthenticated => _user != null;
  String? get uid => _user?.id;

  Future<void> loadFromStorage() async {
    final u = _auth.currentUser;
    if (u != null) await _loadProfile(u.uid, u.email ?? '');
    notifyListeners();
  }

  Future<void> _loadProfile(String uid, String email) async {
    final doc = await _db.collection('users').doc(uid).get();
    _user = doc.exists
        ? AppUser.fromMap(uid, doc.data()!)
        : AppUser(id: uid, name: email.split('@').first, email: email, role: UserRole.contractor);
  }

  Future<void> signUp({
    required String name, required String email, required String password,
    String? company, required UserRole role,
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(email: email, password: password);
    final uid = cred.user!.uid;
    _user = AppUser(id: uid, name: name, email: email, company: company, role: role);
    await _db.collection('users').doc(uid).set(_user!.toMap());
    notifyListeners();
  }

  /// 성공 시 null, 실패 시 에러 메시지.
  Future<String?> logIn(String email, String password) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(email: email, password: password);
      await _loadProfile(cred.user!.uid, email);
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (e) {
      return switch (e.code) {
        'user-not-found' || 'invalid-credential' => '계정 또는 비밀번호가 올바르지 않습니다.',
        'wrong-password' => '비밀번호가 올바르지 않습니다.',
        'invalid-email' => '이메일 형식이 올바르지 않습니다.',
        _ => '로그인에 실패했습니다 (${e.code}).',
      };
    }
  }

  Future<void> switchRole(UserRole role) async {
    if (_user == null) return;
    _user = _user!.copyWith(role: role);
    await _db.collection('users').doc(_user!.id).update({'role': role.name});
    notifyListeners();
  }

  Future<void> signOut() async {
    await _auth.signOut();
    _user = null;
    notifyListeners();
  }
}
```

`main.dart` — `AuthProvider()` 생성은 그대로(기본 .instance), `auth.loadFromStorage()` 호출 유지.

- [ ] **Step 4: 통과** — `flutter test test/features/auth_provider_firebase_test.dart` → PASS
- [ ] **Step 5: 기존 가짜인증 테스트 정리** — `test/features/auth_provider_test.dart`(가짜 인증)는 더 이상 유효치 않으므로 삭제. `local_storage_user_test.dart`의 current-user 부분도 사용 안 하면 정리.
- [ ] **Step 6: 인증 화면 반영** — `login_screen.dart`: `logIn`이 이제 `String?`(에러) 반환 → `final err = await ...logIn(...); if (err == null) go('/shell') else setState(_error=err)`. `signup_screen.dart`: `signUp`에 `password: _pw.text` 전달. (비번 6자 미만 시 Firebase 에러 → 안내)
- [ ] **Step 7: 분석 + 커밋** — `flutter analyze lib/features/auth lib/main.dart` → 0. `git add ... && git commit -m "feat: Firebase 실인증으로 전환(AuthProvider/프로필)"`

---

### Task 2: ProjectRepository(Firestore) + ProjectProvider 실시간

**Files:**
- Create: `lib/repositories/project_repository.dart` (Firestore)
- Rewrite: `lib/features/projects/project_provider.dart` (저장소 주입 + 스트림)
- Modify: `lib/main.dart` (ProjectProvider를 auth uid에 바인딩)
- Test: `test/features/project_provider_firebase_test.dart`

**Interfaces:** `ProjectRepository({FirebaseFirestore? db})`: `Stream<List<Project>> streamForMember(String uid)`; `Future<void> upsert(Project, {required List<String> members, required String ownerUid})`; `Future<void> delete(String id)`; `Future<Project?> get(String id)`; `Future<void> addMember(String projectId, String uid)`. 문서 = `Project.toJson()` + `members` + `ownerUid`.
- `ProjectProvider`: 기존 공개 메서드(getProject/createProject/updateProjectStatus/addStage/.../setBudgetCategory/sendAlert/addReport 등) 전부 유지. 내부 `_persist()`만 `repo.upsert`로, `loadProjects/bindUser(uid)`가 스트림 구독.

- [ ] **Step 1: 실패 테스트** (fake_cloud_firestore)

```dart
// test/features/project_provider_firebase_test.dart
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/repositories/project_repository.dart';

void main() {
  test('create persists to firestore with member; stream returns it', () async {
    final db = FakeFirebaseFirestore();
    final repo = ProjectRepository(db: db);
    final p = ProjectProvider(repo: repo)..bindUser('uidA');
    final id = await p.createProject('현장A');
    await Future.delayed(const Duration(milliseconds: 50));
    final doc = await db.collection('projects').doc(id).get();
    expect((doc.data()!['members'] as List).contains('uidA'), true);
    expect(doc.data()!['name'], '현장A');
  });

  test('addMember lets another user see the project', () async {
    final db = FakeFirebaseFirestore();
    final a = ProjectProvider(repo: ProjectRepository(db: db))..bindUser('uidA');
    final id = await a.createProject('공유현장');
    await ProjectRepository(db: db).addMember(id, 'uidB');
    final b = ProjectProvider(repo: ProjectRepository(db: db))..bindUser('uidB');
    await Future.delayed(const Duration(milliseconds: 80));
    expect(b.getProject(id)?.name, '공유현장');
  });
}
```

- [ ] **Step 2: 실패 확인** — FAIL

- [ ] **Step 3: 구현** — `project_repository.dart`:

```dart
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/project.dart';

class ProjectRepository {
  final FirebaseFirestore _db;
  ProjectRepository({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;
  CollectionReference<Map<String, dynamic>> get _col => _db.collection('projects');

  Stream<List<Project>> streamForMember(String uid) => _col
      .where('members', arrayContains: uid)
      .snapshots()
      .map((s) => s.docs.map((d) => Project.fromJson(d.data())).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

  Future<void> upsert(Project p, {required List<String> members, required String ownerUid}) async {
    final data = p.toJson()..addAll({'members': members, 'ownerUid': ownerUid});
    await _col.doc(p.id).set(data);
  }

  Future<Project?> get(String id) async {
    final d = await _col.doc(id).get();
    return d.exists ? Project.fromJson(d.data()!) : null;
  }

  Future<List<String>> membersOf(String id) async {
    final d = await _col.doc(id).get();
    return ((d.data()?['members'] as List?) ?? []).cast<String>();
  }

  Future<void> delete(String id) async => _col.doc(id).delete();

  Future<void> addMember(String projectId, String uid) async =>
      _col.doc(projectId).update({'members': FieldValue.arrayUnion([uid])});
}
```

`project_provider.dart` 변경 핵심:
- 생성자 `ProjectProvider({ProjectRepository? repo}) : _repo = repo ?? ProjectRepository();`
- 필드: `String? _uid; StreamSubscription? _sub;`
- `void bindUser(String? uid)`: uid 저장 + 기존 sub 취소 + uid면 `_repo.streamForMember(uid).listen((list){_projects=list; notifyListeners();})` else `_projects=[]`.
- `_persist(Project p)`: 멤버 보존 위해 `final members = await _repo.membersOf(p.id); if members empty → members=[_uid]; await _repo.upsert(p, members: members, ownerUid: _uid!)`. (간단화: createProject는 members=[_uid]로 upsert; 이후 _persist는 기존 members 읽어 upsert.)
- `createProject`: Project 생성 후 `_repo.upsert(p, members:[_uid!], ownerUid:_uid!)`.
- 나머지 메서드: `getProject`/mutate 후 `_persist(project)` 호출(시그니처만 project 받도록). (현재 `_persist()` 무인자였던 것을 `_persist(project)`로; 호출부 일괄 수정 — 각 메서드가 다루는 project를 넘김.)
- `loadProjects()`는 no-op 또는 bindUser 위임(호환 유지).
- `dispose`: `_sub?.cancel()`.

`main.dart`: `ProjectProvider`를 `ChangeNotifierProxyProvider<AuthProvider, ProjectProvider>`로 바꿔 auth.uid 변할 때 `..bindUser(auth.uid)`.

- [ ] **Step 4: 통과** — PASS
- [ ] **Step 5: 분석 + 커밋** — 0 / `git commit -m "feat: 프로젝트 Firestore 공유 문서 + 실시간 스트림"`

---

### Task 3: 초대코드 연결(시공사↔고객) + UI

**Files:**
- Modify: `lib/repositories/project_repository.dart` (invite)
- Create: `lib/features/projects/invite_dialogs.dart` (초대코드 생성/입력)
- Modify: `lib/features/projects/project_detail_screen.dart`(시공사 '고객 초대'), `lib/features/projects/project_home_screen.dart`(고객 '초대코드로 참여')
- Test: 위 project_provider_firebase_test에 redeem 케이스 추가

**Interfaces:** repo: `Future<String> createInvite(String projectId)`(6자 코드 생성, invites/{code}={projectId,used:false}); `Future<bool> redeemInvite(String code, String uid)`(유효하면 members에 uid 추가 + used:true, true 반환).

- [ ] **Step 1~3:** repo invite 메서드 + 다이얼로그(시공사: 코드 생성·표시·복사 안내 / 고객: 코드 입력→redeem→스낵바). 시공사 상세 액션에 '고객 초대', 고객 홈 AppBar/FAB에 '초대코드로 참여'. (역할로 분기)
- [ ] **Step 4:** 분석 + 커밋 `feat: 초대코드로 시공사↔고객 연결`

---

### Task 4: 보안 규칙 + 라우팅 인증상태

**Files:**
- Create: `firestore.rules`
- Modify: `lib/app.dart`(redirect를 FirebaseAuth.authStateChanges 기반으로 — 선택; 현재 AuthProvider.isAuthenticated로 충분)

- [ ] **Step 1: firestore.rules 작성**

```
rules_version = '2';
service cloud.firestore {
  match /databases/{db}/documents {
    match /users/{uid} {
      allow read: if request.auth != null;
      allow write: if request.auth.uid == uid;
    }
    match /projects/{pid} {
      allow read, write: if request.auth != null
        && request.auth.uid in resource.data.members;
      allow create: if request.auth != null
        && request.auth.uid in request.resource.data.members;
    }
    match /invites/{code} {
      allow read: if request.auth != null;
      allow create: if request.auth != null;
      allow update: if request.auth != null; // redeem 시 members 추가는 서버규칙상 허용(MVP)
    }
  }
}
```

- [ ] **Step 2:** 사용자 배포 안내 — `firebase deploy --only firestore:rules` 또는 콘솔에 붙여넣기. (커밋만)
- [ ] **Step 3: 커밋** `chore: Firestore 보안 규칙(멤버 기반)`

---

### Task 5: 통합 검증
- [ ] `flutter analyze` → 기존 info 외 0.
- [ ] `flutter test` → 전체 PASS(가짜인증 테스트 제거 반영).
- [ ] 파이프라인 무손상 확인.
- [ ] 수동(실기기 2대 or 2계정): 시공사 가입→프로젝트 생성→초대코드. 고객 가입→코드 입력→같은 프로젝트 보임. 시공사가 예산 수정 → 고객 화면 실시간 반영.

---

## Self-Review
- **연결(주고받기) 달성**: 프로젝트=공유 문서 + members + 초대코드 + 실시간 스트림 → 시공사↔고객 동기화 ✅. 예산/일정/보고서/공정은 같은 문서라 함께 동기화 ✅.
- **범위 밖(Phase 2)**: 채팅·주석 실시간(별도 컬렉션 필요), Storage(사진/PLY), FCM 푸시, 동시쓰기 트랜잭션. 현재는 last-write-wins(MVP).
- **테스트**: fake_cloud_firestore/firebase_auth_mocks로 로직 검증. 실 Firestore E2E는 사용자 기기 검증.
- **3D 파이프라인 무손상**: api/repo(scan)/upload/processing/viewer 미변경. (project_repository는 신규 파일 — 기존 scan_repository와 별개)
