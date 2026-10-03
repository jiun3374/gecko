# gs_docker

영상/사진 → COLMAP(GPU) → gsplat 학습 → PLY(앱용 가벼운 버전 + 전체 버전)를 만드는 서버.

```
Flutter ──업로드──▶ API (api/main.py, WSL에서 실행)
                     │  job 폴더 생성 + GPU 큐에 등록 (한 번에 1개씩)
                     ▼
            docker run gs-pipeline:4  python -m pipeline /workspace/job
                     │
   preprocess ─▶ sfm ─▶ train ─▶ export ─▶ quality      (status.json / report.json 갱신)
   프레임 추출    COLMAP   gsplat   PLY(앱용/전체),  시점별 품질
                                     cameras.json     (view_quality.json)
                  (추출·매칭 GPU, 위치 계산 GLOMAP → 실패 시 COLMAP)
```

## 폴더

| 경로 | 내용 |
|---|---|
| `api/` | FastAPI 서버(`main.py`), GPU 작업 큐(`worker.py`) |
| `pipeline/` | 컨테이너 안에서 도는 파이프라인. 실행 시 마운트되므로 **수정해도 이미지 재빌드 불필요** |
| `pipeline/trainers/` | 학습기 레지스트리 (지금은 gsplat) |
| `docker/Dockerfile` | FFmpeg + COLMAP(CUDA 빌드) + gsplat 단일 이미지 |
| `scripts/` | `build_image.sh`, `run_api.sh`, `run_job.sh`, `score_views.sh`(옛 작업 시점별 품질 계산) |
| `jobs/<job_id>/` | 작업별 입력/중간물/결과 (`result/` 가 최종 결과) |
| `sample/` | 테스트용 영상/데이터 |

## 실행 (WSL)

```bash
bash scripts/build_image.sh   # 처음 1회 (30~60분)
bash scripts/run_api.sh       # http://0.0.0.0:8000
```

GPU가 RTX 40xx가 아니면 `CUDA_ARCH=8.6 bash scripts/build_image.sh` 처럼 아키텍처를 지정한다.

> **성능 팁**: 지금 프로젝트가 `/mnt/c/...`(윈도우 디스크)에 있으면 WSL↔Windows 파일 I/O가 매우 느리다.
> `~/gs_docker` 처럼 WSL 리눅스 디스크로 옮기면 COLMAP/학습의 이미지 읽기가 크게 빨라진다.

## 테스트 화면 `/ui`

`http://localhost:8000/ui` (또는 도메인 `/ui`). 사진 폴더를 끌어다 놓고 품질(빠르게/기본/고품질)을 골라 올린다.
작업 목록에서 진행률, 리포트, 로그, 3D 보기(앱과 같은 뷰어), PLY 받기, 취소를 한 화면에서 볼 수 있다.
`GS_UI_LOCAL_ONLY=1` 로 API를 띄우면 `/ui` 는 서버 PC에서만 열린다.

## API (`/docs`)

기존 Flutter 앱과 같은 엔드포인트/필드를 유지한다. 옛 Unity 호환 주소는 동작하지만 `/docs` 목록에서는 숨겼다.

| 요청 | 설명 |
|---|---|
| `POST /jobs` | 영상 1개 (`file`) |
| `POST /jobs/images` | 사진 여러 장 (`files`), jpg/png/heic/webp |
| `GET /jobs` | 작업 목록 (최근 순) |
| `GET /jobs/{id}` | 상태 + 결과 URL (+ `queue_position`, `warnings`, `report_url`, 학습 중 `preview`) |
| `GET /jobs/{id}/preview?step=N` | 학습 중 단계별 미리보기 PLY (앱용 형식, 최대 20만 개). step 생략 = 최신 → [docs/FLUTTER_VIEWER.md](docs/FLUTTER_VIEWER.md) 4장 |
| `GET /jobs/{id}/report` | 품질 진단 (아래 참고) |
| `GET /jobs/{id}/log?tail=200` | 로그 (tail 생략 시 전체) |
| `POST /jobs/{id}/cancel` | 대기/처리 중인 작업 취소 → `status: cancelled` |
| `GET /jobs/{id}/model` | 앱용 PLY (SH 제외, 약 1/4 크기). `?full=true` 면 SH 포함 전체 PLY |
| `GET /jobs/{id}/cameras` | 촬영 카메라 위치/방향/초점거리 |
| `GET /jobs/{id}/views` | 앱 뷰어용 시작 시점, 좋은 시점 경로(`path`), 둘러보기 범위(`look`), 시점별 품질 → [docs/FLUTTER_VIEWER.md](docs/FLUTTER_VIEWER.md) |
| (숨김) `/jobs/{id}/result/ply`, `/mobile/*`, `/viewer-files/*` | 옛 Unity 호환. 새 작업은 `*.bytes` 를 만들지 않아 404 (옛 작업만 동작) |

폼 파라미터 (생략하면 기본값):

| 이름 | 기본 | 설명 |
|---|---|---|
| `fps` | 5 | 영상만. 초당 프레임 (최대 400장으로 자동 조절) |
| `iterations` | 15000 | 학습 반복 수 |
| `evaluate` | false | 8장 중 1장을 빼고 PSNR 채점 (테스트용) |
| `strategy` | mcmc | `mcmc` / `default` |
| `cap_max` | 800000 | mcmc 가우시안 최대 개수 |
| `clean` | true | 잡티 정리 (죽은 점/가시/안 보이는 곳) |
| `exposure_fix` | false | 밝기 보정 (bilateral grid) |
| `depth_loss` | false | 깊이 보조 학습 |
| `fast_matching` | false | 사진 150장+ 에서 vocab tree 매칭 |
| `align` | true | PLY 표준 정렬 (+Y 위, 정면 -Z). 완료된 작업도 `/ui` 의 정렬 적용/해제 버튼으로 바꿀 수 있다 |
| `preview` | true | 학습 중 단계별 미리보기 (전체 학습의 2·5·10·20·35·50·75% 지점, 7번). 학습 시간 1분 이내 증가 |
| `trainer` | gsplat | 기존 앱 호환용 (gsplat 만 지원) |

`iterations` 가이드 (RTX 4070 Ti, 1600px 기준 대략):
`3000` 미리보기 · `7000` 빠름 · `15000` 기본(표준) · `30000` 최고 품질

## PLY 정렬 / 시점별 품질

- **정렬**: 학습기(gsplat)가 좌표를 PCA 로 정규화해서 PLY 의 위쪽 축이 작업마다 다르다 (+Z, -X, +Y ...).
  `align=true` 면 PLY·cameras.json 을 +Y 위로 돌려 저장하고 `result/orientation.json` 을 남긴다 (`/views` 의 `coordinate_version` 2).
  위쪽은 촬영 카메라 방향으로 추정하므로 **사진이 옆으로 누운 채(EXIF 없이) 올라오면 결과도 누운다** (리포트에 경고).
  완료된 작업은 `/ui` 또는 `POST /jobs/{id}/orientation?align=true|false` 로 재학습 없이 바꾼다 (API 환경에 numpy, plyfile 필요 → `run_api.sh` 가 설치).
- **시점별 품질**: 학습 후 촬영 위치마다 결과를 그려 원본과 비교(PSNR)한다 → `result/view_quality.json`.
  `/views` 는 중앙값보다 2.5dB 낮거나 흐린 시점을 `path` 에서 빼고 시작 시점을 고른다. 옛 작업은 `bash scripts/score_views.sh all`.
- 확인: `/ui` → 3D 보기. 경로 보기(좋은 시점 따라 이동 + 제자리 둘러보기) / 자유 보기, 정렬 적용·해제, 위쪽 기본값 비교.
- **좌표는 학습 전에 정한다** (`pipeline/frame.py`): 중심 = COLMAP 3D 점의 중앙값, 회전 = 카메라 방향으로 추정.
  `cameras.json`·`orientation.json` 을 학습 시작 때 미리 써 두므로 학습 중에도 `/views` 가 응답하고,
  학습 중 미리보기(`pipeline/preview.py`)와 최종 PLY 가 같은 좌표가 된다.
- 확인: `/ui` → 처리 중인 작업의 **학습 중 미리보기** (첫 미리보기 후 나타남). 단계가 바뀔 때마다 같은 시점에서 장면만 바뀐다.

## 결과 품질 진단

`GET /jobs/{id}/report` 의 핵심 값:

| 항목 | 의미 | 나쁘면 |
|---|---|---|
| `input.blurry_count` | 흐린 이미지 수 | 천천히 움직이고 밝게 촬영 |
| `sfm.registered_ratio` | 카메라 위치 계산 성공률 | 0.8 미만이면 사진끼리 겹침 부족 |
| `sfm.models_found` | 장면 조각 수 | 2 이상이면 중간에 끊긴 구간 있음 |
| `sfm.mean_reprojection_error_px` | 포즈 오차 | 1.5px 초과면 흔들림/움직이는 물체 |
| `train.val.psnr` | (evaluate=true) 처음 보는 시점 재현도 | 25 미만이면 데이터 문제 가능성 큼 |

판단 요령: SfM 지표가 좋은데 결과가 흐리면 **세팅** 문제(iterations↑), SfM 경고가 뜨면 **촬영** 문제.

### 촬영 가이드

- 방 가운데서 제자리 회전하지 말고, **벽을 따라 걸으며** 방 안쪽을 향해 촬영 (시차가 있어야 3D가 나온다)
- 인접 프레임끼리 60~80% 겹치게, 천천히. 영상은 1~2분, 사진은 80~200장
- 같은 곳을 높이를 바꿔 2바퀴(눈높이 / 허리높이) 돌면 품질이 크게 오른다
- 노출/초점 고정(AE/AF lock)을 권장. 유리·거울·조명 자체는 3DGS가 원래 약한 대상

## 학습기 추가

`pipeline/trainers/<name>.py` 에 `train(ctx) -> TrainResult` 를 구현하고
`pipeline/trainers/__init__.py` 의 `TRAINERS` 와 `pipeline/layout.py` 의 `SUPPORTED_TRAINERS` 에 등록한다.
반환하는 카메라는 PLY와 **같은 좌표계**여야 한다. 필요한 패키지는 `docker/Dockerfile` 에 추가.
