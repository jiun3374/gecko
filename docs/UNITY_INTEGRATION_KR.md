# Unity 통합 가이드 (Gecko)

이 문서는 Flutter 앱과 Unity (Gaussian Splatting) 통합의 **현재 상태**, **재현 가능한 셋업 절차**, **트러블슈팅**, 그리고 **김은서에게 요청해야 할 후속 작업**을 모두 담고 있습니다. 김은서가 Unity 프로젝트를 다시 export 해서 보낼 때마다 처음부터 다시 읽어야 합니다.

> **마지막 검증**: 2026-04-07. Samsung SM-S906N (arm64-v8a) 실기에서 큐브 아이콘 → Unity 풀스크린 → Gaussian Splatting 씬 렌더링 확인.

---

## 1. 큰 그림 — 두 가지 통합 방식과 우리의 선택

`flutter_unity_widget` 패키지로 Unity를 Flutter 앱에 통합할 때 가능한 방식은 두 가지입니다.

### 방식 A — Inline 임베드 (`UnityWidget`)
- `viewer_screen.dart`에 `UnityWidget(...)`을 두고 Flutter 위젯 트리 안에서 Unity가 렌더링되는 방식
- Flutter ↔ Unity 양방향 통신 가능 (`postMessage`로 GameObject에 명령 보내기, 응답 받기)
- **필수 조건**: Unity 프로젝트 측에 **`FlutterUnityIntegration` 플러그인 설치 후 export** 해야 함. 일반 Build APK나 일반 Export Android Project로는 절대 안 됨. 그 플러그인이 만들어주는 `OverrideUnityActivity.java`가 없으면 동작 자체가 불가
- **현재 상태**: ❌ **불가능**. 김은서의 Unity 프로젝트엔 플러그인이 설치돼 있지 않음

### 방식 B — 별도 액티비티 풀스크린 실행 (현재 사용 중)
- 큐브 아이콘 → `MethodChannel('gecko/unity').invokeMethod('launchUnity')` → `MainActivity.kt`가 `Intent`로 `com.unity3d.player.UnityPlayerActivity` 를 별도 프로세스(`:Unity`)에서 띄움 → Unity 풀스크린 → 뒤로가기로 종료
- Vanilla Unity Android Project export로도 동작 가능
- **단점**: Flutter ↔ Unity 통신 채널 없음. 즉 `viewer_screen.dart`의 오빗/이동/리셋 버튼 같은 Flutter UI 컨트롤이 Unity로 명령을 보낼 수 없음 (`_unityController`가 `null`)
- **현재 상태**: ✅ **동작 중**. 큐브 아이콘 누르면 Unity 풀스크린으로 Gaussian Splatting 씬 보임

**우리는 지금 방식 B를 쓰고 있고**, viewer 화면의 inline `UnityWidget`은 `FeatureFlags.unityViewerEnabled = false`로 비활성화 (placeholder 폴백). 방식 A로 가려면 김은서가 작업해줘야 함 — §6 참조.

---

## 2. unityLibrary 폴더의 출처와 git 상태

- `android/unityLibrary/`는 **`.gitignore` 됨** (`# Unity export (별도 배포)`)
- 김은서가 카카오톡으로 폴더 통째로 압축해서 보내줌
- 받은 위치 예시: `C:\Users\jiun\Documents\카카오톡 받은 파일\unityLibrary\`
- 받을 때마다 vanilla export 상태이므로 **§3의 패치 5종 + §4의 strings.xml** 을 매번 새로 적용해야 함
- 김은서가 보내야 할 것은 **Build → Export Android Project** (또는 플러그인 설치 후 Flutter → Export Android Plugin) 이지, **Build → APK가 아님**. APK 파일은 standalone 검증용으로만 의미 있고 통합엔 못 씀

---

## 3. 새 unityLibrary 받았을 때 적용해야 하는 패치 5종

순서대로 적용:

### 패치 1 — `unityLibrary/build.gradle` 최상단에 `unityStreamingAssets` 가드 추가

**증상**: 안 하면 Gradle이 빌드 시작도 못 하고 `Could not get unknown property 'unityStreamingAssets'`로 죽음.

```gradle
apply plugin: 'com.android.library'

def unityStreamingAssets = project.hasProperty('unityStreamingAssets') ? project.property('unityStreamingAssets') : ''   // ← 이 줄 추가

dependencies {
    ...
}
```

### 패치 2 — `unityLibrary/build.gradle`의 하드코딩된 `ndkPath` 주석 처리

**증상**: 김은서 PC의 NDK 경로 (`E:/etc/Unity/...`)가 박혀 나오는데, 우리 PC엔 그 경로 없음.

```gradle
android {
    namespace "com.unity3d.player"
    //ndkPath "E:/etc/Unity/Install/2022.3.62f3/Editor/Data/PlaybackEngines/AndroidPlayer/NDK"   // ← 주석 처리
    compileSdkVersion 36
    ...
}
```

### 패치 3 — `unityLibrary/build.gradle`의 `implementation fileTree` → `compileOnly fileTree`

**증상**: 라이브러리 모듈에서 `implementation`으로 jar 포함하면 호스트 앱과 dup classes 충돌.

```gradle
dependencies {
    compileOnly fileTree(dir: 'libs', include: ['*.jar'])   // implementation → compileOnly
}
```

### 패치 4 — `unityLibrary/src/main/AndroidManifest.xml`의 `UnityPlayerActivity`에 `:Unity` 프로세스 + LAUNCHER 제거

**증상 1**: `:Unity` 프로세스 안 쓰면 Unity가 Flutter 앱과 같은 프로세스에서 돌면서 Surface 충돌, 메모리 충돌 가능. 분리해야 안전.
**증상 2**: vanilla export엔 `<intent-filter>` 안에 `LAUNCHER` 카테고리가 박혀 있어서, Flutter 앱과 별개의 런처 아이콘이 하나 더 생기는 부작용.

```xml
<activity android:name="com.unity3d.player.UnityPlayerActivity"
    android:process=":Unity"   <!-- ← 추가 -->
    android:theme="@style/UnityThemeSelector"
    android:screenOrientation="fullUser"
    ...>
    <!-- ↓ 이 intent-filter 블록 통째로 삭제 -->
    <!--
    <intent-filter>
        <category android:name="android.intent.category.LAUNCHER" />
        <action android:name="android.intent.action.MAIN" />
    </intent-filter>
    -->
    <meta-data android:name="unityplayer.UnityActivity" android:value="true" />
    <meta-data android:name="notch_support" android:value="true" />
</activity>
```

### 패치 5 — `unityLibrary/src/main/java/com/unity3d/player/UnityPlayerActivity.java` 뒤로가기 처리

**증상**: 안 하면 Unity 풀스크린에서 뒤로가기 눌렀을 때:
1. `moveTaskToBack(true)`만 호출돼서 Flutter 앱이 아닌 안드로이드 홈으로 떨어짐
2. 그 전에 Unity의 input system이 백 버튼 이벤트를 가로채서 `onUnityPlayerUnloaded()`까지 도달도 안 함
3. 결과: 뒤로가기를 눌러도 아무 일도 안 일어남

3가지를 동시에 해결해야 함 — 새 백 콜백 API 등록 + `onBackPressed()` 오버라이드 + `onUnityPlayerUnloaded()` 수정.

```java
package com.unity3d.player;

import android.app.Activity;
import android.content.Intent;
// ... 기존 import 유지 ...
import android.os.Build;                                  // ← 추가
import android.os.Bundle;
// ... 기존 import 유지 ...
import android.window.OnBackInvokedDispatcher;            // ← 추가
import android.os.Process;

public class UnityPlayerActivity extends Activity implements IUnityPlayerLifecycleEvents
{
    // ...

    @Override protected void onCreate(Bundle savedInstanceState)
    {
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        super.onCreate(savedInstanceState);

        String cmdLine = updateUnityCommandLineArguments(getIntent().getStringExtra("unity"));
        getIntent().putExtra("unity", cmdLine);

        mUnityPlayer = new UnityPlayer(this, this);
        setContentView(mUnityPlayer);
        mUnityPlayer.requestFocus();

        // ↓ 여기서부터 추가: Android 13+ 백 콜백을 PRIORITY_OVERLAY로 등록해서 Unity 입력 시스템보다 먼저 잡기
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_OVERLAY,
                this::finish
            );
        }
    }

    // ↓ 추가: 구버전 Android fallback
    @Override
    public void onBackPressed() {
        finish();
    }

    // ↓ moveTaskToBack(true) → finish() 로 변경
    @Override public void onUnityPlayerUnloaded() {
        finish();
    }

    // ... 나머지 동일 ...
}
```

---

## 4. 추가 필수 파일 — `strings.xml`

김은서 export엔 항상 `unityLibrary/src/main/res/values/strings.xml`이 빠져 있음. 빠지면 `UnityPlayer.<init>` 생성자가 `Resources.getString(R.string.game_view_content_description)`을 호출하다가 ID `0x0`으로 떨어지면서:

```
java.lang.RuntimeException: Unable to start activity ComponentInfo{com.gecko.scan/com.unity3d.player.UnityPlayerActivity}:
android.content.res.Resources$NotFoundException: String resource ID #0x0
    at com.unity3d.player.i0.<init>(Unknown Source:104)
    at com.unity3d.player.UnityPlayer.<init>(SourceFile:3)
    at com.unity3d.player.UnityPlayerActivity.onCreate(SourceFile:31)
```

이 예외로 Unity 프로세스가 즉사함. **해결**: 새 export 받을 때마다 다음 파일을 직접 만들어주기.

**파일 경로**: `android/unityLibrary/src/main/res/values/strings.xml`

```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="game_view_content_description">Game view</string>
    <string name="unity_app_name">UnityGaussianSplatting</string>
</resources>
```

> 호스트 앱(`com.gecko.scan`)이 `android:label="gecko"`로 라벨을 박아둬서 `app_name` 충돌 방지를 위해 `unity_app_name`이라는 이름으로 분리. `game_view_content_description`이 핵심 (Unity Player 생성자가 직접 참조).
>
> 진단 과정에서 `aapt dump --values resources` 로 김은서의 standalone APK (`com.DefaultCompany.UnityGaussianSplatting`) 리소스를 덤프해서, 표준 export엔 이 두 string이 들어 있다는 걸 확인함.

---

## 5. Flutter 측 설정

| 항목 | 값 / 위치 |
|---|---|
| Inline `UnityWidget` 활성화 | ❌ `lib/core/constants/feature_flags.dart` → `unityViewerEnabled = false` |
| 큐브 아이콘 (Unity 진입점) | `lib/features/home/home_screen.dart:43` — AppBar 우상단 `Icons.view_in_ar`. "나중에 제거" 주석이지만 §6 끝나기 전엔 **이게 유일한 진입점**이라 절대 지우지 말 것 |
| 큐브 → MethodChannel | `MethodChannel('gecko/unity').invokeMethod('launchUnity')` |
| Native 핸들러 | `android/app/src/main/kotlin/com/gecko/scan/MainActivity.kt` — `launchUnity` 받으면 `Intent(this, com.unity3d.player.UnityPlayerActivity::class.java)` 로 startActivity |
| Viewer 화면 | `lib/features/viewer/viewer_screen.dart` — 현재 폴백 placeholder만 보이는 상태. 오빗/줌/패닝 버튼은 dead code (§6 끝나면 살아남) |

---

## 6. 김은서에게 요청해야 할 작업 (메시지 전문)

**다음 메시지를 그대로 김은서에게 보내세요.** §1~5 셋업이 끝난 뒤에 보내는 게 맞고, 김은서가 회신해주는 폴더는 다시 §3~4 절차로 받아야 함.

> 은서야, Unity 통합 관련해서 부탁할 게 두 개 있어. 둘 다 모바일에서 Gaussian Splatting을 제대로 보여주려면 필요한 거야.
>
> ### 1. 모바일 카메라 컨트롤 — 핀치 줌 / 2지 패닝 추가
>
> 폰에서 테스트해본 결과:
> - ✅ **1지 드래그 → 카메라 오빗 (회전)**: 동작함
> - ❌ **2지 핀치 → 줌 인/아웃**: 안 됨
> - ❌ **2지 드래그 → 패닝 (이동)**: 안 됨
>
> 지금은 회전만 되니까 사용자가 모델을 가까이서 보거나 옆면을 보는 게 불가능해. 핀치 줌이랑 2지 패닝을 카메라 컨트롤 스크립트에 추가해줘. Unity의 `Input.touchCount`로 손가락 개수 보고 분기하거나, 새 Input System 쓰면 `EnhancedTouch`로 처리할 수 있어. Unity Asset Store에 무료 "Mobile Camera Controller" 류 에셋도 많고, 직접 짜면 50줄 정도면 충분해.
>
> ### 2. `FlutterUnityIntegration` 플러그인 설치 + 전용 export
>
> 지금은 큐브 아이콘 → Unity 액티비티가 별도 풀스크린으로 띄워지는 방식이라 Flutter UI에서 Unity로 명령을 보낼 수가 없어 (예: 우리 앱의 오빗/리셋 버튼들). 이걸 가능하게 하려면 `flutter_unity_widget` 플러그인의 Unity 측 짝꿍인 `FlutterUnityIntegration`을 설치해야 해.
>
> **설치 방법:**
> 1. 이 URL에서 unitypackage 받기 → https://github.com/juicycleff/flutter-unity-view-widget (`unity/` 폴더 안에 있어)
> 2. Unity에서 `Assets → Import Package → Custom Package`로 임포트
> 3. 메뉴바에 새로 생긴 **`Flutter → Export Android (Plugin)`** 클릭 (절대 일반 Build APK나 일반 Export Android 아님!)
> 4. 결과 폴더 통째로 압축해서 카톡으로 보내줘
>
> 이렇게 export된 폴더에는 `OverrideUnityActivity.java`라는 새 클래스가 들어 있을 거야 (`unityLibrary/src/main/java/com/xraph/plugin/flutter_unity_widget/` 경로). 이게 들어 있어야 Flutter ↔ Unity 양방향 통신이 가능해.
>
> ### 3. 이전 export에서 빠져 있던 파일 (참고용)
>
> 지금 export에 `unityLibrary/src/main/res/values/strings.xml`이 없어서 Unity Player가 시작할 때 `Resources$NotFoundException: String resource ID #0x0`로 죽는 버그가 있었어. 우리 쪽에서 임시로 만들어서 해결했는데, 다음 export 할 때도 똑같이 빠질 가능성 있으니 한 번 확인해봐줘. 최소한 아래 두 줄은 들어가 있어야 해:
>
> ```xml
> <string name="game_view_content_description">Game view</string>
> <string name="unity_app_name">UnityGaussianSplatting</string>
> ```
>
> 일반적으로 Unity가 자동 생성해주는 파일인데 왜 빠져 있는지 모르겠어. Unity 버전이나 export 옵션이랑 관련 있을 수도.
>
> ---
>
> 우선순위는 **#1번이 제일 급함**. #2번은 좀 큰 작업이라 시간 걸려도 괜찮고 — 사용자가 화면을 손가락으로 회전/줌만 할 수 있어도 일단 검증은 가능해. Flutter 쪽 UI 버튼은 #2번 끝나야 동작.

---

## 7. 트러블슈팅 — logcat으로 크래시 원인 잡기

### adb 위치
Flutter SDK는 adb를 번들하지 않음. Android SDK platform-tools 사용:
```
C:\Users\jiun\AppData\Local\Android\sdk\platform-tools\adb.exe
```

### 폰 USB 디버깅 연결 절차
1. 폰 알림창 → "USB로 연결됨" 알림 → **파일 전송 (MTP)** 또는 **PTP** 선택 (충전 전용은 안 됨)
2. 폰 화면에 "USB 디버깅을 허용하시겠습니까?" 팝업 → **이 컴퓨터에서 항상 허용** 체크 → **허용**
3. PC에서 `adb devices`로 `device` 상태 확인. `unauthorized` 면 위 팝업 다시 확인. 안 잡히면 `adb kill-server && adb start-server` 후 재확인.

### 크래시 캡처 절차
```bash
ADB="/c/Users/jiun/AppData/Local/Android/sdk/platform-tools/adb.exe"

# 1. 앱 강제 종료 + 로그 클리어
"$ADB" shell am force-stop com.gecko.scan
"$ADB" logcat -c

# 2. 폰에서 앱 다시 켜고 → 큐브 아이콘 누르고 → 크래시 발생시키기

# 3. 로그 덤프
"$ADB" logcat -d > gecko_crash.log
```

`gecko_crash.log` 안에서 다음 키워드 검색:
- `FATAL EXCEPTION` — Java 예외
- `AndroidRuntime` — 스택트레이스
- `signal \d`, `SIGSEGV`, `SIGABRT` — 네이티브 크래시
- `libunity`, `libil2cpp`, `tombstone` — Unity 네이티브 측 문제
- `com.gecko.scan:Unity` — `:Unity` 별도 프로세스 로그만 필터

### 빌드 방법
폰 USB 연결한 상태에서:
```bash
cd C:\Users\jiun\Desktop\gecko\gecko
flutter run --release -d <device-id>
```
첫 빌드는 IL2CPP 컴파일 때문에 4~5분 걸리지만, 인크리멘탈 빌드는 1~2분. APK는 `build/app/outputs/flutter-apk/app-release.apk`에 생성됨 (~102 MB).

`flutter clean`은 IL2CPP 캐시까지 다 날려서 첫 빌드 시간이 다시 걸리니까, **꼭 필요한 경우에만** (Gradle 설정 바꿨거나, unityLibrary 폴더 통째로 갈아치웠을 때) 사용.

---

## 8. 알려진 제약사항

- **arm64-v8a only** — `android/app/build.gradle.kts`의 `abiFilters += "arm64-v8a"`. 32비트 ARM이나 x86 에뮬레이터에서는 동작 안 함. arm64 디바이스 또는 arm64 에뮬레이터 이미지 필수.
- **Flutter UI 컨트롤 (오빗/줌/리셋 버튼) dead code** — §1 방식 B를 쓰는 동안은 `viewer_screen.dart`의 컨트롤 버튼이 Unity로 메시지를 보낼 수 없음. §6의 #2번 작업 끝나야 살아남.
- **viewer 화면 자체가 placeholder** — 카드 → viewer 진입은 그냥 정적 placeholder만 보임. 진짜 3D 보려면 큐브 아이콘 사용.
- **첫 진입 ~1초 검은 화면** — `:Unity` 별도 프로세스 부팅 + 네이티브 라이브러리 로드 시간 (libunity.so + libil2cpp.so). 정상.

---

## 9. 관련 파일 한눈에

| 무엇 | 어디 |
|---|---|
| 이 문서 | `docs/UNITY_INTEGRATION_KR.md` |
| 큐브 아이콘 (진입점) | `lib/features/home/home_screen.dart:43` |
| Native 핸들러 | `android/app/src/main/kotlin/com/gecko/scan/MainActivity.kt` |
| Inline 임베드 토글 | `lib/core/constants/feature_flags.dart` |
| Viewer 화면 (placeholder) | `lib/features/viewer/viewer_screen.dart` |
| Viewer Provider (dead code) | `lib/features/viewer/viewer_provider.dart` |
| unityLibrary (gitignored) | `android/unityLibrary/` |
| 백업 (필요 없으면 삭제) | `android/unityLibrary.old/` |
