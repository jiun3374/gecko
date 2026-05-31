# Unity vs WebView 3D 뷰어 — 비교 정리

> 2026-05-31에 Unity 통합을 포기하고 WebView(`flutter_inappwebview` + `mkkellogg/GaussianSplats3D`) 로 전환한 배경과, 두 방식의 본질적 차이를 정리합니다. 다음에 누가 들어와도 "왜 이렇게 갔는지" 한 번에 알 수 있도록.

## 결론 한 줄

**Unity는 일주일 + 김은서 여러 번의 export 작업에도 안정화 안 됐고, WebView는 하루 + 한 사람으로 동작했음.** 모델 파일 포맷이 Unity 전용 `.bytes` 번들에서 학계 표준 PLY로 바뀌어서, 어떤 GS 뷰어와도 호환됨.

---

## "폰에서 렌더링 하는 게 아닌가?" — 한다

WebView도 **폰 GPU**로 렌더링합니다. Chromium의 WebGL이 폰 OpenGL ES 드라이버를 호출해서 폰 GPU에 그림. 서버가 미리 그려서 보내주는 게 아닙니다.

차이는 *어디서* 그리는지가 아니라 *어떤 엔진으로* 그리는지:

| | 그리는 곳 | 그리는 엔진 |
|---|---|---|
| Unity | 폰 GPU | Unity Engine (네이티브 C++ → IL2CPP) |
| WebView | 폰 GPU | Chromium WebGL (JS + GPU 호출) |

둘 다 클라이언트-사이드 렌더링. 인터넷은 라이브러리 로드용으로만 쓰고(그것마저 이제 오프라인 번들), 모델 데이터는 폰 안에서 처리됨.

---

## 8가지 차원 비교

| 차원 | Unity 방식 (옛) | WebView 방식 (지금) |
|---|---|---|
| **렌더링 엔진** | Unity 3D 엔진. Vulkan/GLES 네이티브. 별도 `:Unity` 프로세스 풀스크린 | Chromium WebGL + Three.js + GaussianSplats3D. Flutter 위젯 트리 안 |
| **앱 구조** | 큐브 아이콘 → MethodChannel → Intent → 별도 액티비티가 풀스크린. 뒤로가기로만 복귀 | viewer 화면에 `InAppWebView` 위젯 임베드. AppBar/하단 컨트롤 모두 Flutter Material |
| **Flutter ↔ 뷰어 통신** | **불가능** (별도 프로세스). 김은서가 외부 모델 경로 받는 코드 추가해줘야 했음 (작업 안 됨) | **양방향**. `evaluateJavascript` + `addJavaScriptHandler` 로 자유롭게 데이터 주고받음 |
| **모델 포맷** | `.bytes` 5개 (`chunk/color/other/pos/sh`) — Unity 전용 압축. 매번 별도 export 필요 | **표준 PLY** 단일 파일 — GS 학계/오픈소스 표준. 어떤 GS 뷰어든 호환 |
| **빌드 흐름** | 김은서가 export → 받음 → 매번 5종 패치 (`build.gradle`, `AndroidManifest`, `UnityPlayerActivity.java`, `strings.xml`, `libil2cpp.so` 추출) → 빌드 | `assets/web/viewer.html` 한 파일 + 의존성. **export 작업 0회**. `unityLibrary/` 폴더 통째 제거 가능 |
| **그래픽 백엔드 문제** | Vulkan vs GLES 빌드 옵션이 export에 박힘. 김은서가 잘못 export하면 `SplatUtilities.compute Kernel at index (0) is invalid` 식으로 죽음 (5/28 export 케이스) | Chromium이 알아서 처리. WebGL 위에 추상화돼있어 백엔드 신경 안 씀 |
| **APK 크기** | unityLibrary(~150MB) + libil2cpp.so(76MB) → APK 167MB. 거의 Unity 런타임 무게 | WebView는 시스템 제공이라 추가 0MB. `flutter_inappwebview` ~몇 MB + GS3D/three 번들 ~900KB. unityLibrary 제거 후 APK **~40MB** 예상 |
| **iOS** | Unity export 따로 + WKUnity 통합 별도 | `flutter_inappwebview`가 iOS WKWebView도 자동 지원. **`viewer.html` 그대로 재사용** |

---

## 우리가 겪었던 문제들 (2026-04~05)

WebView로 전환하면서 사라진 이슈들:

| Unity에서 막혔던 것 | WebView에서는 |
|---|---|
| 매번 export 받을 때마다 7개 체크리스트 + 5종 패치 | export 자체가 없음 |
| `libil2cpp.so`가 export에서 누락되어 `test.apk`에서 추출해 끼워넣기 | 그런 개념 자체가 없음 |
| Vulkan/GLES 그래픽 백엔드 미스매치 → compute shader 통째 strip | WebGL이 알아서 처리 |
| `GeckoManager`가 `StreamingAssets`의 데모 mobile_bins만 보여줌. 사용자가 찍은 외부 모델 못 받음 | Flutter가 base64 data URL로 어떤 PLY든 직접 전달 |
| 별도 `:Unity` 프로세스라 Flutter ↔ Unity 양방향 통신 불가 | JavaScript handler로 자유 통신 |
| `arm64-v8a only`, x86 에뮬레이터 실패 | 모든 안드로이드 + iOS |
| 뒤로가기 처리에 Android 13+ 백 콜백 + `onBackPressed` 오버라이드 + `finish()` 3중 안전장치 패치 | Flutter Navigator pop 한 번이면 끝 |

---

## 단점 / 주의점

- **GS3D 라이브러리**: Three.js 0.157.0 + GaussianSplats3D 0.4.6를 `assets/web/lib/`에 번들로 포함. **인터넷 없어도 동작**. 라이브러리 업데이트는 수동 (CDN에서 받아 다시 넣기).
- **WebGL splat 한계**: 100만 splat 이상은 모바일 WebGL이 GPU 메모리로 버거움 (frame drop 60→15fps). 30~50만이 모바일 sweet spot. 현재 데모 모델은 ~8만 수준이라 충분히 여유.
- **Unity가 줄 수 있었던 기능 일부 누락 (이론상)**: 예를 들어 Unity 측 POI(웨이포인트) 클릭 이동. WebView 측에 다시 구현하려면 추가 JS 작업. 단, 이건 Unity에서도 김은서 작업이라 시작점은 동일.
- **큰 PLY 파일 처리는 shelf 전환으로 해결됨** (아래 §데이터 전송 진화 참조). 100MB+ 도 메모리 부담 없이 처리.

---

## 데이터 전송 방식 진화 (3단계)

WebView 전환 후에도 **PLY 파일을 어떻게 viewer로 전달하느냐**가 2번 큰 변경을 겪었습니다. 메모리/UI 성능에 직접 영향이라 정리.

### 1단계 — `file://` 직접 로드 ❌ (실패)

처음엔 viewer.html이 PLY 파일을 `file:///data/data/com.gecko.scan/.../model.bytes`로 직접 fetch 시도.

```
Chromium fetch API:
  "URL scheme 'file' is not supported"
  TypeError: Failed to fetch
```

**원인**: WebView Chromium의 fetch API는 `file://` 스킴 차단. `allowFileAccessFromFileURLs: true`는 XHR만 영향, fetch는 별개.

### 2단계 — base64 data URL ⚠️ (동작하지만 무거움)

Flutter가 PLY 파일을 읽어 base64로 인코딩 → `data:application/octet-stream;base64,...` URL 만들어 JS에 전달.

```
PLY 20MB
  ↓ Flutter readAsBytes() — 20MB 메모리에 적재
  ↓ base64.encode() — UI 쓰레드 ~1초 freeze, 27MB 문자열
  ↓ evaluateJavascript('window.loadModel("data:...")')
  ↓ Flutter→Native IPC로 27MB 직렬화 전송
  ↓ Chromium V8 파싱 27MB
  ↓ JS: data URL → Blob 디코딩 (20MB)
  ↓ GS3D 통째 ArrayBuffer 받아서 파싱

피크 메모리: ~67MB (PLY + base64 + Blob)
UI 쓰레드 멈춤: ~1초
100MB+ PLY: 메모리 200MB+, OOM 위험
```

작은 모델은 OK지만 큰 공간 모델로 가면 막힘.

### 3단계 — shelf 로컬 HTTP 서버 ✅ (현재)

`localhost`에 임의 포트로 작은 HTTP 서버. WebView가 `http://localhost:PORT/viewer.html`로 시작 → 같은 origin에서 `/model.ply`, `/cameras.json`, `/lib/*` 다 fetch.

```
PLY 20MB (디스크에 그대로)
  ↓ HttpServer가 file.openRead() — 64KB chunk씩
  ↓ TCP socket으로 chunk 흘려보냄
  ↓ Chromium fetch가 chunk 도착하는 대로 받음
  ↓ GS3D가 ReadableStream으로 점진적 파싱 + GPU 업로드

피크 메모리: ~64KB chunk + GS3D 내부 버퍼만
UI 쓰레드 멈춤: 0 (dart:io async)
100MB+ PLY: 여전히 ~64KB chunk
첫 splat 보이는 시점: progressive (전체 다운로드 기다리지 않음)
```

| 항목 | base64 | shelf |
|---|---|---|
| PLY 메모리 적재 | 통째 20MB | 0 (stream) |
| base64 인코딩 | UI freeze ~1초 | 불필요 |
| IPC 페이로드 | 27MB 문자열 | 64KB chunk |
| JS 메모리 | data URL 27MB + Blob 20MB | 점진 |
| 100MB+ PLY | 200MB+ 메모리 → OOM 위험 | ~64KB chunk |
| GS3D 시작 | 전체 받고 끝나야 | 첫 chunk부터 |
| 라이브러리/PLY origin | file:// (이상함) | http://localhost (표준) |

### 보너스: shelf로 가면서 동시에 해결된 것

- **importmap 상대 경로**: `./lib/three.module.min.js` 가 `http://localhost/lib/three.module.min.js`로 자연스럽게 풀림 (file:// 시절 일부 안드로이드에서 해석 실패).
- **fetch / XHR / Web Worker** 다 일반 웹과 동일하게 동작.
- **Chrome DevTools 원격 디버깅** (chrome://inspect)도 쓸 수 있음.

---

## 서버가 만들어 보내야 하는 파일 (현재 사용)

WebView 뷰어가 동작하려면 **딱 2개**만 필요합니다.

| 파일 | URL (서버 응답 필드) | 필수? | 용도 |
|---|---|---|---|
| `model.ply` | `model_url` 또는 `ply_url` | **필수** | Gaussian Splat 학습 결과 (PLY 표준). GS3D가 직접 파싱. |
| `cameras.json` | `cameras_url` | **옵션** | COLMAP 카메라 포즈 배열. 있으면 viewer가 첫 프레임 시점 재현. 없으면 bbox 자동 fit. |

### 사용 안 하게 된 (Unity 시절 잔재)

| 응답 필드 | 무엇 | 처리 |
|---|---|---|
| `chunk_url`, `color_url`, `other_url`, `pos_url`, `sh_url` | GS 모바일 번들 5개 `.bytes` | 클라이언트 무시 (Unity 전용) |
| `mobile_bins_url`, `mobile_bin_urls` | 위의 디렉토리/배열 표현 | 클라이언트 무시 |
| `viewer_files_url`, `viewer_file_urls`, `meta_url` | 다른 viewer 호환 포맷? | 클라이언트 무시 |
| `legacy_cameras_url` | 옛 cameras 별칭 | 클라이언트 무시 (`cameras_url` 우선) |

### 서버팀이 정리해도 되는 것

서버 응답에서 위 필드들 다 `null` 박혀 들어와도 됨. 다만 **PLY 생성을 빌드 파이프라인의 default 출력으로** 유지하는 게 핵심. 모바일 번들 생성 단계는 dropped 시 빌드 시간 줄어듦.

추후 큰 공간 모델 대비:
- **모바일용 splat 수 제한 옵션** (`cap_max=300000` 같은 거)
- 또는 **KSplat 압축 포맷** 추가 출력 (PLY의 절반 크기)

이건 데이터 사이즈가 한계에 닿을 때 도입.

---

## Unity 잔재 정리 업데이트 (TODO)

WebView + shelf 동작 안정화 확인됨 (2026-05-31). 아래 항목들 한 번에 정리 가능:

---

## 데이터 흐름 비교

### Unity 시절 (성공한 적 없음)

```
영상 촬영 (Flutter)
  → 서버 업로드 (Dio multipart)
  → COLMAP + gsplat
  → 응답에 mobile_bin_urls (5개 .bytes URL)
  → Flutter가 5개 GS 번들 + cameras.json 다운로드 → app_docs/gecko_scans/{scanId}/
  → 큐브 → Unity 풀스크린
  → GeckoManager가 StreamingAssets의 데모 .bytes를 외부 dir로 복사 (덮어쓰기)
  → SplatLoader가 외부 dir 데모 .bytes 읽음
  → 사용자가 찍은 모델 X, 데모만 표시
  → (해결 불가 — Unity 측 외부 경로 받기 코드 김은서 추가 필요)
```

### WebView (지금)

```
영상 촬영 (Flutter)
  → 서버 업로드 (Dio multipart)
  → COLMAP + gsplat
  → 응답에 model_url (PLY) + cameras_url
  → Flutter가 PLY 단일 파일 다운로드 → app_docs/gecko_scans/{scanId}/model.ply
  → viewer 화면 진입
  → Flutter가 model.ply 읽어서 base64 → data URL 만들고 JS로 전달
  → assets/web/viewer.html이 GaussianSplats3D로 파싱 + WebGL 렌더링
  → 사용자가 찍은 모델 표시 ✓
```

응답 분기 (`lib/features/processing/processing_provider.dart`):
1. `model_url` 있으면 → PLY 다운로드 (WebView용, 우선)
2. `chunk_url`/`color_url`/... 5개 있으면 → GS 번들 다운로드 (Unity 호환 폴백 — viewer 진입 시 reject 처리)
3. 둘 다 없으면 → completed로만 마킹

---

## 관련 파일

| 무엇 | 어디 |
|---|---|
| 이 문서 | `docs/UNITY_VS_WEBVIEW_KR.md` |
| WebView HTML | `assets/web/viewer.html` |
| GS3D 번들 | `assets/web/lib/gaussian-splats-3d.module.min.js` (~260KB) |
| Three.js 번들 | `assets/web/lib/three.module.min.js` (~650KB) |
| Viewer 화면 | `lib/features/viewer/viewer_screen.dart` |
| Viewer Provider | `lib/features/viewer/viewer_provider.dart` |
| 처리 분기 (PLY 우선) | `lib/features/processing/processing_provider.dart` |
| 모델 경로 | `lib/services/local_storage_service.dart` — `getModelPath()` |
| Unity 통합 가이드 (역사적 문서) | `docs/UNITY_INTEGRATION_KR.md` |
| Unity 백업들 | `android/unityLibrary.{backup_..., failed_..., old}/` |

## 관련 파일 추가/업데이트

| 무엇 | 어디 | 메모 |
|---|---|---|
| 로컬 HTTP 서버 | `lib/services/local_viewer_server.dart` | shelf 기반, PLY/cameras/viewer.html/lib 라우팅 |
| 네트워크 보안 설정 | `android/app/src/main/res/xml/network_security_config.xml` | localhost cleartext 허용 |
| AndroidManifest | `android/app/src/main/AndroidManifest.xml` | `android:networkSecurityConfig` 추가 |
| shelf 의존성 | `pubspec.yaml` | `shelf: ^1.4.1` |

## Unity 잔재 정리 (TODO)

WebView + shelf 동작 안정성 확인됨 (2026-05-31, 옛 PLY 정상 표시 + 자동 카메라 fit 동작). 아래 모두 제거 가능:

- `pubspec.yaml`: `flutter_unity_widget_2` 의존성
- `android/app/src/main/kotlin/com/gecko/scan/MainActivity.kt`: `gecko/unity` MethodChannel 핸들러
- `android/app/src/main/AndroidManifest.xml`: `<activity android:name="com.unity3d.player.UnityPlayerActivity">` 영구 선언
- `android/unityLibrary/` 및 모든 백업 폴더 (`unityLibrary.backup_*`, `unityLibrary.failed_*`, `unityLibrary.old`)
- `lib/features/home/home_screen.dart:43` 큐브 아이콘 (Unity 진입점)
- `lib/core/constants/feature_flags.dart`: `unityViewerEnabled` 플래그
- `docs/UNITY_INTEGRATION_KR.md` (히스토리 보존하려면 그대로 둬도 OK)

처리 흐름의 GS 번들 폴백도 정리 가능:
- `lib/features/processing/processing_provider.dart` `_downloadGsBundle` 함수
- `lib/repositories/scan_repository.dart` `downloadGsBundle`
- `lib/services/local_storage_service.dart` `gsBundleFileNames`, `hasGsBundle`, `getGsFilePath`, `getGsBundleDirPath`
- `lib/models/processing_status.dart`의 `chunkUrl/colorUrl/.../shUrl/hasGsBundle`
