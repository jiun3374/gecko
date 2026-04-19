# Unity 통합 가이드 (Gecko)

이 문서는 Flutter 앱과 Unity (Gaussian Splatting) 통합의 **현재 상태**, **재현 가능한 셋업 절차**, **트러블슈팅**, 그리고 **김은서에게 요청해야 할 후속 작업**을 모두 담고 있습니다. 김은서가 Unity 프로젝트를 다시 export 해서 보낼 때마다 처음부터 다시 읽어야 합니다.

> **마지막 검증**: 2026-04-19. Samsung SM-S906N (arm64-v8a) 실기에서 큐브 아이콘 → Unity 풀스크린 → Gaussian Splatting 씬 + 드래그 회전 + 마커 클릭 이동(중앙 바라봄) + 뒤로가기 복귀까지 전부 확인.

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

## 3. 새 unityLibrary 받았을 때 — 검증 체크리스트 + 처방

김은서가 보내는 export는 **버전마다 상태가 다릅니다.** 김은서가 Unity 측 빌드 옵션을 만지면서 어떤 패치는 선반영되고 어떤 건 또 빠집니다. 그래서 "매번 패치 N개" 식으로 외우지 말고, **받자마자 7개 항목을 체크**하고 빠진 것만 보충하는 식으로 진행하세요.

**1회성 영구 패치**: §3.7 (호스트 매니페스트에 `UnityPlayerActivity` 선언)는 `android/app/src/main/AndroidManifest.xml`에 영구 박혀 있고 git이 추적합니다. unityLibrary 재export와 무관하게 살아있으니 다시 적용 안 해도 됨.

### 검증 체크리스트

새 unityLibrary 폴더 받으면 그 폴더 안에서 다음 7개 항목을 직접 열어서 확인:

| # | 무엇을 확인 | 어디서 확인 | 상태가 OK인 조건 |
|---|---|---|---|
| 1 | `unityStreamingAssets` 변수 가드 | `build.gradle` 상단 또는 `aaptOptions` 블록 | 변수 자체가 없거나, 있으면 `project.hasProperty(...)` 가드가 있음 |
| 2 | 하드코딩된 `ndkPath` | `build.gradle` 안 `ndkPath "..."` 라인 | 없거나 주석 처리됨 |
| 3 | `libs/` jar 포함 방식 | `build.gradle` `dependencies` 블록 | `compileOnly fileTree(...)` 또는 `implementation(name: 'unity-classes', ext:'jar')` 형태 (둘 다 OK). `implementation fileTree(...)` 같은 건 △ — 일단 그대로 두고 dup classes 빌드 에러 나면 그때 `compileOnly`로 |
| 4 | `<activity>` 선언 위치 | `src/main/AndroidManifest.xml` `<application>` 안 | unityLibrary 매니페스트에 있든 없든 OK. 단, **있으면** `android:process=":Unity"` 가 들어 있는지 + LAUNCHER intent-filter가 빠져 있는지 확인. 둘 다 안 맞으면 §3.4 처방 적용. **없으면** 호스트 패치(§3.7)가 처리하니 신경 안 써도 됨 |
| 5 | `UnityPlayerActivity.java`의 `onUnityPlayerUnloaded()` | `src/main/java/com/unity3d/player/UnityPlayerActivity.java` | `finish()` 호출 + Android 13+ 백 콜백 + `onBackPressed()` 오버라이드까지 다 들어있어야 함. vanilla 상태(`moveTaskToBack(true)`만 있으면) §3.5 처방 적용 |
| 6 | `strings.xml` 존재 + 필수 string 2개 | `src/main/res/values/strings.xml` | `game_view_content_description`, `app_name` (또는 `unity_app_name`) 둘 다 있어야 함. 빠지면 §3.6 처방 적용 |
| 7 | `com/xraph/plugin/flutter_unity_widget/` 폴더 존재 여부 | `src/main/java/com/xraph/plugin/flutter_unity_widget/` | **폴더 자체가 없는 상태가 OK**. 파일 하나라도 있으면 pub 플러그인과 중복 → §3.8 적용 |

빠진 항목별 처방은 §3.1~§3.6, §3.8에 있습니다. **7개 모두 OK면 그대로 빌드해도 됨.**

### §3.1 — `unityStreamingAssets` 가드 추가

**증상**: Gradle이 시작도 못 하고 `Could not get unknown property 'unityStreamingAssets'`로 죽음.

`unityLibrary/build.gradle` 최상단에 한 줄 추가:
```gradle
apply plugin: 'com.android.library'

def unityStreamingAssets = project.hasProperty('unityStreamingAssets') ? project.property('unityStreamingAssets') : ''   // ← 이 줄 추가

dependencies {
    ...
}
```

### §3.2 — 하드코딩된 `ndkPath` 주석 처리

**증상**: 김은서 PC의 NDK 경로 (`E:/etc/Unity/...`)가 박혀 있는데 우리 PC엔 그 경로 없음.

```gradle
android {
    namespace "com.unity3d.player"
    //ndkPath "E:/etc/Unity/Install/2022.3.62f3/Editor/Data/PlaybackEngines/AndroidPlayer/NDK"   // ← 주석 처리
    ...
}
```

### §3.3 — `implementation fileTree` → `compileOnly fileTree`

**증상**: 라이브러리 모듈에서 `implementation`으로 jar 포함하면 호스트 앱과 dup classes 충돌.

```gradle
dependencies {
    compileOnly fileTree(dir: 'libs', include: ['*.jar'])   // implementation → compileOnly
}
```

### §3.4 — unityLibrary 매니페스트의 `<activity>`에 `:Unity` 추가 + LAUNCHER 제거

**적용 조건**: §3 체크리스트 #4번에서 unityLibrary 매니페스트에 activity가 **선언돼 있는데** `:Unity` process 속성이 없거나 LAUNCHER intent-filter가 들어 있는 경우.

**증상 1**: `:Unity` 프로세스 안 쓰면 Unity가 Flutter 앱과 같은 프로세스에서 돌면서 Surface 충돌, 메모리 충돌 가능. 분리해야 안전.
**증상 2**: vanilla export엔 `<intent-filter>` 안에 `LAUNCHER` 카테고리가 박혀 있어서, Flutter 앱과 별개의 런처 아이콘이 하나 더 생기는 부작용.

```xml
<activity android:name="com.unity3d.player.UnityPlayerActivity"
    android:process=":Unity"   <!-- ← 추가 -->
    android:theme="@style/UnityThemeSelector"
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

> 만약 unityLibrary 매니페스트에 activity 자체가 없는 경우엔 이 처방 건너뛰고 §3.7만 확인하면 됨 — 호스트 매니페스트에 영구 선언돼 있어서 자동으로 처리됨.

### §3.5 — `UnityPlayerActivity.java` 뒤로가기 3중 안전장치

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

### §3.6 — `strings.xml` 생성

**적용 조건**: §3 체크리스트 #6번에서 `strings.xml` 자체가 없거나, 있어도 필수 string이 빠져 있는 경우.

**증상**: 빠지면 `UnityPlayer.<init>` 생성자가 `Resources.getString(R.string.game_view_content_description)`을 호출하다가 ID `0x0`으로 떨어지면서 `Resources$NotFoundException: String resource ID #0x0`로 Unity 프로세스 즉사.

`unityLibrary/src/main/res/values/strings.xml` 생성 (또는 기존 파일에 두 string 추가):

```xml
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="game_view_content_description">Game view</string>
    <string name="unity_app_name">UnityGaussianSplatting</string>
</resources>
```

> `app_name` 이름으로 둬도 동작하긴 하지만, 호스트 앱 라벨(`android:label="gecko"`)과 의미상 충돌해서 `unity_app_name`으로 분리 추천. 김은서 export엔 `app_name`으로 들어 있을 수 있음 — 동작하면 그대로 둬도 OK.

### §3.7 — 호스트 앱 매니페스트의 `UnityPlayerActivity` 선언 (1회성, 이미 적용됨)

**적용 조건**: 영구 패치라서 한 번만 적용. 이미 git에 들어가 있으니 다시 손댈 일 없음.

**왜 호스트에 두는가**: unityLibrary export 마다 매니페스트가 다른 상태로 옴 — 어떤 export는 `<activity>`가 들어 있고, 어떤 export는 `<application>`이 비어 있음. 후자의 경우 매니페스트 머지 후에도 `UnityPlayerActivity`가 어디에도 선언이 안 돼서 `Intent`로 띄울 때 `ActivityNotFoundException`. 호스트 측에 영구 선언해두면 unityLibrary 상태와 상관없이 항상 동작.

**위치**: `android/app/src/main/AndroidManifest.xml` 의 `<application>` 블록 안.

```xml
<activity
    android:name="com.unity3d.player.UnityPlayerActivity"
    android:process=":Unity"
    android:theme="@style/UnityThemeSelector"
    android:screenOrientation="fullUser"
    android:launchMode="singleTask"
    android:configChanges="mcc|mnc|locale|touchscreen|keyboard|keyboardHidden|navigation|orientation|screenLayout|uiMode|screenSize|smallestScreenSize|fontScale|layoutDirection|density"
    android:resizeableActivity="false"
    android:hardwareAccelerated="false"
    android:exported="false">
    <meta-data android:name="unityplayer.UnityActivity" android:value="true" />
    <meta-data android:name="notch_support" android:value="true" />
</activity>
```

> `android:exported="false"` — 외부 앱이 우리 Unity 액티비티를 띄울 수 없게. 우리 앱 내부에서만 (MainActivity의 launchUnity MethodChannel에서만) 띄움.
>
> 만약 unityLibrary 매니페스트에도 같은 activity가 선언돼 있으면 매니페스트 머지 단계에서 충돌 → AGP가 두 선언 중 하나를 골라야 하는데, 호스트가 우선됨. 충돌 경고가 뜨면 호스트 선언에 `tools:replace="android:process,android:theme,..."` 추가 (현재까진 안 떴음).

### §3.8 — `com/xraph/plugin/flutter_unity_widget/` 중복 파일 폴더째 삭제

**적용 조건**: §3 체크리스트 #7번에서 `src/main/java/com/xraph/plugin/flutter_unity_widget/` 폴더에 파일이 하나라도 있는 경우.

**증상 (둘 중 하나 또는 둘 다)**:
- Kotlin 컴파일 에러 대량 — `Unresolved reference 'io'`, `'FlutterActivity'`, `'BinaryMessenger'`, `'PlatformView'`, `'MethodChannel'`, `'lifecycle'`, `'LifecycleOwner'` 등. unityLibrary 모듈엔 Flutter SDK 의존성이 없어서 `io.flutter.*`, `androidx.lifecycle.*`를 못 찾음.
- 위를 고치고 컴파일이 돼도 `:app:mergeLibDexDebug` 단계에서 dex merge 에러: `Type com.xraph.plugin.flutter_unity_widget.OverrideUnityActivity$Companion is defined multiple times: .../flutter_unity_widget/.../..., .../unityLibrary/.../...`. 같은 클래스가 pub 플러그인과 unityLibrary 양쪽에서 컴파일돼서 dex 병합 단계 충돌.

**원인**: 김은서의 `Flutter → Export Android (Plugin)` 메뉴가 pub 플러그인(`flutter_unity_widget: ^2022.2.1`, pubspec.yaml에 선언됨)의 Android 측 소스 전체(`com.xraph.plugin.flutter_unity_widget.*` 패키지)를 unityLibrary에 복사해서 내보냄. pub 플러그인이 이미 같은 클래스들을 제공하므로 중복.

**처방**: 해당 폴더 **전체 삭제**.

```bash
rm -rf android/unityLibrary/src/main/java/com/xraph/
```

`OverrideUnityActivity.kt` 하나만 남기고 나머지 지우는 것도 해봤는데(2026-04-19 디버그 과정), 그것도 pub 플러그인이 제공하는 버전과 충돌해서 동일한 dex merge 에러 발생. **`com/xraph/` 폴더 자체를 통째로 지워야 함.**

**영향**:
- **방식 B (현재 사용 중인 standalone activity)**: 이 파일들을 전혀 안 씀 → 삭제해도 영향 0. 큐브 아이콘 → `com.unity3d.player.UnityPlayerActivity`만 쓰므로 pub 플러그인의 Flutter-side glue 클래스들은 호출 경로에 없음.
- **방식 A (inline UnityWidget)**: pub 플러그인이 제공하는 동일 클래스들이 그대로 동작. 기능 손실 없음.

**배경**: 2026-04-19에 받은 4번째 export에서 처음 발생. 그 이전 export들엔 `com/xraph/` 폴더가 아예 없었음 (김은서가 FlutterUnityIntegration 플러그인을 이번에 새로 설치해서 export한 것으로 보임). 다음 export에서도 똑같이 중복 포함될 가능성이 높으니 **체크리스트 #7번으로 매번 확인**.

---

## 4. `strings.xml` 누락 이슈 (참고)

이 항목은 **§3.6 처방으로 통합**됐습니다. §3 검증 체크리스트 #6번에서 확인하고 빠지면 §3.6 적용.

진단 배경 메모: 처음 받은 두 export엔 `strings.xml`이 통째로 빠져 있어서 `UnityPlayer.<init>` 생성자가 `Resources.getString(R.string.game_view_content_description)` 호출 시 ID `0x0`으로 떨어지며 `Resources$NotFoundException: String resource ID #0x0`로 즉사. 김은서의 standalone APK (`com.DefaultCompany.UnityGaussianSplatting`)를 폰에서 `adb pull`로 끌어와 `aapt dump --values resources`로 비교한 결과, 표준 export엔 `app_name`과 `game_view_content_description` 두 string이 들어 있다는 걸 확인. 그 이후 export(#3)에선 김은서가 직접 포함시켜서 보내줬지만, **다음 export에서 또 빠질 수 있으니 매번 §3 체크리스트 #6번을 확인할 것.**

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
> ### 3. `strings.xml` 자동 포함 유지
>
> 이번 export(#3)엔 `unityLibrary/src/main/res/values/strings.xml`이 잘 들어 있더라 — 고마워. 다음 export 할 때도 빠지지 않게 해줘. 빠지면 Unity Player 생성자가 `R.string.game_view_content_description` 못 찾아서 `Resources$NotFoundException: String resource ID #0x0`로 즉사함. 최소 이 두 줄은 필수:
>
> ```xml
> <string name="game_view_content_description">Game view</string>
> <string name="app_name">UnityGaussianSplatting</string>
> ```
>
> Unity가 보통 자동 생성하는데 export 옵션에 따라 빠지는 경우가 있는 것 같음.
>
> ---
>
> 우선순위는 **#1번이 제일 급함** (드래그는 되는데 핀치/패닝이 안 돼서 사용자가 모델을 가까이서 못 봄). #2번은 좀 큰 작업이라 시간 걸려도 괜찮고 — 사용자가 화면을 손가락으로 회전/줌만 할 수 있어도 일단 검증은 가능해. Flutter 쪽 UI 버튼은 #2번 끝나야 동작.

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
