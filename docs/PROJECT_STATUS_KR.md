# Gecko 프로젝트 현재 상태 (2026-04-07 기준)

전체 진행 상황을 한눈에 보기 위한 스냅샷. 새로 들어오는 사람이 30초 만에 "지금 무슨 상태고 뭘 해야 하는지" 파악할 수 있도록 작성. **상세 가이드는 각 항목의 링크된 문서 참조.**

> 이 문서는 자주 갱신됩니다. 기준일은 문서 상단의 날짜를 보세요.

---

## TL;DR

- ✅ **Flutter 클라이언트**: 거의 완성. 서버만 살아나면 바로 동작
- ✅ **Flutter ↔ Unity inline 임베드 브리지**: 동작 검증 완료 (2026-04-07 새벽)
- ⚠️ **Unity 씬 컨텐츠**: 현재 큐브 테스트 씬만 들어가 있음. GS 모델은 김은서가 Build Settings 수정해서 재export 필요
- ❌ **Unity 측 PLY 런타임 로더**: 미구현 (김은서). **이게 가장 잊기 쉬운 항목**
- ❌ **Unity 모바일 카메라 컨트롤**: 드래그만 됨, 핀치/패닝 미구현 (김은서)
- ⚠️ **서버 (FastAPI + COLMAP)**: 일부 구축, 미완성 (이호경, 송승호)
- ⏸️ **end-to-end 통합 테스트**: 위 항목들이 다 들어와야 가능

---

## 1. Flutter 클라이언트 — 완성도 ~95%

### 동작하는 것
- 라우팅 (`lib/app.dart` GoRouter): `/splash → /home → /capture/:scanId → /upload/:scanId → /processing/:id → /viewer/:id` + `/settings`
- Provider 상태관리 2-tier 구조 — 글로벌 (`ApiService`, `HomeProvider`) + per-route (`CaptureProvider`, `UploadProvider`, `ProcessingProvider`, `ViewerProvider`)
- 사진/영상 듀얼 캡처 모드, 새 스캔 생성 시 선택
- 로컬 파일 저장 (`{app_docs}/gecko_scans/{scanId}/`) via `LocalStorageService`
- 서버 URL 동적 설정 (Settings 화면 → SharedPreferences → `ApiService` 베이스 URL)
- 업로드 진행률 UI (사진 multipart, 영상 multipart, 처리 트리거)
- COLMAP 처리 상태 폴링 (5초 간격)
- PLY 다운로드 후 Unity로 경로 전달
- inline `UnityWidget` 활성화 (`FeatureFlags.unityViewerEnabled = true`)

### 확인 안 된 것
- 실제 서버와 end-to-end 흐름 (서버가 아직 없어서)
- viewer 화면 오빗/이동/리셋 버튼 → Unity 명령 전달 (cube 씬엔 `GeckoManager`가 없어서 명령 받아도 반응 없음)

### 주요 파일 (수정할 일 생기면 여기부터)
- `lib/app.dart` — 라우터 트리, per-route Provider 주입
- `lib/main.dart` — 글로벌 Provider 셋업, 시작 시 저장된 서버 URL 로드
- `lib/services/api_service.dart` — Dio 클라이언트, 멀티파트 업로드, 다운로드, 상태 폴링 (HTTP 단일 출처)
- `lib/services/local_storage_service.dart` — SharedPreferences + 파일 저장
- `lib/repositories/scan_repository.dart` — 생성 → 업로드 → 처리 오케스트레이션
- `lib/core/constants/feature_flags.dart` — `unityViewerEnabled` 토글
- `lib/features/viewer/viewer_screen.dart` — UnityWidget 임베드 + 컨트롤 버튼
- `lib/features/viewer/viewer_provider.dart` — Unity 명령 전송 (`postMessage('GeckoManager', ...)`)

---

## 2. Flutter ↔ Unity 통합 — 브리지 동작 검증 완료

자세한 내용은 **[`docs/UNITY_INTEGRATION_KR.md`](UNITY_INTEGRATION_KR.md)** 참조 — 새 unityLibrary export 받을 때마다 해야 하는 절차, 패치, 트러블슈팅이 다 거기 있음.

### 현재 사용 중인 방식
**inline `UnityWidget` 임베드** (방식 A) — Flutter widget tree 안에 Unity Player가 PlatformView로 내장. `viewer_screen.dart`에서 직접 사용. 양방향 통신 가능 (`postMessage` for Flutter→Unity, `onUnityMessage` for Unity→Flutter).

전제조건: Unity 측에 `FlutterUnityIntegration` 플러그인 설치 후 `Flutter → Export Android (Plugin)` 메뉴로 export.

### 검증 완료
- 2026-04-07 새벽, Samsung SM-S906N 실기에서 viewer 화면 진입 시 Unity Player 임베드 렌더링 확인
- 큐브 아이콘 (홈화면 우상단) → `/viewer/cube_test` → inline UnityWidget 렌더링
- 빌드 성공 (release APK 128.6 MB)

### 주요 결정 / 비자명한 부분
- `android/unityLibrary/`는 **gitignore됨** — 김은서가 카톡으로 폴더 직접 전송. 받을 때마다 docs/UNITY_INTEGRATION_KR.md §3 체크리스트 6개 확인 후 필요한 패치 보충
- 김은서 export에 들어 있는 `com.xraph.plugin.flutter_unity_widget/` Kotlin 사본은 pub-cache `flutter_unity_widget` 2022.2.1과 dup classes로 R8 단계에서 충돌 → **xraph 폴더 통째로 삭제하고 pub-cache를 단일 출처로 사용**
- 김은서 export의 `flutter.jar`엔 `FlutterLifecycleAdapter`가 빠져 있어서 inline 패치 (HiddenLifecycleReference 직접 사용)
- AndroidX `lifecycle-runtime`, `annotation` 의존성을 unityLibrary `build.gradle`에 추가
- 김은서 export #3부터는 `<application>` 매니페스트에 `<activity>` 선언이 빠져서 옴 → 호스트 앱 매니페스트(`android/app/src/main/AndroidManifest.xml`)에 `UnityPlayerActivity`를 영구 선언 (재export 영향 안 받음)

---

## 3. 차단 항목 — 김은서 트랙 (Unity)

### 3.1. ⚠️ Build Settings에 잘못된 씬이 들어 있음 (현재 진행 중)

**증상**: viewer 화면 진입하면 큐브 1개가 떠 있음. Gaussian Splatting 모델이 안 보임.

**진단** (export #3, #4 모두 동일):
- `unityLibrary/src/main/assets/bin/Data/level0` 사이즈가 137 KB (큐브 한 개짜리 씬 사이즈)
- `level1` 같은 추가 씬 파일 없음 → Build Settings에 단일 씬만 등록
- standalone APK (`com.DefaultCompany.UnityGaussianSplatting`)는 `data.unity3d` 70 MB로 GS 모델 포함 → 김은서 본인 PC엔 GS 씬이 있음
- export 시점에 Build Settings의 첫 번째 씬이 큐브 테스트 씬이라서 그게 들어감

**해결**: 김은서가 Unity Editor → File → Build Settings → "Scenes In Build" 박스에서 큐브 씬 제거 + GS 씬 추가 후 재export.

### 3.2. ❌ Unity 측 PLY 런타임 로더 미구현

**가장 중요하면서 가장 잊기 쉬운 항목.** 서버가 PLY를 잘 만들고, Flutter가 잘 다운로드해서 Unity에 경로를 전달해도, **Unity 씬에 그 PLY 파일을 받아서 로드/렌더링하는 코드가 없으면 화면엔 아무것도 안 뜸**.

**필요한 것**: Unity 씬 안에 `GeckoManager`라는 빈 GameObject + 거기 붙은 C# 스크립트:

```csharp
// 의사코드
public class GeckoManager : MonoBehaviour {
    public void LoadModel(string plyPath) {
        // 1. plyPath의 PLY 파일 읽기
        // 2. Gaussian Splatting renderer에 splat 데이터로 변환
        // 3. 씬에 표시
    }

    public void ResetCamera() { /* 카메라 위치 초기화 */ }

    public void SetViewerMode(string mode) { /* "orbit" | "pan" | "path" */ }
}
```

Flutter 측 호출 (`viewer_provider.dart`):
```dart
_unityController?.postMessage('GeckoManager', 'LoadModel', plyPath);
_unityController?.postMessage('GeckoManager', 'ResetCamera', '');
_unityController?.postMessage('GeckoManager', 'SetViewerMode', mode.name);
```

이미 Flutter 쪽 호출 코드는 다 작성돼 있음. **Unity 쪽에서 받는 GeckoManager만 만들면 됨.**

PLY 파싱은 Aras Pranckevičius의 UnityGaussianSplatting 패키지에 이미 들어 있을 가능성 큼 — 김은서가 활용하면 됨.

### 3.3. ❌ 모바일 카메라 컨트롤 (핀치 줌 / 2지 패닝)

이전 export 기준:
- ✅ 1지 드래그 → 카메라 오빗
- ❌ 2지 핀치 → 줌
- ❌ 2지 드래그 → 패닝

이번 큐브 씬에서 핀치 동작 여부는 미확인 (큐브가 단순해서 의미 있는 테스트 어려움). GS 씬으로 교체된 후 다시 검증.

---

## 4. 차단 항목 — 서버 트랙 (이호경, 송승호)

### 4.1. ❌ FastAPI 엔드포인트 구현 / 안정화

HTTP 컨트랙트는 [`docs/SERVER_TUNNEL_GUIDE.md`](SERVER_TUNNEL_GUIDE.md) 참조. Flutter `lib/services/api_service.dart`가 이 컨트랙트 기준으로 작성됨. 변경되면 두 곳 모두 동기화 필요.

엔드포인트:
- `POST /v1/scans` → `{scan_id}`
- `POST /v1/scans/{id}/photos` (multipart, field `files`, multi)
- `POST /v1/scans/{id}/video` (multipart, field `file`, single)
- `POST /v1/scans/{id}/process` → COLMAP 시작
- `GET /v1/scans/{id}/status` → 처리 상태
- `GET /v1/scans/{id}/model` → PLY 바이너리 반환

### 4.2. ❌ COLMAP 파이프라인

영상 → 프레임 추출 → COLMAP → 포인트 클라우드 → PLY 변환. 김은서 PC가 GPU 있으므로 개발 중엔 거기서 돌리고, 배포 시 GCP/AWS GPU 인스턴스.

### 4.3. ⚠️ ngrok 터널 (개발용)

자세한 내용은 [`docs/SERVER_TUNNEL_GUIDE.md`](SERVER_TUNNEL_GUIDE.md). ngrok 무료 티어는 재시작마다 URL이 바뀌므로, 서버팀이 재시작할 때마다 Flutter 팀이 Settings 화면에서 새 URL 입력해야 함. 같은 Wi-Fi면 LAN IP로 우회 가능.

---

## 5. 모든 차단 풀린 후 할 일 (앞으로의 마일스톤)

각 트랙이 풀리면 합치는 순서:

1. **김은서 #3.1 (GS 씬)** 받음 → unityLibrary 갈아끼고 빌드 → viewer 화면에서 GS 모델 렌더링 확인
2. **김은서 #3.3 (카메라 컨트롤)** 받음 → 같은 방식으로 갈아끼고 빌드 → 핀치/패닝 확인
3. **서버 #4.1 살아남** → ngrok 터널 켜고, Settings에서 URL 입력, 작은 스캔 하나 만들어서 업로드 → 처리 → 다운로드까지 확인
4. **김은서 #3.2 (PLY 로더)** 받음 → 다운로드된 PLY가 viewer에 실제로 그려지는지 확인
5. **end-to-end 흐름**: capture → upload → process → viewer까지 통째로 한 번 통과
6. **Phase 5 (Polish)**: 에러 메시지, 로딩 인디케이터, 빈 상태, 입력 검증, 권한 처리 등

---

## 6. 지금까지 해결한 비자명한 문제들 (디버깅 일지)

> 같은 함정 두 번 빠지지 말라고 기록.

### 6.1. inline UnityWidget 통합 과정 (2026-04-07)

이전엔 "Unity 브릿지가 검증 완료" 라고 메모리에 적혀 있었지만, 사실 검증된 건 **standalone Unity 액티비티 풀스크린 실행**이었고 inline 임베드는 깨진 상태였음. 진짜 inline 임베드를 동작시키기까지 다음 문제들을 넘었음:

| # | 문제 | 해결 |
|---|---|---|
| 1 | `Resources$NotFoundException: String resource ID #0x0` — Unity Player 생성자가 `getString(R.string.game_view_content_description)` 호출 시 ID 0으로 떨어짐 | unityLibrary/src/main/res/values/strings.xml 직접 생성해서 `game_view_content_description` 추가. 김은서가 standalone APK 만들 땐 들어가는데 export 땐 빠지는 경향. 김은서 standalone APK를 `adb pull`로 끌어와서 `aapt dump --values resources`로 비교해서 진단 |
| 2 | 백 버튼 눌러도 Flutter로 안 돌아옴 (Android 홈으로 떨어짐) | UnityPlayerActivity.java에 3중 안전장치 — Android 13+ `OnBackInvokedCallback` PRIORITY_OVERLAY 등록 + `onBackPressed()` 오버라이드 + `onUnityPlayerUnloaded()` `finish()` |
| 3 | 김은서 export #3에 `com.xraph.plugin.flutter_unity_widget/` Kotlin 사본 17개 들어 있음. 처음엔 안 보였는데 내가 `*.java`만 검색해서 놓침 | `*.kt`까지 검색해야 했음 |
| 4 | xraph .kt 사본이 100+ Unresolved reference 에러 — `androidx.lifecycle.*`, `io.flutter.plugin.*` 등 의존성 누락 | unityLibrary build.gradle에 `androidx.lifecycle:lifecycle-runtime`, `androidx.annotation:annotation`, `compileOnly(name: 'flutter', ext:'jar')` 추가 |
| 5 | `FlutterLifecycleAdapter` Unresolved — 김은서 export의 `libs/flutter.jar`가 오래된 버전이라 이 클래스가 없음 | `FlutterUnityWidgetPlugin.kt`에서 `FlutterLifecycleAdapter.getActivityLifecycle(binding)` 호출을 inline 처리 — `(binding.lifecycle as HiddenLifecycleReference).lifecycle` 사용 |
| 6 | `Cannot access 'view': it is private in 'FlutterUnityWidgetController'` — Kotlin private는 클래스 private라 다른 파일에서 접근 불가 | `private var view` → `internal var view`로 변경 (이 패치는 다음 항목으로 우회됨) |
| 7 | R8 단계에서 `Type ...CustomUnityPlayer$Companion is defined multiple times` — pub-cache `flutter_unity_widget` 2022.2.1 패키지의 Android 측 .kt 소스와 unityLibrary의 xraph 사본이 100% 중복 | unityLibrary/src/main/java/com/xraph/ 폴더 통째로 삭제. pub-cache가 단일 출처가 되면서 위의 #4, #5, #6 패치들도 자동으로 무의미해짐 (그 파일들이 없어졌으니까). 단, build.gradle 의존성 추가는 그대로 둠 (혹시 다음 export에 다시 들어올 경우 대비) |
| 8 | 김은서 export #3, #4 매니페스트에 `<activity>` 선언이 통째로 빠져서 옴 — Intent로 띄울 때 `ActivityNotFoundException` 가능 | 호스트 앱 매니페스트(`android/app/src/main/AndroidManifest.xml`)에 `UnityPlayerActivity`를 영구 선언. unityLibrary 재export에 영향 안 받음 |

### 6.2. 김은서 export 받을 때마다 매번 확인해야 하는 6개 체크리스트

자세한 내용은 [`docs/UNITY_INTEGRATION_KR.md`](UNITY_INTEGRATION_KR.md) §3 참조. 김은서 export는 매번 상태가 다르므로 **외워두면 안 되고 받자마자 6개 항목 직접 확인**하는 식으로 운영.

---

## 7. 자주 쓰는 명령어 / 위치

```bash
# 폰 USB 디버깅 + 빌드 + 설치 + 실행 한 방에
cd C:\Users\jiun\Desktop\gecko\gecko
flutter run --release -d <device-id>

# adb 위치 (Flutter SDK는 adb 안 번들함)
C:\Users\jiun\AppData\Local\Android\sdk\platform-tools\adb.exe

# 디바이스 확인
"$ADB" devices

# logcat 캡처 (크래시 진단)
"$ADB" shell am force-stop com.gecko.scan
"$ADB" logcat -c
# (앱 실행 → 크래시 발생)
"$ADB" logcat -d > gecko_crash.log
# 검색 키워드: FATAL, AndroidRuntime, signal, libunity, com.gecko.scan:Unity

# Standalone Unity APK 끌어오기 (비교용)
"$ADB" shell pm path com.DefaultCompany.UnityGaussianSplatting
"$ADB" pull <위 경로> ./standalone.apk

# APK 안의 리소스 덤프 (strings.xml 비교 등)
C:\Users\jiun\AppData\Local\Android\sdk\build-tools\34.0.0\aapt.exe dump --values resources <APK>
```

---

## 8. 관련 문서

- [`CLAUDE.md`](../CLAUDE.md) — Claude Code가 항상 읽는 프로젝트 가이드
- [`docs/UNITY_INTEGRATION_KR.md`](UNITY_INTEGRATION_KR.md) — Unity 통합 상세, 패치 처방, 트러블슈팅
- [`docs/SERVER_TUNNEL_GUIDE.md`](SERVER_TUNNEL_GUIDE.md) — ngrok 셋업, HTTP 컨트랙트
- [`docs/SETUP_GUIDE_KR.md`](SETUP_GUIDE_KR.md) — 프로젝트 첫 셋업
- [`docs/PROJECT_STRUCTURE_KR.md`](PROJECT_STRUCTURE_KR.md) — 디렉터리 트리, 파일 역할
- [`docs/GIT_GUIDE_KR.md`](GIT_GUIDE_KR.md) — git 워크플로우, 브랜치 전략
