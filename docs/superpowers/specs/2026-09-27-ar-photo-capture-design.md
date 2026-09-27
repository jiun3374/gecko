# 설계 문서 — ARCore 기반 사진 자동 촬영

- **작성일**: 2026-09-27
- **작성**: 천지운 (Claude Code와 설계 논의)
- **배경**: 2026-09-23 회의에서 서버 재구축 + Unity Ground Truth 평가를 결정. Flutter팀(천지운, 이정민)은 "사진을 찍어 서버로 올리는 것"을 담당. 영상보다 사진 위주로 촬영하기로 함.
- **범위**: Android 구현. iOS는 채널 계약만 정의하고 구현은 나중.

---

## 1. 목표와 문제

현재 사진 자동 셔터는 자이로 누적 회전 15°마다 찍는다. 제자리에서 돌면 찍히고 걸어가면 안 찍히는 구조라, 포토그래메트리에 필요한 시점 간 이동(baseline)이 생기지 않는다. 흐림·밝기 검사도 없다. 또한 프로젝트 화면에는 사진 촬영 진입점이 없다.

Polycam, Luma, RealityScan, Apple Object Capture 등은 공통적으로 **카메라 6자유도 포즈의 이동·회전량으로 셔터를 끊고, 화질 게이트와 커버리지 피드백을 얹는다.** 이 방식을 ARCore로 구현한다.

**목표**
1. ARCore 포즈 기반 자동 셔터로 사진을 촬영한다.
2. 사진마다 포즈·intrinsics를 기록해 `poses.json`으로 서버에 함께 보낸다. 실사 촬영 경로를 Unity 가상 카메라에 재사용할 수 있게 한다.
3. 대용량 사진 세트를 나눠 올리고, 끊기면 이어 올린다(새 서버 계약).
4. 초보 사용자도 좋은 데이터를 찍도록 촬영 중 피드백을 준다.

**비목표(이번에 안 함)**: iOS 구현, AR 3D 오버레이 마커, 서버 포인트 클라우드 피드백, 풀 해상도 스틸(SharedCamera).

---

## 2. 결정 사항

| 항목 | 결정 | 이유 |
|---|---|---|
| 사진 해상도 | ARCore CPU 이미지를 그대로 JPEG 저장 (지원 최대, 보통 1920x1080) | 포즈와 이미지가 같은 프레임이라 정합이 정확. 구현 단순. gsplat은 어차피 다운샘플 |
| 화면 구조 | Flutter UI 유지 + ARCore 프리뷰만 PlatformView로 삽입 | 기존 디자인 시스템 유지, iOS에서 UI 재사용 |
| 셔터 판정 위치 | Dart (`ShotTrigger`, 순수 로직) | Android/iOS 동일 기준, 단위 테스트 가능 |
| 포즈 전송 | 스캔당 `poses.json` 1개, optional | 서버가 아직 안 써도 무해 |
| ARCore 미지원 | 사진 촬영 차단 + 안내 + 영상 촬영으로 유도 | 사진 경로 하나만 유지 |
| 가이드 UI | 피드백 배너 + 장수 + 위에서 본 궤적 미니맵 (전부 Flutter) | iOS 재사용, 구현 비용 낮음 |
| 렌더링 | ARCore SDK + 자체 배경 렌더러(GL). SceneView 등 3D 엔진 미사용 | 3D 오브젝트를 그리지 않으므로 Filament 불필요 |
| 영상 모드 | 기존 camera 플러그인 경로 유지 | 변경 범위 최소화 |
| 서버 전환 | 기능 플래그 `FeatureFlags.scanApiV2` | 서버 주소가 그대로(`https://api.9ecko.com`)라 URL로 구분 불가 |

---

## 3. 구조

```
Flutter (공통, iOS 재사용)                    Android 네이티브 (Kotlin)
┌─────────────────────────────┐              ┌──────────────────────────────┐
│ ArCaptureScreen             │  PlatformView│ ArCaptureView                │
│  ├ 프리뷰 자리 ─────────────┼─────────────▶│  GLSurfaceView + ARCore 세션 │
│  ├ 피드백 배너 / 장수        │ (Hybrid Comp)│  BackgroundRenderer          │
│  └ 궤적 미니맵              │              │                              │
│ ArCaptureProvider           │  EventChannel│                              │
│  ├ ShotTrigger (셔터 판정) ◀┼──────────────┤ 포즈 스트림 (약 10Hz)        │
│  └ capture() 호출 ──────────┼─────────────▶│ FrameGrabber                 │
│                             │ MethodChannel│  YUV→JPEG, 선명도, intrinsics│
└─────────────────────────────┘              └──────────────────────────────┘
        │ 사진 + 포즈
        ▼
 LocalStorage → UploadProvider → ScanRepository(poses.json 생성) → ApiService
```

라우트 `/capture/:scanId`는 세션의 `captureMode`가 `photo`면 `ArCaptureScreen`, `video`면 기존 `CaptureScreen`을 띄운다.

### 3.1 새 파일

| 위치 | 파일 | 역할 |
|---|---|---|
| Kotlin | `android/app/src/main/kotlin/com/gecko/scan/arcapture/ArCapturePlugin.kt` | PlatformView 팩토리 등록, MethodChannel·EventChannel 처리 |
| Kotlin | `.../arcapture/ArCaptureView.kt` | ARCore 세션 수명주기, GL 렌더 루프, 포즈 이벤트 송신, 촬영 요청 처리 |
| Kotlin | `.../arcapture/BackgroundRenderer.kt` | 카메라 외부 텍스처(OES)를 전체 화면 쿼드로 그림 |
| Kotlin | `.../arcapture/FrameGrabber.kt` | YUV_420_888 → JPEG, 선명도 점수(라플라시안 분산), 좌표 변환 |
| Dart | `lib/services/ar_capture/ar_capture_channel.dart` | 채널 래퍼 (타입 안전 API, 테스트용 교체 가능) |
| Dart | `lib/services/ar_capture/shot_trigger.dart` | 자동 셔터 판정 (순수 로직) |
| Dart | `lib/services/ar_capture/pose_math.dart` | 쿼터니언·거리·각도 계산, OpenGL→OpenCV 변환 |
| Dart | `lib/models/capture_pose.dart` | 포즈 + intrinsics + segment + 시각 |
| Dart | `lib/features/capture/ar_capture_provider.dart` | 촬영 상태 관리 |
| Dart | `lib/features/capture/ar_capture_screen.dart` | 촬영 화면 |
| Dart | `lib/features/capture/widgets/trajectory_minimap.dart` | 궤적 미니맵 |
| Dart | `lib/features/capture/widgets/capture_feedback_banner.dart` | 피드백 배너 |
| Dart | `lib/features/capture/ar_capture_intro_sheet.dart` | 사전 안내 체크리스트 |
| Dart | `lib/services/poses_exporter.dart` | `poses.json` 생성 |
| Dart | `lib/services/batch_uploader.dart` | 새 서버 계약: 배치 업로드·이어 올리기·재시도 |

### 3.2 바꾸는 파일

- `lib/models/photo.dart`: optional `pose`(CapturePose), `sharpness` 필드. 옛 JSON 호환.
- `lib/models/scan_session.dart`, `lib/features/home/home_provider.dart`: optional `uploadScanId`(새 계약의 서버 scan_id, 이어 올리기용)와 갱신 메서드.
- `lib/services/api_service.dart`: `createJobFromPhotos`에 optional `posesPath`. 새 계약 메서드(`createScan`, `uploadPhotoBatch`, `getScanInfo`, `uploadPoses`, `startProcessing`, `getScanStatus`) 추가.
- `lib/core/constants/api_constants.dart`: 새 계약 엔드포인트.
- `getProcessingStatus`: 플래그가 켜지면 `GET /scans/{id}/status`, 꺼지면 기존 `GET /jobs/{id}`. 처리 화면·이어붙이기 서비스는 저장소를 거치므로 수정 불필요.
- `lib/core/constants/feature_flags.dart`: `scanApiV2 = false`.
- `lib/repositories/scan_repository.dart`: 플래그에 따라 기존 `/jobs` 또는 `BatchUploader` 사용. 업로드 전 `poses.json` 생성.
- `lib/features/upload/upload_provider.dart`, `upload_screen.dart`: 장수 단위 진행률, 이어 올리기 배너.
- `lib/features/projects/project_stages_screen.dart`: 3D 스캔 시트 맨 위에 "사진 촬영".
- `lib/app.dart`: `/capture/:scanId`에서 모드별 화면 분기.
- `lib/features/capture/capture_provider.dart`: 사진 모드·자이로 자동 셔터 제거(영상 전용).
- `android/app/build.gradle.kts`: `com.google.ar:core:1.56.0`.
- `android/app/src/main/AndroidManifest.xml`: `<meta-data android:name="com.google.ar.core" android:value="optional"/>`. `uses-feature`는 넣지 않음(AR Optional).
- `android/app/src/main/kotlin/com/gecko/scan/MainActivity.kt`: 플러그인 등록.
- `pubspec.yaml`: `wakelock_plus`.

---

## 4. 계약

### 4.1 네이티브 ↔ Flutter 채널 (iOS도 동일 계약)

PlatformView viewType: `gecko/ar_capture_view`

MethodChannel `gecko/ar_capture`:

| 메서드 | 인자 | 반환 |
|---|---|---|
| `checkAvailability` | 없음 | `"supported"` \| `"needsInstall"` \| `"unsupported"` |
| `requestInstall` | 없음 | `"installed"` \| `"requested"` \| `"failed"` |
| `capture` | `{path: String}` | `{path, width, height, fx, fy, cx, cy, position:[3], rotation:[4 xyzw], sharpness, timestampNs, segment}` 또는 에러 `NOT_TRACKING` / `NO_IMAGE` / `WRITE_FAILED` / `BUSY` / `NO_VIEW` |

ARCore 세션의 pause/resume은 네이티브 뷰가 액티비티 수명주기(`DefaultLifecycleObserver`)를 직접 관찰해 처리한다. Dart에서 부를 메서드는 없다. 세션 시작 실패는 이벤트 `{type: "error", code, message}`로 올린다.

EventChannel `gecko/ar_capture/events` (약 10Hz):

```json
{ "type": "pose", "tracking": "tracking|paused|stopped",
  "failureReason": "none|badState|insufficientLight|excessiveMotion|insufficientFeatures|cameraUnavailable",
  "position": [x, y, z], "rotation": [qx, qy, qz, qw],
  "lightIntensity": 0.0~1.0 또는 null, "timestampNs": 0, "segment": 0 }
```

- 이벤트의 포즈는 ARCore 원본(OpenGL, `Camera.getPose()`, CPU 이미지 방향 기준)이다.
- `segment`는 ARCore 세션이 pause→resume될 때마다 1씩 증가한다. 복귀 후 월드 원점이 바뀔 수 있기 때문이다.

### 4.2 poses.json

```json
{
  "version": 1,
  "source": "arcore",
  "convention": "opencv_c2w",
  "units": "meters",
  "frames": [
    {
      "id": 0, "file_name": "photo_001.jpg",
      "width": 1920, "height": 1080,
      "position": [x, y, z],
      "rotation": [[r00, r01, r02], [r10, r11, r12], [r20, r21, r22]],
      "fx": 1450.2, "fy": 1450.2, "cx": 960.0, "cy": 540.0,
      "segment": 0,
      "timestamp_ns": 123456789
    }
  ]
}
```

- 각 frame 항목은 서버의 `cameras.json` 항목과 같은 키를 쓴다. `segment`, `timestamp_ns`만 추가.
- `rotation`은 camera-to-world 회전행렬, 좌표계는 OpenCV(+X 오른쪽, +Y 아래, +Z 전방). 변환: `R_cv = R_gl · diag(1, −1, −1)`, `position`은 그대로.
- 사진은 센서 원래 방향(가로)으로 저장한다. intrinsics도 그 기준이다. 회전 보정 금지.
- 단위는 미터(ARCore는 실제 스케일).

### 4.3 서버 업로드 계약 (서버팀 제안안, `scanApiV2`)

```
POST /scans                      → { "scan_id": "..." }
POST /scans/{id}/photos          multipart 'files' (배치 기본 20장). 같은 파일명은 덮어쓰기(멱등)
GET  /scans/{id}                 → { "received": ["photo_001.jpg", ...], "status": "..." }
POST /scans/{id}/poses           multipart 'file' (poses.json). 선택
POST /scans/{id}/process         JSON { "iterations": 15000 } → { "job_id" 또는 "scan_id" }
GET  /scans/{id}/status          → { status, progress, stage, model_url, cameras_url, error_message }
```

- `stage` 값: `queued`, `feature_extraction`, `pose_estimation`, `training`, `exporting`.
- 플래그가 꺼져 있으면 기존 `POST /jobs`(multipart `files` + `trainer` + `iterations`)에 `poses` 파일 필드를 optional로 추가해 보낸다.

---

## 5. 자동 셔터 규칙 (`ShotTrigger`)

모든 값은 상수로 두고 실기기 테스트로 조정한다.

| 구분 | 조건 | 초기값 |
|---|---|---|
| 트리거 | 직전 샷 대비 이동 거리 **또는** 회전 각도 | 0.25m 또는 12° |
| 게이트 | 트래킹 상태 `tracking` | 필수 |
| 게이트 | 선속도 / 각속도 (최근 이벤트 간 차분) | ≤ 0.6m/s / ≤ 45°/s |
| 게이트 | 최소 촬영 간격 | 0.4초 |
| 게이트 | 밝기 추정값 | ≥ 0.15 (null이면 통과) |
| 사후 검사 | 선명도 점수 미달이면 파일 삭제, 샷으로 치지 않음 | 초기 60 (조정) |
| 제자리 회전 | 마지막 샷 이후 누적 회전 ≥ 60° 이면서 이동 < 0.15m | 촬영 중지 + 경고 |
| 한 바퀴 | 누적 이동 ≥ 3m 후 시작점 0.5m 이내 복귀 | 안내 1회 |
| 장수 | 완료 활성 / 권장 / 최대 | 30 / 80 / 200 |

첫 샷은 트래킹 확보 직후 게이트만 통과하면 찍는다. 수동 셔터 버튼은 트리거 조건을 무시하고 게이트만 적용한다.

**피드백 우선순위(한 번에 하나)**: 트래킹 끊김 > 너무 어두움 > 너무 빠름 > 제자리 회전 > 흐림(직전 샷 탈락) > 정상.

---

## 6. UX

**흐름**: 사전 안내(처음 1회, 다시 보지 않기) → 공간 인식(트래킹 확보까지 안내 애니메이션) → 촬영 → 검토(기존 업로드 화면 확장) → 업로드 → 처리.

**촬영 화면**

```
┌──────────────────────────────┐
│ ✕           47장 / 권장 80   │  진행 바
│ ┌──────────────────────────┐ │
│ │  좋아요, 계속 걸어 주세요  │ │  피드백 배너
│ └──────────────────────────┘ │
│        ARCore 프리뷰          │
│                     ┌──────┐ │
│                     │ ·  · │ │  궤적 미니맵 (위에서 본 XZ 평면)
│                     │·  ▲ ·│ │  점=샷, ▲=현재 위치·방향, ◎=시작점
│                     └──────┘ │
│   [일시정지]  (●)   [완료]    │  가운데=수동 셔터
└──────────────────────────────┘
```

- 촬영 시 짧은 진동 + 가장자리 옅은 플래시 + 카운터 증가. 소리 없음.
- 일시정지: 자동 셔터만 멈춤, 트래킹 유지.
- 나가기: GeckoDialog로 "지금까지 찍은 N장은 저장됩니다. 나중에 이어서 찍을 수 있어요" 확인.
- 촬영·업로드 중 화면 꺼짐 방지(`wakelock_plus`), 촬영 화면 세로 고정.
- 기존 사진이 있는 세션으로 다시 들어오면 이어 찍는다. 파일 번호는 기존 최대 번호 다음부터, segment는 기존 최대 segment + 1부터 시작한다(새 ARCore 세션은 월드 원점이 다르기 때문).
- 업로드 진행률은 "업로드 45/120장". 중단 시 "업로드가 중단됐어요. 이어서 올리기".
- 색·간격은 `GeckoColors`와 기존 디자인 토큰만 사용한다.

---

## 7. 에러 처리

| 상황 | 동작 |
|---|---|
| ARCore 미지원 | "이 기기는 3D 사진 촬영을 지원하지 않아요" + 영상 촬영으로 가기 버튼 |
| ARCore 미설치·구버전 | `requestInstall` → 복귀 시 재확인 |
| 카메라 권한 거부 | 이유 설명 + 설정 앱 이동 |
| 트래킹 끊김 | 자동 셔터 정지 + 배너. 10초 초과 시 "마지막으로 찍은 곳 쪽으로 천천히 돌아가 보세요" |
| 백그라운드 복귀 | 세션 resume, segment 증가, "이어 찍기 전 잠깐 주변을 비춰 주세요" |
| 프레임 저장 실패 | 조용히 다음 기회 재시도. 연속 5회 실패 시 메시지 |
| 저장 공간 부족 (`WRITE_FAILED`) | 촬영 중지 + 안내 |
| 배치 업로드 실패 (네트워크, 5xx) | 해당 배치만 지수 백오프(1s, 2s, 4s)로 최대 3회 |
| 413 | 배치 크기 절반으로 줄여 재시도 (최소 1장) |
| 4xx | 서버 응답 본문을 에러 메시지에 포함 |

---

## 8. 테스트

- **단위(Dart)**: `ShotTrigger`(트리거, 각 게이트, 제자리 회전, 한 바퀴), `pose_math`(쿼터니언→행렬, 각도 차, GL→CV), `PosesExporter`(JSON 모양), `BatchUploader`(배치 분할, 이어 올리기, 재시도, 413 축소 — 가짜 API), `Photo` 옛 JSON 호환.
- **위젯**: 가짜 채널을 주입한 `ArCaptureScreen` — 배너 우선순위, 완료 버튼 활성 조건, 나가기 확인.
- **실기기 체크리스트(SM-S906N)**: 트래킹 확보 시간, 저장 해상도·intrinsics 상식 검사(fx가 폭의 0.6~1.0배), 줄자로 1m 걷고 포즈 이동량 비교(±5cm), JPEG 방향, 백그라운드 복귀, 실제 서버 업로드.
- Kotlin 네이티브 코드는 자동 테스트 없이 실기기 체크리스트로 검증한다(에뮬레이터 ARCore 지원 제한).
- 완료 기준: `flutter analyze` 클린, `flutter test` 전부 통과, `flutter build apk --release --no-tree-shake-icons` 성공.
