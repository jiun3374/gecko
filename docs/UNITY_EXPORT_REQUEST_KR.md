# 김은서에게 보낼 다음 Unity export 요구사항

> 2026-05-26 기준. 이전 export(2026-05-25)에 누락된 항목 정리 + 다음 export에 꼭 포함되어야 할 것들.

이 문서는 **김은서에게 그대로 전달**할 메시지 형식입니다. 카톡으로 복사해서 보내세요.

---

## 메시지

은서야, Unity 6 export 받았는데 우리 PC에서 빌드 통과시키려고 우리가 직접 손본 게 많아. 다음에 export 줄 때 아래 5개 사항이 반영돼서 오면 우리 쪽에서 패치할 필요가 거의 없어져. 부탁할게.

### 1. ⚠️ `FlutterUnityIntegration` unitypackage 설치 (제일 중요)

지금 export엔 `unityLibrary/src/main/java/com/xraph/` 폴더가 **빠져있어**. 이 폴더가 없으면 Flutter ↔ Unity 양방향 통신이 안 돼서, 우리 앱의 **회전/클릭이동 버튼이 Unity로 명령을 못 보내**. 그래서 지금은 큐브 아이콘 누르면 Unity가 풀스크린으로 따로 뜨는 방식밖에 못 써 (Flutter UI 버튼 죽음).

**설치 절차:**

1. https://github.com/juicycleff/flutter-unity-view-widget 에서 `unity/` 폴더 안의 **`UnityPackage` 파일** 받기 (timbotimbo fork도 OK: https://github.com/timbotimbo/flutter-unity-view-widget)
2. Unity Editor에서 **`Assets → Import Package → Custom Package`** → 받은 `.unitypackage` 선택
3. 메뉴 바에 **`Flutter`** 메뉴가 새로 생김. 그 안의 **`Export Android (Plugin)`** 클릭 — 이걸로 export하면 자동으로 `com/xraph/plugin/flutter_unity_widget/` 폴더가 unityLibrary 안에 포함됨

> **주의**: 일반 `Build → Export Project`는 안 됨. 반드시 `Flutter → Export Android (Plugin)` 메뉴 써야 함.

### 2. IL2CPP prebuilt 포함 (또는 Mono 백엔드)

지금 export엔 IL2CPP **C++ 소스만** 들어있고 **컴파일된 결과물(`libil2cpp.so`)이 없어**. 우리는 Unity Editor가 없어서 IL2CPP를 직접 컴파일 못 해. 이번엔 네가 standalone APK도 같이 줘서 거기서 `libil2cpp.so` (76MB) 추출해서 우회했는데, 매번 그렇게 하긴 힘들어.

**둘 중 하나로 export 해줘:**

#### 방법 A — Mono 백엔드 (제일 간단하고 확실)

1. **`Edit → Project Settings → Player → Other Settings`** 열기
2. **`Configuration → Scripting Backend`** 항목을 **`IL2CPP` → `Mono2x`** 로 변경
3. 그 다음 평소처럼 export
4. 끝. IL2CPP 컴파일이 아예 불필요해져서 우리가 손쓸 게 없어. Gaussian Splatting은 GPU 작업이라 Mono로 해도 성능 차이 거의 없음.

#### 방법 B — IL2CPP 유지하고 prebuilt 포함

1. **`File → Build Settings`** (또는 `Build Profiles`) 에서 **`Export Project` 체크 해제**
2. 하단 **`Build`** 클릭 → APK 한 번 만들기. 폰 연결 안 돼있어도 됨. IL2CPP가 실제 컴파일됨 (3~5분).
3. 빌드 끝나면 다시 같은 창에서 **`Export Project` 체크 켜고** → **`Export`** 또는 **`Build`** 클릭
4. 이번엔 IL2CPP 캐시가 같이 들어가서 prebuilt 포함됨

### 3. `shared/` 폴더 같이 보내기

`unityLibrary/build.gradle` 안에 이런 라인이 있어:
```gradle
apply from: '../shared/keepUnitySymbols.gradle'
apply from: '../shared/common.gradle'
```
이게 `unityLibrary` **옆에 있는** `shared/` 폴더를 가리키는데, 지금 그 폴더가 같이 안 와. **압축할 때 `unityLibrary/` 폴더만 잡지 말고, 같은 부모 폴더에 있는 `shared/` 도 같이 잡아서** 압축해줘. 두 폴더가 나란히 있는 구조.

### 4. `strings.xml`에 `app_name` 포함

`unityLibrary/src/main/res/values/strings.xml`에 지금 `game_view_content_description` 하나만 있는데, 그 옆에 **`unity_app_name`** (또는 `app_name`) 도 같이 있어야 해. 없으면 Unity Player가 `Resources$NotFoundException`으로 즉사하는 경우가 있어. 최소 두 줄 필요:
```xml
<string name="game_view_content_description">Game view</string>
<string name="unity_app_name">UnityGaussianSplatting</string>
```

### 5. `GeckoManager.LoadModel(string)` 처리 — 6개 키 받게

서버에서 받은 Gaussian Splatting 번들을 Flutter가 다운로드해서 Unity에 경로로 전달하는데, 이전엔 PLY 한 파일이라 `{"model": "/path/to/file"}` 한 키였지만, 이제 5개 `.bytes` + cameras.json **6개 파일**이 돼서 payload 구조가 바뀌었어. 다음과 같은 형식으로 보낼 거야:

```json
{
  "chunk":   "/data/.../scanId/chunk.bytes",
  "color":   "/data/.../scanId/color.bytes",
  "other":   "/data/.../scanId/other.bytes",
  "pos":     "/data/.../scanId/pos.bytes",
  "sh":      "/data/.../scanId/sh.bytes",
  "cameras": "/data/.../scanId/cameras.json"
}
```

`GeckoManager.LoadModel(string payload)` 안에서 이 6개 키를 파싱해서 GaussianSplatting renderer에 넘기면 돼. payload가 **빈 객체 `{}` 이거나 키가 일부만 있으면** StreamingAssets 안의 5개 .bytes를 fallback으로 쓰도록 해줘 (지금처럼 테스트용 데이터로 동작).

또 메시지 두 개 더 받을 거야:
- `SetViewerMode` payload: `"orbit"` 또는 `"click"` 문자열. 회전 모드인지 클릭이동 모드인지.
- `ResetCamera` payload: 빈 문자열. 카메라 초기 위치 복귀.

응답으로 Unity → Flutter로 다음 문자열을 `UnityPlayer.UnitySendMessage` (또는 FlutterUnityIntegration이 제공하는 메서드) 로 보내주면 우리가 받음:
- `READY` — Unity GameObject 초기화 완료
- `MODEL_LOADED` — LoadModel 처리 완료
- `ERROR:<메시지>` — 에러 발생 (콜론 뒤에 사람이 읽을 메시지)

---

### 요약 체크리스트

다음 export 압축본 보내기 전에:

- [ ] FlutterUnityIntegration unitypackage 설치 + `Flutter → Export Android (Plugin)` 메뉴로 export
- [ ] Scripting Backend = Mono2x **또는** Build APK 한 번 → Export
- [ ] `unityLibrary` + `shared` 두 폴더 같이 압축
- [ ] `strings.xml`에 `unity_app_name` 포함됨
- [ ] `GeckoManager.LoadModel`이 6개 키 JSON 파싱하도록 스크립트 수정
- [ ] `SetViewerMode("orbit"/"click")`, `ResetCamera("")` 핸들러 추가
- [ ] Unity → Flutter `READY`, `MODEL_LOADED`, `ERROR:...` 메시지 송신

이 7개 다 되면 우리는 받자마자 `unityLibrary`/`shared` 두 폴더만 `android/`에 풀고 바로 빌드 가능해. 지금처럼 patch 5개 적용할 필요 없어져.

---

## 우리(Flutter) 측이 알아둘 점

(이 섹션은 김은서한테 보내는 거 아니고 우리 메모)

- `FeatureFlags.unityViewerEnabled = false`로 임시 복귀. 김은서가 #1번(FlutterUnityIntegration 설치) 완료해서 `com/xraph/` 폴더 포함된 export 주면 다시 `true`로 켜기.
- 큐브 아이콘 → standalone Unity 풀스크린은 그대로 동작. Unity 안에서 사용자가 직접 드래그/탭으로 회전/이동.
- Flutter UI의 회전/클릭이동/리셋 버튼은 inline UnityWidget 활성화 전까지 dead code.
- 다음 export 받으면 `docs/UNITY_INTEGRATION_KR.md` §3 체크리스트로 다시 검증.
