# 플랫폼 골격 (인증·역할·라우팅 셸) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 가짜 로그인 + 역할(시공사/고객) + 역할별 하단 탭 셸을 도입해, 스플래시→온보딩→로그인→역할별 홈까지 흐르는 실행 가능한 앱 골격을 만든다.

**Architecture:** 로컬/목업. `AuthProvider`(ChangeNotifier)가 현재 사용자/역할을 보유하고 `LocalStorageService`에 저장한다. 권한은 `UserRole`의 확장 `RolePermissions` 한 곳에서 판정한다. GoRouter는 `redirect`로 온보딩·인증 게이트를 걸고, `MainShell`(IndexedStack + 커스텀 하단 탭)이 역할에 따라 탭 구성을 바꾼다. 미구현 탭은 공용 `ComingSoonScreen` 셸로 둔다.

**Tech Stack:** Flutter, Provider, GoRouter, SharedPreferences, flutter_test. 기존 프리미엄 미니멀 디자인 토대(`SoftCard`/`GeckoDialog`/`GeckoBackdrop`/`GeckoMotion`).

## Global Constraints

- 색상 하드코딩 금지 — 항상 `GeckoColors`/`Theme.of(context).colorScheme` 사용 (`Color(0xFF…)`/`Colors.teal` 금지).
- 3D 파이프라인(api_service/scan_repository/upload/processing/viewer) 및 저장 키 `'projects'`/`'scan_sessions'` **무손상**.
- 한국어 존댓말 UI 문구. 커밋 prefix: `feat:`/`fix:`/`refactor:`. 브랜치는 `dev` 기반.
- `flutter analyze` 신규 경고 0건이 각 태스크의 완료 조건.
- Provider 주입 패턴 유지(`main.dart` MultiProvider 전역, 라우트 빌더에서 per-route).

---

### Task 1: UserRole enum

**Files:**
- Create: `lib/models/user_role.dart`
- Test: `test/models/user_role_test.dart`

**Interfaces:**
- Produces: `enum UserRole { contractor, client }`; `extension on UserRole { String get label; }` (contractor→'시공사', client→'고객'); `UserRole userRoleFromName(String? name)` (기본 contractor).

- [ ] **Step 1: 실패하는 테스트 작성**

```dart
// test/models/user_role_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  test('label', () {
    expect(UserRole.contractor.label, '시공사');
    expect(UserRole.client.label, '고객');
  });
  test('userRoleFromName parses and defaults', () {
    expect(userRoleFromName('client'), UserRole.client);
    expect(userRoleFromName('contractor'), UserRole.contractor);
    expect(userRoleFromName(null), UserRole.contractor);
    expect(userRoleFromName('garbage'), UserRole.contractor);
  });
}
```

- [ ] **Step 2: 테스트 실패 확인**

Run: `flutter test test/models/user_role_test.dart`
Expected: FAIL (`user_role.dart` 없음 — compile error)

- [ ] **Step 3: 구현**

```dart
// lib/models/user_role.dart
/// 앱 사용자 역할. MVP는 시공사/고객 2종 (관리자/직원 구분은 2차).
enum UserRole { contractor, client }

extension UserRoleLabel on UserRole {
  String get label => switch (this) {
        UserRole.contractor => '시공사',
        UserRole.client => '고객',
      };
}

/// 저장된 name 문자열 → UserRole. 없거나 불명이면 contractor.
UserRole userRoleFromName(String? name) => UserRole.values.firstWhere(
      (r) => r.name == name,
      orElse: () => UserRole.contractor,
    );
```

- [ ] **Step 4: 테스트 통과 확인**

Run: `flutter test test/models/user_role_test.dart`
Expected: PASS

- [ ] **Step 5: 커밋**

```bash
git add lib/models/user_role.dart test/models/user_role_test.dart
git commit -m "feat: UserRole(시공사/고객) 모델 추가"
```

---

### Task 2: AppUser 모델

**Files:**
- Create: `lib/models/app_user.dart`
- Test: `test/models/app_user_test.dart`

**Interfaces:**
- Consumes: `UserRole`, `userRoleFromName` (Task 1).
- Produces: `class AppUser { final String id; String name; String email; String? company; UserRole role; AppUser copyWith({UserRole? role, ...}); Map<String,dynamic> toJson(); factory AppUser.fromJson(Map<String,dynamic>); }`.

- [ ] **Step 1: 실패하는 테스트 작성**

```dart
// test/models/app_user_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/models/app_user.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  final u = AppUser(
    id: 'u1', name: '김시공', email: 'a@b.com',
    company: '대한건설', role: UserRole.contractor);

  test('json round-trip', () {
    final back = AppUser.fromJson(u.toJson());
    expect(back.id, 'u1');
    expect(back.name, '김시공');
    expect(back.email, 'a@b.com');
    expect(back.company, '대한건설');
    expect(back.role, UserRole.contractor);
  });

  test('copyWith changes role only', () {
    final c = u.copyWith(role: UserRole.client);
    expect(c.role, UserRole.client);
    expect(c.name, '김시공');
  });
}
```

- [ ] **Step 2: 테스트 실패 확인**

Run: `flutter test test/models/app_user_test.dart`
Expected: FAIL (`app_user.dart` 없음)

- [ ] **Step 3: 구현**

```dart
// lib/models/app_user.dart
import 'user_role.dart';

/// 현재 로그인한 사용자(로컬/목업). 실인증은 2차.
class AppUser {
  final String id;
  String name;
  String email;
  String? company; // 시공사일 때 회사명
  UserRole role;

  AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.company,
    required this.role,
  });

  AppUser copyWith({String? name, String? email, String? company, UserRole? role}) =>
      AppUser(
        id: id,
        name: name ?? this.name,
        email: email ?? this.email,
        company: company ?? this.company,
        role: role ?? this.role,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'company': company,
        'role': role.name,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'] as String,
        name: json['name'] as String,
        email: json['email'] as String,
        company: json['company'] as String?,
        role: userRoleFromName(json['role'] as String?),
      );
}
```

- [ ] **Step 4: 테스트 통과 확인**

Run: `flutter test test/models/app_user_test.dart`
Expected: PASS

- [ ] **Step 5: 커밋**

```bash
git add lib/models/app_user.dart test/models/app_user_test.dart
git commit -m "feat: AppUser 모델 추가"
```

---

### Task 3: RolePermissions (권한 단일 출처)

**Files:**
- Create: `lib/core/auth/role_permissions.dart`
- Test: `test/core/role_permissions_test.dart`

**Interfaces:**
- Consumes: `UserRole` (Task 1).
- Produces: `extension RolePermissions on UserRole` with bool getters: `canCreateProject`, `canEditProject`, `canUploadScan`, `canRunScan`, `canAddAnnotation`, `canAnswerAnnotation`, `canEditBudgetSchedule`, `canSeeCompanyDashboard`.

- [ ] **Step 1: 실패하는 테스트 작성**

```dart
// test/core/role_permissions_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/core/auth/role_permissions.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  test('contractor can manage everything', () {
    const r = UserRole.contractor;
    expect(r.canCreateProject, true);
    expect(r.canUploadScan, true);
    expect(r.canRunScan, true);
    expect(r.canAnswerAnnotation, true);
    expect(r.canEditBudgetSchedule, true);
    expect(r.canSeeCompanyDashboard, true);
    expect(r.canAddAnnotation, false);
  });
  test('client is view + ask only', () {
    const r = UserRole.client;
    expect(r.canCreateProject, false);
    expect(r.canUploadScan, false);
    expect(r.canRunScan, false);
    expect(r.canAnswerAnnotation, false);
    expect(r.canEditBudgetSchedule, false);
    expect(r.canSeeCompanyDashboard, false);
    expect(r.canAddAnnotation, true);
  });
}
```

- [ ] **Step 2: 테스트 실패 확인**

Run: `flutter test test/core/role_permissions_test.dart`
Expected: FAIL (`role_permissions.dart` 없음)

- [ ] **Step 3: 구현**

```dart
// lib/core/auth/role_permissions.dart
import '../../models/user_role.dart';

/// 역할별 권한 판정 단일 출처. 화면은 이 값으로 버튼/탭 노출을 분기한다.
/// (명세서 역할표 근거: 1.1/1.4 시공사 전용, 2.2 고객 주석 작성, 2.4 시공사 답변,
///  5.4 고객 예산/일정 읽기 전용, ⑯ 전체현황 시공사 전용)
extension RolePermissions on UserRole {
  bool get _contractor => this == UserRole.contractor;

  bool get canCreateProject => _contractor;
  bool get canEditProject => _contractor;
  bool get canUploadScan => _contractor;
  bool get canRunScan => _contractor;
  bool get canAnswerAnnotation => _contractor;
  bool get canEditBudgetSchedule => _contractor;
  bool get canSeeCompanyDashboard => _contractor;

  /// 주석 작성(질문)은 고객의 핵심 행동.
  bool get canAddAnnotation => this == UserRole.client;
}
```

- [ ] **Step 4: 테스트 통과 확인**

Run: `flutter test test/core/role_permissions_test.dart`
Expected: PASS

- [ ] **Step 5: 커밋**

```bash
git add lib/core/auth/role_permissions.dart test/core/role_permissions_test.dart
git commit -m "feat: RolePermissions 권한 단일 출처 추가"
```

---

### Task 4: LocalStorageService — 사용자 영속화

**Files:**
- Modify: `lib/services/local_storage_service.dart`
- Test: `test/services/local_storage_user_test.dart`

**Interfaces:**
- Consumes: `AppUser` (Task 2).
- Produces: on `LocalStorageService`: `Future<void> saveCurrentUser(AppUser)`, `Future<AppUser?> loadCurrentUser()`, `Future<void> clearCurrentUser()`. (온보딩 플래그 `isOnboardingSeen/setOnboardingSeen`는 이미 존재.)

- [ ] **Step 1: 실패하는 테스트 작성**

```dart
// test/services/local_storage_user_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/models/app_user.dart';
import 'package:gecko/models/user_role.dart';
import 'package:gecko/services/local_storage_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('save/load/clear current user', () async {
    final s = LocalStorageService();
    expect(await s.loadCurrentUser(), isNull);
    await s.saveCurrentUser(AppUser(
        id: 'u1', name: '김고객', email: 'c@d.com', role: UserRole.client));
    final loaded = await s.loadCurrentUser();
    expect(loaded!.name, '김고객');
    expect(loaded.role, UserRole.client);
    await s.clearCurrentUser();
    expect(await s.loadCurrentUser(), isNull);
  });
}
```

- [ ] **Step 2: 테스트 실패 확인**

Run: `flutter test test/services/local_storage_user_test.dart`
Expected: FAIL (메서드 없음)

- [ ] **Step 3: 구현** — `local_storage_service.dart`에 키와 메서드 추가

키 상수 블록(`_onboardingSeenKey` 옆)에 추가:

```dart
  static const _currentUserKey = 'current_user';
```

import 상단에 추가:

```dart
import '../models/app_user.dart';
```

`// ── Onboarding ──` 섹션 위/아래 적당한 곳에 메서드 추가:

```dart
  // ── Current user (로컬/목업 인증) ──

  Future<AppUser?> loadCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_currentUserKey);
    if (raw == null) return null;
    try {
      return AppUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCurrentUser(AppUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_currentUserKey, jsonEncode(user.toJson()));
  }

  Future<void> clearCurrentUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_currentUserKey);
  }
```

- [ ] **Step 4: 테스트 통과 확인**

Run: `flutter test test/services/local_storage_user_test.dart`
Expected: PASS

- [ ] **Step 5: 커밋**

```bash
git add lib/services/local_storage_service.dart test/services/local_storage_user_test.dart
git commit -m "feat: 현재 사용자 로컬 영속화 추가"
```

---

### Task 5: AuthProvider (가짜 인증)

**Files:**
- Create: `lib/features/auth/auth_provider.dart`
- Test: `test/features/auth_provider_test.dart`

**Interfaces:**
- Consumes: `AppUser`, `UserRole`, `LocalStorageService` (Tasks 2/4).
- Produces: `class AuthProvider extends ChangeNotifier`:
  - `AppUser? get currentUser`
  - `bool get isAuthenticated`
  - `Future<void> loadFromStorage()`
  - `Future<void> signUp({required String name, required String email, String? company, required UserRole role})`
  - `Future<bool> logIn(String email, String password)` (저장된 사용자 있으면 그걸로 로그인, 없으면 false)
  - `Future<void> switchRole(UserRole role)` (현재 사용자 역할 변경 + 저장 + notify)
  - `Future<void> signOut()`

- [ ] **Step 1: 실패하는 테스트 작성**

```dart
// test/features/auth_provider_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/auth/auth_provider.dart';
import 'package:gecko/models/user_role.dart';
import 'package:gecko/services/local_storage_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('signUp authenticates and persists', () async {
    final p = AuthProvider(storage: LocalStorageService());
    expect(p.isAuthenticated, false);
    await p.signUp(name: '김시공', email: 'a@b.com', company: 'C', role: UserRole.contractor);
    expect(p.isAuthenticated, true);
    expect(p.currentUser!.role, UserRole.contractor);
    // 새 인스턴스가 저장된 사용자를 복원
    final p2 = AuthProvider(storage: LocalStorageService());
    await p2.loadFromStorage();
    expect(p2.isAuthenticated, true);
    expect(p2.currentUser!.name, '김시공');
  });

  test('switchRole flips role and persists', () async {
    final p = AuthProvider(storage: LocalStorageService());
    await p.signUp(name: 'x', email: 'a@b.com', role: UserRole.contractor);
    await p.switchRole(UserRole.client);
    expect(p.currentUser!.role, UserRole.client);
  });

  test('logIn loads stored user, false when none', () async {
    final p = AuthProvider(storage: LocalStorageService());
    expect(await p.logIn('any@x.com', 'pw'), false);
    await p.signUp(name: 'x', email: 'a@b.com', role: UserRole.client);
    await p.signOut();
    expect(p.isAuthenticated, false);
    expect(await p.logIn('a@b.com', 'whatever'), true);
    expect(p.isAuthenticated, true);
  });
}
```

- [ ] **Step 2: 테스트 실패 확인**

Run: `flutter test test/features/auth_provider_test.dart`
Expected: FAIL (`auth_provider.dart` 없음)

- [ ] **Step 3: 구현**

```dart
// lib/features/auth/auth_provider.dart
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/app_user.dart';
import '../../models/user_role.dart';
import '../../services/local_storage_service.dart';

/// 로컬/목업 인증. 비밀번호는 검증하지 않는다(2차에 실인증으로 교체).
class AuthProvider extends ChangeNotifier {
  final LocalStorageService _storage;
  AppUser? _user;

  AuthProvider({LocalStorageService? storage})
      : _storage = storage ?? LocalStorageService();

  AppUser? get currentUser => _user;
  bool get isAuthenticated => _user != null;

  Future<void> loadFromStorage() async {
    _user = await _storage.loadCurrentUser();
    notifyListeners();
  }

  Future<void> signUp({
    required String name,
    required String email,
    String? company,
    required UserRole role,
  }) async {
    _user = AppUser(
      id: const Uuid().v4(),
      name: name,
      email: email,
      company: company,
      role: role,
    );
    await _storage.saveCurrentUser(_user!);
    notifyListeners();
  }

  /// 저장된 사용자가 있으면 그걸로 로그인(비번 무시). 없으면 false.
  Future<bool> logIn(String email, String password) async {
    final stored = await _storage.loadCurrentUser();
    if (stored == null) return false;
    _user = stored;
    notifyListeners();
    return true;
  }

  Future<void> switchRole(UserRole role) async {
    if (_user == null) return;
    _user = _user!.copyWith(role: role);
    await _storage.saveCurrentUser(_user!);
    notifyListeners();
  }

  Future<void> signOut() async {
    _user = null;
    await _storage.clearCurrentUser();
    notifyListeners();
  }
}
```

- [ ] **Step 4: 테스트 통과 확인**

Run: `flutter test test/features/auth_provider_test.dart`
Expected: PASS

- [ ] **Step 5: 커밋**

```bash
git add lib/features/auth/auth_provider.dart test/features/auth_provider_test.dart
git commit -m "feat: AuthProvider 가짜 인증 추가"
```

---

### Task 6: 전역 Provider 등록 + 부팅 시 사용자 로드

**Files:**
- Modify: `lib/main.dart`

**Interfaces:**
- Consumes: `AuthProvider` (Task 5).
- Produces: 전역 `AuthProvider`가 `MultiProvider`에 등록되고, `runApp` 전에 저장된 사용자/온보딩 플래그가 로드됨.

- [ ] **Step 1: 구현** — `main.dart` 수정

import 추가:

```dart
import 'features/auth/auth_provider.dart';
```

`runApp` 전, `themeMode` 로드 다음에:

```dart
  final auth = AuthProvider(storage: storage);
  await auth.loadFromStorage();
  final onboardingSeen = await storage.isOnboardingSeen();
```

`MultiProvider` providers 목록에 추가(기존 항목 유지):

```dart
        ChangeNotifierProvider.value(value: auth),
```

`GeckoApp(...)` 호출에 부팅 플래그 전달(다음 태스크에서 사용):

```dart
      child: GeckoApp(initialLoggedIn: auth.isAuthenticated, onboardingSeen: onboardingSeen),
```

- [ ] **Step 2: 분석 통과 확인**

Run: `flutter analyze lib/main.dart`
Expected: `GeckoApp`이 아직 `initialLoggedIn` 파라미터를 안 받으므로 에러가 날 수 있음 → Task 7에서 해소. 일단 `lib/features/auth`만 분석:

Run: `flutter analyze lib/features/auth lib/services lib/models lib/core/auth`
Expected: No issues found

- [ ] **Step 3: 커밋** (Task 7과 함께 동작하므로 여기서는 스테이징만, 커밋은 Task 7 끝에서)

```bash
git add lib/main.dart
```

---

### Task 7: 라우팅 — 온보딩·인증 게이트 + 셸 진입

**Files:**
- Modify: `lib/app.dart`
- Modify: `lib/features/splash/splash_screen.dart` (분기 로직을 redirect로 이관)

**Interfaces:**
- Consumes: `AuthProvider` (context.read), `LocalStorageService`, `MainShell`(Task 9 — 우선 임시 스텁), `AuthLandingScreen`(Task 8 — 우선 임시 스텁).
- Produces: `GeckoApp({required bool initialLoggedIn, required bool onboardingSeen})`; 라우트 `/auth`, `/shell` 추가; `redirect`가 미인증/미온보딩을 게이트.

> 이 태스크는 Task 8·9의 화면이 있어야 완성된다. 먼저 **임시 스텁 위젯**으로 라우트를 연결해 컴파일을 통과시키고, Task 8·9에서 실제 화면으로 교체한다.

- [ ] **Step 1: 임시 스텁 화면 2개 생성**

```dart
// lib/features/auth/auth_landing_screen.dart (임시 — Task 8에서 교체)
import 'package:flutter/material.dart';
class AuthLandingScreen extends StatelessWidget {
  const AuthLandingScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('Auth (임시)')));
}
```

```dart
// lib/features/shell/main_shell.dart (임시 — Task 9에서 교체)
import 'package:flutter/material.dart';
class MainShell extends StatelessWidget {
  const MainShell({super.key});
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('Shell (임시)')));
}
```

- [ ] **Step 2: `app.dart` 수정** — 생성자 파라미터 + redirect + 라우트

`GeckoApp` 클래스 시작부를 교체:

```dart
class GeckoApp extends StatelessWidget {
  GeckoApp({super.key, required this.initialLoggedIn, required this.onboardingSeen});

  final bool initialLoggedIn;
  final bool onboardingSeen;
```

`GoRouter` 생성에 `redirect` 추가 (routes 리스트 위):

```dart
  late final GoRouter _router = GoRouter(
    initialLocation: '/splash',
    redirect: (context, state) {
      final loc = state.matchedLocation;
      final authed = context.read<AuthProvider>().isAuthenticated;
      // 스플래시는 자체 타이머로 분기 — 게이트 제외
      if (loc == '/splash') return null;
      if (!onboardingSeen && loc != '/onboarding') {
        return loc == '/onboarding' ? null : '/onboarding';
      }
      final authArea = loc == '/auth' || loc == '/onboarding';
      if (!authed && !authArea) return '/auth';
      if (authed && authArea) return '/shell';
      return null;
    },
    routes: [
```

import 추가:

```dart
import 'package:provider/provider.dart';
import 'features/auth/auth_provider.dart';
import 'features/auth/auth_landing_screen.dart';
import 'features/shell/main_shell.dart';
```

routes 리스트에 추가(기존 `/onboarding` 다음):

```dart
      GoRoute(path: '/auth', builder: (context, state) => const AuthLandingScreen()),
      GoRoute(path: '/shell', builder: (context, state) => const MainShell()),
```

`MaterialApp.router`는 그대로(이미 `_router` 사용).

- [ ] **Step 3: 스플래시 분기 수정** — `splash_screen.dart`의 `_decideNext`

기존:

```dart
    context.go(seen ? '/home' : '/onboarding');
```

교체:

```dart
    if (!seen) {
      context.go('/onboarding');
    } else {
      final authed = context.read<AuthProvider>().isAuthenticated;
      context.go(authed ? '/shell' : '/auth');
    }
```

`splash_screen.dart` import 추가:

```dart
import 'package:provider/provider.dart';
import '../auth/auth_provider.dart';
```

- [ ] **Step 4: 분석 통과 확인**

Run: `flutter analyze lib`
Expected: No issues found (스텁들이 컴파일됨; 기존 `/home`은 보존)

- [ ] **Step 5: 커밋** (Task 6 스테이징 포함)

```bash
git add lib/app.dart lib/features/splash/splash_screen.dart lib/features/auth/auth_landing_screen.dart lib/features/shell/main_shell.dart
git commit -m "feat: 온보딩·인증 라우팅 게이트 + 셸 진입 골격"
```

---

### Task 8: 인증 화면 (랜딩/로그인/회원가입)

**Files:**
- Modify: `lib/features/auth/auth_landing_screen.dart` (스텁 → 실제)
- Create: `lib/features/auth/login_screen.dart`
- Create: `lib/features/auth/signup_screen.dart`
- Modify: `lib/app.dart` (`/auth/login`, `/auth/signup` 라우트)

**Interfaces:**
- Consumes: `AuthProvider.logIn/signUp` (Task 5), `UserRole`, `GeckoPrimaryButton`, `GeckoBackdrop`, `GeckoColors`.
- Produces: 랜딩(로고 + "로그인"/"회원가입" CTA), 로그인(이메일/비번 → logIn → 성공 시 `/shell`), 회원가입(이메일/비번/이름/회사명/역할 선택 → signUp → `/shell`).

- [ ] **Step 1: 랜딩 화면 구현** — `auth_landing_screen.dart`

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';

class AuthLandingScreen extends StatelessWidget {
  const AuthLandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: GeckoColors.brandHero),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(GeckoDimensions.lg),
            child: Column(
              children: [
                const Spacer(),
                Container(
                  width: 96, height: 96,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    gradient: const LinearGradient(
                      colors: [GeckoColors.roseGoldLight, GeckoColors.roseGold],
                      begin: Alignment.topLeft, end: Alignment.bottomRight),
                  ),
                  child: const Icon(Icons.architecture, size: 50, color: Colors.white),
                ),
                const SizedBox(height: GeckoDimensions.lg),
                const Text('Gecko',
                    style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800,
                        color: Colors.white, letterSpacing: 1.2)),
                const SizedBox(height: 8),
                Text('시공의 모든 순간을 기록하다',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.78))),
                const Spacer(),
                SizedBox(
                  width: double.infinity, height: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: GeckoColors.primary),
                    onPressed: () => context.push('/auth/login'),
                    child: const Text('로그인'),
                  ),
                ),
                const SizedBox(height: GeckoDimensions.sm),
                SizedBox(
                  width: double.infinity, height: 52,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white70)),
                    onPressed: () => context.push('/auth/signup'),
                    child: const Text('회원가입'),
                  ),
                ),
                const SizedBox(height: GeckoDimensions.md),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: 로그인 화면 구현** — `login_screen.dart`

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_button.dart';
import '../../core/widgets/glass_card.dart';
import 'auth_provider.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  String? _error;

  @override
  void dispose() { _email.dispose(); _pw.dispose(); super.dispose(); }

  Future<void> _submit() async {
    final ok = await context.read<AuthProvider>().logIn(_email.text.trim(), _pw.text);
    if (!mounted) return;
    if (ok) {
      context.go('/shell');
    } else {
      setState(() => _error = '가입된 계정이 없습니다. 회원가입을 먼저 진행하세요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GeckoAppBar(title: '로그인'),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(GeckoDimensions.lg),
          children: [
            const SizedBox(height: GeckoDimensions.md),
            Text('시공 관리 서비스에 접속하세요',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: GeckoDimensions.lg),
            TextField(controller: _email, keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: '이메일')),
            const SizedBox(height: GeckoDimensions.sm),
            TextField(controller: _pw, obscureText: true,
                decoration: const InputDecoration(labelText: '비밀번호')),
            if (_error != null) ...[
              const SizedBox(height: GeckoDimensions.sm),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: GeckoDimensions.lg),
            GeckoPrimaryButton(text: '로그인', onPressed: _submit),
            const SizedBox(height: GeckoDimensions.sm),
            TextButton(
              onPressed: () => context.push('/auth/signup'),
              child: const Text('계정이 없으신가요? 회원가입'),
            ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 3: 회원가입 화면 구현** — `signup_screen.dart`

```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/gecko_app_bar.dart';
import '../../core/widgets/gecko_button.dart';
import '../../core/widgets/glass_card.dart';
import '../../models/user_role.dart';
import 'auth_provider.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _name = TextEditingController();
  final _company = TextEditingController();
  UserRole _role = UserRole.contractor;

  @override
  void dispose() {
    _email.dispose(); _pw.dispose(); _name.dispose(); _company.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty || _email.text.trim().isEmpty) return;
    await context.read<AuthProvider>().signUp(
          name: _name.text.trim(),
          email: _email.text.trim(),
          company: _role == UserRole.contractor && _company.text.trim().isNotEmpty
              ? _company.text.trim() : null,
          role: _role,
        );
    if (mounted) context.go('/shell');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GeckoAppBar(title: '회원가입'),
      body: GeckoBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(GeckoDimensions.lg),
          children: [
            const SizedBox(height: GeckoDimensions.sm),
            Text('새 계정을 만들어 시공 관리를 시작하세요',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: GeckoDimensions.lg),
            TextField(controller: _email, keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: '이메일')),
            const SizedBox(height: GeckoDimensions.sm),
            TextField(controller: _pw, obscureText: true,
                decoration: const InputDecoration(labelText: '비밀번호')),
            const SizedBox(height: GeckoDimensions.sm),
            TextField(controller: _name,
                decoration: const InputDecoration(labelText: '이름')),
            const SizedBox(height: GeckoDimensions.sm),
            TextField(controller: _company,
                decoration: const InputDecoration(labelText: '회사명 (시공사)')),
            const SizedBox(height: GeckoDimensions.md),
            Text('담당 역할', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: GeckoDimensions.xs),
            SegmentedButton<UserRole>(
              segments: const [
                ButtonSegment(value: UserRole.contractor, label: Text('시공사')),
                ButtonSegment(value: UserRole.client, label: Text('고객')),
              ],
              selected: {_role},
              onSelectionChanged: (s) => setState(() => _role = s.first),
            ),
            const SizedBox(height: GeckoDimensions.lg),
            GeckoPrimaryButton(text: '회원가입', onPressed: _submit),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 4: 라우트 추가** — `app.dart`

import 추가:

```dart
import 'features/auth/login_screen.dart';
import 'features/auth/signup_screen.dart';
```

`/auth` GoRoute에 children 추가:

```dart
      GoRoute(
        path: '/auth',
        builder: (context, state) => const AuthLandingScreen(),
        routes: [
          GoRoute(path: 'login', builder: (context, state) => const LoginScreen()),
          GoRoute(path: 'signup', builder: (context, state) => const SignupScreen()),
        ],
      ),
```

(기존의 단일 `/auth` 라우트 한 줄은 위 블록으로 대체.)

- [ ] **Step 5: 분석 통과 확인**

Run: `flutter analyze lib/features/auth lib/app.dart`
Expected: No issues found

- [ ] **Step 6: 커밋**

```bash
git add lib/features/auth lib/app.dart
git commit -m "feat: 인증 화면(랜딩/로그인/회원가입) 구현"
```

---

### Task 9: MainShell — 역할별 하단 탭

**Files:**
- Modify: `lib/features/shell/main_shell.dart` (스텁 → 실제)
- Create: `lib/features/placeholder/coming_soon_screen.dart`

**Interfaces:**
- Consumes: `AuthProvider.currentUser.role` (Task 5), `ProjectsHomeScreen`(기존), `GeckoColors`, `RolePermissions`(Task 3).
- Produces: `MainShell` — 역할에 따라 탭 목록 구성, `IndexedStack`으로 상태 보존, 커스텀 하단 탭. `ComingSoonScreen({required String title, IconData icon})`.

- [ ] **Step 1: ComingSoonScreen 구현**

```dart
// lib/features/placeholder/coming_soon_screen.dart
import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_dimensions.dart';
import '../../core/widgets/glass_card.dart';

class ComingSoonScreen extends StatelessWidget {
  final String title;
  final IconData icon;
  const ComingSoonScreen({super.key, required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: GeckoBackdrop(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 116, height: 116, alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    GeckoColors.roseGold.withValues(alpha: 0.14),
                    GeckoColors.roseGold.withValues(alpha: 0.0),
                  ]),
                ),
                child: Icon(icon, size: 52, color: GeckoColors.roseGold.withValues(alpha: 0.8)),
              ),
              const SizedBox(height: GeckoDimensions.md),
              Text('준비 중입니다',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: GeckoDimensions.xs),
              Text('곧 제공될 기능이에요.',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: cs.onSurface.withValues(alpha: 0.55))),
            ],
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: MainShell 구현**

```dart
// lib/features/shell/main_shell.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_colors.dart';
import '../../models/user_role.dart';
import '../auth/auth_provider.dart';
import '../placeholder/coming_soon_screen.dart';
import '../projects/projects_home_screen.dart';

class _Tab {
  final String label;
  final IconData icon;
  final Widget page;
  const _Tab({required this.label, required this.icon, required this.page});
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});
  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  List<_Tab> _tabsFor(UserRole role) {
    if (role == UserRole.client) {
      return const [
        _Tab(label: '내 프로젝트', icon: Icons.home_work_outlined, page: ProjectsHomeScreen()),
        _Tab(label: '3D 모델', icon: Icons.view_in_ar_outlined,
            page: ComingSoonScreen(title: '3D 모델', icon: Icons.view_in_ar_outlined)),
        _Tab(label: '채팅', icon: Icons.chat_bubble_outline,
            page: ComingSoonScreen(title: '채팅', icon: Icons.chat_bubble_outline)),
        _Tab(label: '알림·보고서', icon: Icons.notifications_outlined,
            page: ComingSoonScreen(title: '알림·보고서', icon: Icons.notifications_outlined)),
      ];
    }
    return const [
      _Tab(label: '프로젝트', icon: Icons.home_work_outlined, page: ProjectsHomeScreen()),
      _Tab(label: '3D 모델', icon: Icons.view_in_ar_outlined,
          page: ComingSoonScreen(title: '3D 모델', icon: Icons.view_in_ar_outlined)),
      _Tab(label: '채팅', icon: Icons.chat_bubble_outline,
          page: ComingSoonScreen(title: '채팅', icon: Icons.chat_bubble_outline)),
      _Tab(label: '관리', icon: Icons.dashboard_outlined,
          page: ComingSoonScreen(title: '관리', icon: Icons.dashboard_outlined)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final role = context.watch<AuthProvider>().currentUser?.role ?? UserRole.contractor;
    final tabs = _tabsFor(role);
    if (_index >= tabs.length) _index = 0;

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [for (final t in tabs) t.page],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final t in tabs)
            NavigationDestination(icon: Icon(t.icon), label: t.label),
        ],
      ),
    );
  }
}
```

> 참고: `ProjectsHomeScreen`는 `const` 생성자라 위 `const _Tab(...)`가 성립한다. 만약 const가 아니면 `const`를 제거한다.

- [ ] **Step 3: 분석 통과 확인**

Run: `flutter analyze lib/features/shell lib/features/placeholder`
Expected: No issues found

- [ ] **Step 4: 위젯 스모크 테스트**

```dart
// test/features/main_shell_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gecko/features/auth/auth_provider.dart';
import 'package:gecko/features/projects/project_provider.dart';
import 'package:gecko/features/shell/main_shell.dart';
import 'package:gecko/models/user_role.dart';
import 'package:gecko/services/local_storage_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('contractor sees 관리 tab, client sees 알림·보고서', (tester) async {
    final auth = AuthProvider(storage: LocalStorageService());
    await auth.signUp(name: 'x', email: 'a@b.com', role: UserRole.contractor);

    Widget app() => MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProjectProvider()..loadProjects()),
          ],
          child: const MaterialApp(home: MainShell()),
        );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('관리'), findsOneWidget);
    expect(find.text('알림·보고서'), findsNothing);

    await auth.switchRole(UserRole.client);
    await tester.pumpAndSettle();
    expect(find.text('알림·보고서'), findsOneWidget);
    expect(find.text('관리'), findsNothing);
  });
}
```

Run: `flutter test test/features/main_shell_test.dart`
Expected: PASS

- [ ] **Step 5: 커밋**

```bash
git add lib/features/shell lib/features/placeholder test/features/main_shell_test.dart
git commit -m "feat: 역할별 하단 탭 MainShell + 준비중 셸"
```

---

### Task 10: 설정에 역할 스위처 (개발용)

**Files:**
- Modify: `lib/features/settings/settings_screen.dart`

**Interfaces:**
- Consumes: `AuthProvider.currentUser/switchRole/signOut` (Task 5), `UserRole`, `showGeckoDialog/GeckoDialog`(기존).
- Produces: 설정에 "계정" 섹션 — 현재 사용자/역할 표시, 역할 전환(시공사↔고객), 로그아웃(→ `/auth`).

- [ ] **Step 1: 구현** — settings_screen.dart에 계정 섹션 추가

import 추가:

```dart
import 'package:go_router/go_router.dart';
import '../auth/auth_provider.dart';
import '../../models/user_role.dart';
import '../../core/widgets/gecko_dialog.dart';
```

`build`의 ListView children 맨 위에 계정 섹션 추가(기존 섹션들 앞):

```dart
          _buildSection('계정', [
            Builder(builder: (context) {
              final user = context.watch<AuthProvider>().currentUser;
              return Column(children: [
                _buildSettingTile(
                  icon: Icons.person_outline,
                  title: user?.name ?? '게스트',
                  subtitle: '${user?.role.label ?? ''} · ${user?.email ?? ''}',
                ),
                _buildSettingTile(
                  icon: Icons.swap_horiz,
                  title: '역할 전환 (개발용)',
                  subtitle: user?.role.label ?? '',
                  onTap: _showRoleDialog,
                ),
                _buildSettingTile(
                  icon: Icons.logout,
                  title: '로그아웃',
                  subtitle: '계정에서 나갑니다',
                  onTap: _logout,
                ),
              ]);
            }),
          ]),
          const SizedBox(height: GeckoDimensions.md),
```

State 클래스에 메서드 추가:

```dart
  void _showRoleDialog() {
    final auth = context.read<AuthProvider>();
    showGeckoDialog(
      context: context,
      builder: (ctx) => GeckoDialog(
        title: '역할 전환',
        icon: Icons.swap_horiz,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in UserRole.values)
              ListTile(
                title: Text(r.label),
                trailing: auth.currentUser?.role == r
                    ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary)
                    : null,
                onTap: () { auth.switchRole(r); Navigator.pop(ctx); },
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('닫기')),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    await context.read<AuthProvider>().signOut();
    if (mounted) context.go('/auth');
  }
```

- [ ] **Step 2: 분석 통과 확인**

Run: `flutter analyze lib/features/settings`
Expected: No issues found

- [ ] **Step 3: 수동 검증 (실기기/에뮬레이터)**

Run: `flutter run`
확인: 회원가입(시공사) → 셸 진입 → 하단탭 `프로젝트/3D 모델/채팅/관리` → 설정에서 역할을 고객으로 전환 → 탭이 `내 프로젝트/3D 모델/채팅/알림·보고서`로 즉시 바뀜 → 로그아웃 시 `/auth`.

- [ ] **Step 4: 커밋**

```bash
git add lib/features/settings/settings_screen.dart
git commit -m "feat: 설정에 역할 스위처/로그아웃 추가"
```

---

### Task 11: 통합 분석 + 회귀 확인

**Files:** (없음 — 검증 전용)

- [ ] **Step 1: 전체 분석**

Run: `flutter analyze`
Expected: 기존 사전존재 info 외 신규 경고 0건.

- [ ] **Step 2: 전체 테스트**

Run: `flutter test`
Expected: 신규 단위/위젯 테스트 PASS, 기존 테스트 회귀 없음.

- [ ] **Step 3: 3D 파이프라인 무손상 확인**

`git diff dev --stat` 으로 `lib/services/api_service.dart`, `lib/repositories/scan_repository.dart`, `lib/features/upload/upload_provider.dart`, `lib/features/processing/processing_provider.dart`, `lib/features/viewer/` 가 **변경되지 않았음**을 확인.

- [ ] **Step 4: 최종 커밋(필요 시)**

```bash
git commit --allow-empty -m "chore: 플랫폼 골격 1차 검증 완료"
```

---

## Self-Review

**Spec coverage (1차 골격 범위):**
- 인증(①②③) → Task 8 ✅ / 가짜 인증 → Task 5 ✅
- 역할 2종 + 권한 → Task 1·3 ✅
- 역할별 하단 4탭 → Task 9 ✅
- 진입 순서(스플래시→온보딩→로그인→홈) → Task 7 + 스플래시 수정 ✅
- 역할 스위처 → Task 10 ✅
- 준비중 셸(채팅/관리/예산/일정/보고서/알림) → Task 9(ComingSoon) ✅
- 3D 파이프라인 무손상 → Task 11 ✅
- (프로젝트 화면 확장, 3D 타임라인/주석은 **Plan 2·3** — 본 plan 범위 밖, 의도된 분할)

**Placeholder scan:** 모든 step에 실제 코드/명령 포함. "TODO/적절히 처리" 없음.

**Type consistency:** `AuthProvider`(signUp/logIn/switchRole/signOut/currentUser/isAuthenticated/loadFromStorage), `UserRole`(contractor/client), `RolePermissions` getter 명칭이 Task 간 일치. `GeckoApp({initialLoggedIn, onboardingSeen})`가 Task 6·7에서 동일.

**열린 항목(실행 중 확인):** `ProjectsHomeScreen`의 `const` 가능 여부(Task 9 Step 2 주석에 대응 명시). `NavigationBar`는 Material3 기본 — 추후 커스텀 탭바로 교체 가능(2차 디자인 폴리시).
