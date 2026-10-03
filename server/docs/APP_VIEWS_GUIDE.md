# 3D 뷰어: 좋은 시점으로 시작·이동하기 (앱 적용 가이드)

**목표**: 서버가 골라 준 **잘 나온 사진 위치**에서 시작하고, 그 위치들로만 이동하게 한다.
**서버**: 준비 완료 — `GET /jobs/{id}/views`
**원칙**: `views.json` 은 `cameras.json` 과 **같은 폴더**에 저장한다. 없으면(옛 작업) 지금처럼 동작한다.

기준 코드: `jiun3374/gecko` `feature/platform-skeleton` (6fffb28). 앱을 직접 빌드해 보지는 않았다.

---

## 1. 받기 — `lib/repositories/scan_repository.dart`

`downloadCameras()` 에서 cameras 를 받은 뒤 views 도 옆에 저장한다.
처리 화면·이어받기(resume)가 모두 이 함수를 쓰므로 한 곳만 고치면 된다.

```dart
import 'dart:io';  // 파일 맨 위에 추가

Future<String> downloadCameras(String camerasUrl, String scanId) async {
  final savePath = await _storage.getCamerasPath(scanId);
  await _api.downloadModel(modelUrl: camerasUrl, savePath: savePath);

  // 추가: 같은 폴더에 views.json (실패해도 무시)
  try {
    final viewsUrl = camerasUrl.replaceFirst(RegExp(r'/cameras$'), '/views');
    await _api.downloadModel(
        modelUrl: viewsUrl, savePath: '${File(savePath).parent.path}/views.json');
  } catch (_) {}
  return savePath;
}
```

## 2. 제공 — `lib/services/local_viewer_server.dart`

`_handle()` 의 `cameras.json` 처리 바로 아래에 추가.

```dart
if (p == 'views.json') {
  final path = camerasPath == null ? null : '${File(camerasPath!).parent.path}/views.json';
  return _serveFile(path, 'application/json; charset=utf-8');
}
```

## 3. 사용 — `assets/web/viewer.html`

**(1) 불러오기** — 맨 아래 자동 로드 부분

```js
let views = null;
try { const r = await fetch('/views.json'); if (r.ok) views = await r.json(); } catch (_) {}
window.viewsData = views;          // 없으면 null → 지금처럼 동작
window.loadModel('/model.ply', cameras);
```

**(2) 사진 이름 → 카메라 번호 표** — `loadModel()` 안, `frame = buildSceneFrame(...)` 바로 아래

```js
window.nameToIndex = {};
cams.forEach((c, i) => { window.nameToIndex[c.img_name] = i; });
```

**(3) 시작 위치** — `goToStart()`

```js
// 변경 전: enterWalk(frame.cams[0].position, frame.cams[0].forward);
const v = window.viewsData;
const i = v ? (window.nameToIndex[v.start.name] ?? 0) : 0;
enterWalk(frame.cams[i].position, frame.cams[i].forward);
```

**(4) 이동 목록** — `getWaypoints()`

```js
const v = window.viewsData;
const list = v
  ? v.path.map((p) => window.nameToIndex[p.name]).filter((i) => i !== undefined)
  : frame.cams.map((_, i) => i);
return list.map((i) => ({ id: i, index: i, position: frame.cams[i].position, hasRotation: true }));
```

`moveToWaypointIndex()`, 좌표 정렬(`scene_math.js`)은 **고치지 않는다.**
사진 이름으로 번호만 찾아 쓰므로 좌표 변환이 필요 없다.

---

## 확인

- 완료된 작업을 열면 첫 화면이 **1번 사진이 아니라 서버가 고른 사진 위치**인지
- 다음/이전 이동 개수가 전체 사진 수보다 **적어졌는지** (좋은 사진만)
- 서버 `/ui` → 3D 보기 "경로 보기"와 시작 사진 이름이 같은지

## 나중에 (선택)

**기록에서 다시 열기**(`record_viewer_loader_screen.dart`)는 서버가 아니라 Firebase Storage 에서
`model.ply`·`cameras.json` 을 받는다. 여기서도 쓰려면 `cameras.json` 을 올리는 곳(`processing_screen.dart` →
`StorageRepository.uploadCameras`)과 같은 방식으로 `views.json` 도 올리고, 다시 열 때 같이 받으면 된다.
안 해도 이 경로는 지금처럼(1번 사진에서 시작, 전체 이동) 동작한다.

## 참고: `/views` 에서 쓰는 값

| 필드 | 뜻 |
|---|---|
| `start.name` | 시작할 사진 이름 (가장 잘 나온 곳) |
| `path[].name` | 이동할 사진 이름 목록 (촬영 순서, 품질 낮은 사진 제외) |
| `look.yaw_deg` / `pitch_deg` | (선택) 한 자리에서 둘러봐도 괜찮은 각도 — 좌우 15°, 위아래 10° |
