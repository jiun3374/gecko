# gs_docker

영상/사진 → COLMAP(GPU) → gsplat 학습 → PLY + Unity 모바일 바이너리를 만드는 서버.

```
Flutter ──업로드──▶ API (api/main.py, WSL에서 실행)
                     │  job 폴더 생성 + GPU 큐에 등록 (한 번에 1개씩)
                     ▼
            docker run gs-pipeline:4  python -m pipeline /workspace/job
                     │
   preprocess ─▶ sfm ─▶ train ─▶ export        (status.json / report.json 갱신)
   프레임 추출    COLMAP   gsplat   중심정렬 PLY, cameras.json, *.bytes
                  (추출·매칭 GPU, 위치 계산 GLOMAP → 실패 시 COLMAP)
```

## 폴더

| 경로 | 내용 |
|---|---|
| `api/` | FastAPI 서버(`main.py`), GPU 작업 큐(`worker.py`) |
| `pipeline/` | 컨테이너 안에서 도는 파이프라인. 실행 시 마운트되므로 **수정해도 이미지 재빌드 불필요** |
| `pipeline/trainers/` | 학습기 레지스트리 (지금은 gsplat) |
| `docker/Dockerfile` | FFmpeg + COLMAP(CUDA 빌드) + gsplat 단일 이미지 |
| `scripts/` | `build_image.sh`, `run_api.sh`, `run_job.sh` |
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

## API

기존 Flutter 앱과 같은 엔드포인트/필드를 유지한다.

| 요청 | 설명 |
|---|---|
| `POST /jobs` | 영상 1개 (`file`) |
| `POST /jobs/images` | 사진 여러 장 (`files`), jpg/png/heic/webp |
| `GET /jobs/{id}` | 상태 + 결과 URL (+ `queue_position`, `warnings`, `report_url`) |
| `GET /jobs/{id}/report` | 품질 진단 (아래 참고) |
| `GET /jobs/{id}/model` | 중심 정렬된 PLY |
| `GET /jobs/{id}/viewer-files/{name}` | `pos/color/other/sh/chunk.bytes`, `cameras.json`, `mobile_meta.json`, `viewpoints.json` |
| `GET /jobs/{id}/log?tail=200` | 로그 (tail 생략 시 전체) |

폼 파라미터: `trainer`(gsplat), `fps`(영상만, 기본 5), `iterations`(기본 **15000**), `evaluate`(true면 PSNR 측정)

`iterations` 가이드 (RTX 4070 Ti, 1600px 기준 대략):
`3000` 미리보기 · `7000` 빠름 · `15000` 기본(표준) · `30000` 최고 품질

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
