# 앱 3D 뷰어 적용 가이드 (three.js + GaussianSplats3D)

앱 뷰어(InAppWebView 안의 viewer.html)가 **처음부터 똑바로, 가장 잘 찍힌 각도에서 열리고,
촬영 범위 밖으로 못 나가게** 하기 위한 서버 API와 적용 방법.

서버에서 같은 구성으로 확인할 수 있다: `/ui` → 완료된 작업의 **3D 보기** (`/ui/viewer?job=<job_id>`).
전체 코드는 [`api/static/viewer.html`](../api/static/viewer.html) 참고.

## 0. 추가된 값 (2026-09-29)

| 필드 | 내용 |
|---|---|
| `coordinate_version` | `2` = PLY 가 표준 정렬됨 (+Y 위, 시작 시점이 -Z 방향). 이때 `cameraUp` 은 `[0,1,0]` 이라 기본값으로 열어도 똑바로 선다. `1` = 학습기 좌표 그대로 |
| `path` | 촬영 순서대로 이어지는 **좋은 시점** 목록 (품질 낮은 시점 제외). 각 항목 `name, position, lookAt, psnr, score(0~1), good, holdout` |
| `path_start_index` | `path` 안에서 `start` 의 위치 |
| `look` | `path` 의 한 시점에서 제자리로 둘러볼 수 있는 범위 `yaw_deg`, `pitch_deg` 와 확대 시야각 `min_fov_deg ~ max_fov_deg` |
| `quality` | 시점별 품질 점수가 있는지(`available`), PSNR 중앙값, 좋은 시점 수 |
| `captures` | 모든 촬영 시점 + 품질 (확인용) |

`orbit`, `views` 는 그대로 있다. 서버 확인용 뷰어 `/ui/viewer?job=<id>` 의 "경로 보기"가 `path` + `look` 을 쓰는 예시다.

## 1. 서버 API

`GET /jobs/{job_id}/views` (작업 완료 후. `GET /jobs/{id}` 응답의 `views_url` 에도 들어 있음)

```json
{
  "model_url": "/jobs/job_xxx/model",
  "cameraUp": [-0.19, -0.02, 0.98],
  "start":  { "name": "00079", "position": [1.5, -0.34, 0.40], "lookAt": [0.01, -0.43, 0.04], "fov": 32.8 },
  "fov":    { "vertical_deg": 32.8, "horizontal_deg": 55.2, "photo_aspect": 1.78 },
  "orbit":  { "target": [..], "minDistance": 0.74, "maxDistance": 2.27,
              "minPolarAngle": 1.33, "maxPolarAngle": 1.71,
              "minAzimuthAngle": 0.68, "maxAzimuthAngle": 2.13 },
  "views":  [ { "name": "00001", "position": [..], "lookAt": [..] }, ... ]
}
```

- 좌표는 `/jobs/{id}/model` PLY 와 같다. GaussianSplats3D 는 PLY 좌표를 그대로 쓰므로 **변환 불필요**.
- 각도는 라디안. `minAzimuthAngle`/`maxAzimuthAngle` 이 `null` 이면 좌우 제한 없음(한 바퀴 촬영).
- 기존 작업에도 바로 동작한다 (재처리 불필요).

## 2. viewer.html 에 넣을 코드

```js
const V = await (await fetch(`${BASE}/jobs/${jobId}/views`)).json();

const viewer = new GaussianSplats3D.Viewer({
  cameraUp: V.cameraUp,                    // ← "축 반전" 대신 이 값
  initialCameraPosition: V.start.position,
  initialCameraLookAt: V.start.lookAt,
  sharedMemoryForWorkers: false,
});
viewer.checkForFocalPointChange = () => {}; // ← 클릭하면 회전 중심이 옮겨지는 기본 동작 끄기 (필수)

await viewer.addSplatScene(`${BASE}${V.model_url}`, {
  format: GaussianSplats3D.SceneFormat.Ply, // 주소에 .ply 확장자가 없으므로 지정
  splatAlphaRemovalThreshold: 5,
});
viewer.start();

// 사진과 같은 시야각 + 촬영 범위 제한
viewer.camera.fov = V.start.fov;
viewer.camera.updateProjectionMatrix();
const c = viewer.controls, o = V.orbit;
c.enablePan = false;                       // 이동(pan)은 회전 중심을 밖으로 끌고 나감
c.minDistance = o.minDistance;  c.maxDistance = o.maxDistance;
c.minPolarAngle = o.minPolarAngle;  c.maxPolarAngle = o.maxPolarAngle;
if (o.minAzimuthAngle != null) { c.minAzimuthAngle = o.minAzimuthAngle; c.maxAzimuthAngle = o.maxAzimuthAngle; }
c.update();
```

"다음 시점" 버튼: `V.views[i]` 의 `position` 으로 카메라를, `lookAt` 으로 `controls.target` 을 옮긴다
(부드러운 이동은 `viewer.html` 의 `goTo()` 참고. 이동 중에는 제한을 잠시 풀었다가 도착 후 다시 적용).

## 3. 꼭 확인할 것

1. **축 반전(X/Y/Z) 버튼은 끄거나 없앤다.** `cameraUp` 과 같이 쓰면 오히려 뒤집힌다.
2. **촬영 사진을 똑바로 보내야 한다.** 지금 앱이 올리는 사진은 1920×1080 가로에 내용은 90° 누워 있고
   EXIF 회전 정보도 없다. 서버는 누워 있다는 걸 알 수 없어서 모델도 누운 채 만들어지고 `cameraUp` 도 옆을 향한다.
   → 사진을 저장할 때 회전을 반영(픽셀을 실제로 돌리거나 EXIF orientation 유지)해서 보내면 해결된다.
   영상 업로드는 문제없다.
3. **three.js 버전**: GaussianSplats3D 0.2.3 이상은 three r160+ 가 필요하다. 앱이 r157 이면 0.2.2 이하일 것이다.
   위 옵션(`cameraUp`, `initialCameraPosition`, `initialCameraLookAt`, `controls`, `checkForFocalPointChange`)은
   옛 버전에도 있다. 서버 테스트 페이지는 three 0.160 + GaussianSplats3D 0.4.7 을 쓴다.
4. **세로 화면**: `fov` 는 사진(가로)의 세로 시야각이라, 폰 세로 화면에서는 좌우가 잘려 보이지만 확대/왜곡은 없다.
   좌우를 더 보이게 하려면 `camera.fov` 를 조금 키운다 (60° 이상은 왜곡이 커짐).

## 4. 학습 중 미리보기 (2026-10-03)

학습하는 동안 3D 결과가 단계별로 갱신된다. 전체 학습의 2·5·10·20·35·50·75% 지점에서 1번씩 (7번), 끝나면 최종본.
프리셋(iterations)이 달라도 비율이 같아서 항상 7번이고, 학습이 길수록 간격만 길어진다.
업로드 때 `preview=false` 를 보내면 만들지 않는다 (기본 true).

`GET /jobs/{id}` 응답에 `preview` 가 추가된다. 학습이 시작되고 첫 미리보기가 나오기 전(전처리·COLMAP 동안)은 `null`.

```json
"preview": {
  "step": 1500, "total": 15000,   // 지금 미리보기의 학습 step / 전체
  "index": 2,                     // 몇 번째 미리보기인지 (1부터)
  "splat_count": 200000,
  "url": "/jobs/job_xxx/preview?step=1500",
  "views_url": "/jobs/job_xxx/views",
  "steps": [                      // 지금까지 나온 모든 단계 (완료 후에도 남는다)
    { "step": 100, "splat_count": 41940, "url": "/jobs/job_xxx/preview?step=100" },
    { "step": 250, "splat_count": 65058, "url": "/jobs/job_xxx/preview?step=250" }
  ]
}
```

`steps` 로 단계 선택 메뉴를 만들 수 있다 (1단계 ~ 7단계 + 최종 결과 `/model`). 학습 중이든 완료 후든 같은 시점에서 비교된다.

- 미리보기 PLY 는 `/model` 과 같은 형식(SH 제외)이고 가우시안은 최대 20만 개 (파일 최대 약 11MB).
- **좌표가 최종 결과와 같다.** `/views` 가 학습 중에도 응답하므로 시작 시점·`cameraUp` 을 그대로 쓴다.
- 잡티 정리 전이라 최종본보다 지저분해 보일 수 있다.

앱 흐름:

```js
// 1. 지금처럼 몇 초마다 상태 확인 (진행률)
let J = await (await fetch(`${BASE}/jobs/${jobId}`)).json();

// 2. preview 가 처음 나오면: /views 로 뷰어를 만들고 미리보기를 연다 (2장 코드와 같고 PLY 주소만 다름)
const V = await (await fetch(`${BASE}${J.preview.views_url}`)).json();
const viewer = new GaussianSplats3D.Viewer({ cameraUp: V.cameraUp,
  initialCameraPosition: V.start.position, initialCameraLookAt: V.start.lookAt, sharedMemoryForWorkers: false });
await viewer.addSplatScene(`${BASE}${J.preview.url}`, { format: GaussianSplats3D.SceneFormat.Ply, splatAlphaRemovalThreshold: 5 });
viewer.start();
let shown = J.preview.step;

// 3. preview.step 이 바뀌면 장면만 바꾼다 (카메라는 그대로 -> 같은 자리에서 점점 선명해진다)
//    주의: GaussianSplats3D 는 장면을 불러오거나 지우는 중에 add/remove 를 또 부르면 에러를 던진다.
//    한 번에 하나씩만 바꾸고, 새 장면을 먼저 올린 뒤 옛 장면을 지우면 깜빡임이 없다.
if (J.preview.step !== shown && !viewer.isLoadingOrUnloading()) {
  shown = J.preview.step;
  const old = viewer.getSceneCount();
  await viewer.addSplatScene(`${BASE}${J.preview.url}`, { format: GaussianSplats3D.SceneFormat.Ply, splatAlphaRemovalThreshold: 5, showLoadingUI: false });
  while (viewer.isLoadingOrUnloading()) await new Promise(r => setTimeout(r, 100));
  await viewer.removeSplatScenes([...Array(old).keys()], false);
}
// 전체 구현(단계 선택, 재시도 포함)은 api/static/viewer.html 의 show() 참고

// 4. status 가 completed 가 되면: /views 를 다시 받고(좋은 시점 목록이 품질 점수로 갱신됨) /model 로 바꾼다
```

서버에서 같은 흐름을 확인할 수 있다: `/ui` → 처리 중인 작업의 **학습 중 미리보기** 버튼.
