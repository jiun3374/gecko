"""gs_docker API (Flutter 앱 + 테스트 화면 /ui).

실행: bash scripts/run_api.sh   (= uvicorn api.main:app --host 0.0.0.0 --port 8000)

엔드포인트와 응답 필드는 기존 Flutter 앱과 호환되도록 유지한다.
옛 Unity 호환 주소(/mobile, /viewer-files, /result/ply)는 동작은 그대로 두고 /docs 목록에서만 숨긴다.

GS_UI_LOCAL_ONLY=1 이면 /ui 를 서버 PC(localhost)에서만 열 수 있다. (Cloudflare 터널로 들어온 요청은 차단)
"""

from __future__ import annotations

import os
import re
import shutil
import sys
import threading
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Literal

from fastapi import Depends, FastAPI, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse

API_DIR = Path(__file__).resolve().parent
sys.path[:0] = [str(API_DIR.parent), str(API_DIR)]

from pipeline.layout import (  # noqa: E402
    IMAGE_EXTS,
    MOBILE_BIN_FILES,
    SUPPORTED_TRAINERS,
    VIDEO_EXTS,
    JobLayout,
    now_iso,
    read_json,
    write_json_atomic,
    write_status,
)
from views import compute_views  # noqa: E402
from worker import JOBS_DIR, JobQueue  # noqa: E402

VIEWER_FILES = {*MOBILE_BIN_FILES.values(), "cameras.json", "mobile_meta.json", "viewpoints.json"}
JOB_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
MIN_IMAGES = 3
COPY_CHUNK = 1024 * 1024
UI_FILE = API_DIR / "static" / "index.html"
VIEWER_FILE = API_DIR / "static" / "viewer.html"
UI_LOCAL_ONLY = os.environ.get("GS_UI_LOCAL_ONLY", "0") == "1"

TAG_CREATE, TAG_STATUS, TAG_RESULT, TAG_SERVER = "작업 등록", "진행 상황", "결과 받기", "서버"

jobs = JobQueue()


@asynccontextmanager
async def lifespan(_: FastAPI):
    JOBS_DIR.mkdir(exist_ok=True)
    jobs.start()
    yield


app = FastAPI(
    title="3D Gecko 서버",
    description="영상/사진 → 3D Gaussian Splatting.  직접 테스트할 때는 **[/ui](/ui)** 화면이 편합니다.",
    version="4",
    lifespan=lifespan,
    openapi_tags=[
        {"name": TAG_CREATE, "description": "영상 1개 또는 사진 여러 장으로 작업을 만든다. 바로 job_id 를 돌려주고 뒤에서 처리한다."},
        {"name": TAG_STATUS, "description": "진행률 조회(3~5초 간격), 품질 리포트, 로그, 취소"},
        {"name": TAG_RESULT, "description": "완료된 작업의 결과 파일"},
        {"name": TAG_SERVER, "description": "서버 상태"},
    ],
    swagger_ui_parameters={"defaultModelsExpandDepth": -1, "docExpansion": "list", "tryItOutEnabled": True},
)


# ------------------------------------------------------------------ helpers
def get_layout(job_id: str) -> JobLayout:
    if not JOB_ID_RE.match(job_id) or not (JOBS_DIR / job_id).is_dir():
        raise HTTPException(status_code=404, detail="job not found")
    return JobLayout(JOBS_DIR / job_id)


def job_options(
    iterations: int = Form(15000, ge=500, le=100_000, description="학습 반복 수. 7000 빠르게 / 15000 기본 / 30000 고품질"),
    evaluate: bool = Form(False, description="품질 채점(PSNR). 켜면 사진 8장 중 1장은 학습에서 빠진다 (테스트용)"),
    strategy: Literal["mcmc", "default"] = Form("mcmc", description="[고급] mcmc: 가우시안 수 고정, 가장자리 깔끔 / default: 옛 방식"),
    cap_max: int = Form(800_000, ge=100_000, le=3_000_000, description="[고급] mcmc 가우시안 최대 개수"),
    clean: bool = Form(True, description="[고급] 잡티 정리 (죽은 점/가시/안 보이는 곳)"),
    exposure_fix: bool = Form(False, description="[고급] 밝기 보정 (자동 노출 얼룩/조명 번짐 완화)"),
    depth_loss: bool = Form(False, description="[고급] 깊이 보조 학습 (바닥/벽 같은 면 안정화)"),
    fast_matching: bool = Form(False, description="[고급] 사진 150장 이상일 때 빠른 매칭"),
    align: bool = Form(True, description="PLY 를 똑바로 정렬해서 저장 (+Y 위, 정면 -Z). 끄면 학습기 좌표 그대로"),
    preview: bool = Form(True, description="학습 중 단계별 3D 미리보기 (GET /jobs/{id} 의 preview, 학습 시간 1분 이내 증가)"),
    trainer: str = Form("gsplat", deprecated=True, description="기존 앱 호환용. gsplat 고정"),
) -> dict:
    if trainer not in SUPPORTED_TRAINERS:
        raise HTTPException(400, f"unsupported trainer: {trainer} (supported: {', '.join(SUPPORTED_TRAINERS)})")
    return {
        "trainer": trainer, "iterations": iterations, "evaluate": evaluate, "strategy": strategy,
        "cap_max": cap_max, "clean": clean, "exposure_fix": exposure_fix, "depth_loss": depth_loss,
        "fast_matching": fast_matching, "align": align, "preview": preview,
    }


def save_upload(upload: UploadFile, dest: Path) -> None:
    with dest.open("wb") as f:
        shutil.copyfileobj(upload.file, f, COPY_CHUNK)


def create_job_dir(meta: dict, save_inputs) -> JobLayout:
    """job 폴더를 만들고 입력을 저장한 뒤 큐에 넣는다. 저장 중 실패하면 반쯤 만든 폴더를 지운다."""
    job_id = f"job_{uuid.uuid4().hex[:8]}"
    layout = JobLayout(JOBS_DIR / job_id)
    layout.input_dir.mkdir(parents=True)
    try:
        meta.update(save_inputs(layout.input_dir) or {})
    except BaseException:
        shutil.rmtree(layout.root, ignore_errors=True)
        raise
    meta.update(job_id=job_id, created_at=now_iso())
    write_json_atomic(layout.meta, meta)
    write_status(layout, "queued", "queued", 0.0, "job created")
    jobs.submit(job_id)
    return layout


def job_payload(layout: JobLayout) -> dict:
    """GET /jobs/{id} 응답. 필드 구성은 기존 앱과 동일 (+ queue_position, warnings, report_url)."""
    job_id = layout.job_id
    st = read_json(layout.status, {}) or {}
    status = st.get("status", "queued")
    done = status == "completed"
    has_ply = done and layout.centered_ply.exists()
    has_bins = done and layout.mobile_bins_ready()
    viewer = f"/jobs/{job_id}/viewer-files"

    def viewer_url(name: str) -> str | None:
        return f"{viewer}/{name}" if has_bins else None

    message = st.get("message", "")
    position = jobs.position(job_id)
    if status == "queued" and position:
        message = f"대기 중 (앞에 {position - 1}개)" if position > 1 else "곧 시작"

    report = read_json(layout.report, {}) or {}
    return {
        "job_id": job_id,
        "status": status,
        "stage": st.get("stage", "queued"),
        "message": message,
        "progress": float(st.get("progress", 1.0 if done else 0.0)),
        "model_url": f"/jobs/{job_id}/model" if has_ply else None,
        "ply_url": f"/jobs/{job_id}/result/ply" if has_ply else None,
        "cameras_url": f"/jobs/{job_id}/cameras" if done and layout.cameras_json.exists() else None,
        "mobile_bins_url": viewer if has_bins else None,
        "mobile_bin_urls": {k: viewer_url(v) for k, v in MOBILE_BIN_FILES.items()} if has_bins else None,
        "chunk_url": viewer_url("chunk.bytes"),
        "color_url": viewer_url("color.bytes"),
        "other_url": viewer_url("other.bytes"),
        "pos_url": viewer_url("pos.bytes"),
        "sh_url": viewer_url("sh.bytes"),
        "viewer_cameras_url": viewer_url("cameras.json"),
        "queue_position": position,
        "warnings": report.get("warnings", []),
        "report_url": f"/jobs/{job_id}/report" if layout.report.exists() else None,
        "views_url": f"/jobs/{job_id}/views" if done and layout.cameras_json.exists() else None,
        "preview": preview_payload(layout),
    }


def preview_payload(layout: JobLayout) -> dict | None:
    """학습 중 미리보기. step 이 바뀌면 앱이 url 로 다시 불러온다. 첫 미리보기가 나오기 전에는 None."""
    p = read_json(layout.preview_json)
    if not p:
        return None
    job_id = layout.job_id
    base = f"/jobs/{job_id}/preview?step="
    return {
        "step": p["step"],
        "total": p["total"],
        "index": len(p.get("steps", [])),  # 몇 번째 미리보기인지 (1부터)
        "splat_count": p.get("splat_count"),
        "url": f"{base}{p['step']}",
        "views_url": f"/jobs/{job_id}/views",  # 학습 중에도 응답 (미리보기와 같은 좌표)
        # 지금까지 나온 모든 단계 (완료 후에도 남아 있어서 단계별로 골라 볼 수 있다. 최종 결과는 /model)
        "steps": [{"step": s["step"], "splat_count": s.get("splat_count"), "url": f"{base}{s['step']}"} for s in p.get("steps", [])],
    }


def job_summary(layout: JobLayout) -> dict:
    """작업 목록(/ui)용 요약."""
    meta = read_json(layout.meta, {}) or {}
    report = read_json(layout.report, {}) or {}
    payload = job_payload(layout)
    val = (report.get("train") or {}).get("val") or {}
    result = report.get("result") or {}
    return {
        **{k: payload[k] for k in ("job_id", "status", "stage", "message", "progress", "queue_position", "model_url", "preview")},
        "created_at": meta.get("created_at"),
        "updated_at": (read_json(layout.status, {}) or {}).get("updated_at"),
        "input_mode": meta.get("input_mode"),
        "input_label": meta.get("filename") or (f"사진 {meta['image_count']}장" if meta.get("image_count") else ""),
        "options": {k: meta.get(k) for k in ("iterations", "strategy", "cap_max", "clean", "exposure_fix", "depth_loss", "evaluate", "align", "preview")},
        "aligned": layout.orientation_json.exists(),
        "quality_ready": layout.quality_json.exists(),
        "total_sec": (report.get("timings_sec") or {}).get("total"),
        "psnr": round(val["psnr"], 2) if "psnr" in val else None,
        "splat_count": result.get("splat_count"),
        "ply_size_mb": result.get("ply_size_mb"),
        "light_ply_size_mb": result.get("light_ply_size_mb"),
        "warnings": report.get("warnings", []),
        "error": report.get("error"),
    }


def send_file(path: Path, filename: str, media_type: str = "application/octet-stream") -> FileResponse:
    if not path.exists():
        raise HTTPException(status_code=404, detail=f"{filename} not found")
    return FileResponse(path=str(path), media_type=media_type, filename=filename)


def tail_text(path: Path, lines: int | None) -> str:
    """로그 끝부분만 읽는다 (파일 전체를 메모리에 올리지 않도록)."""
    if not path.exists():
        return ""
    if not lines:
        return path.read_text(encoding="utf-8", errors="replace")
    with path.open("rb") as f:
        f.seek(0, os.SEEK_END)
        f.seek(max(0, f.tell() - lines * 400))  # 한 줄 평균 400B 로 넉넉히
        text = f.read().decode("utf-8", errors="replace")
    return "\n".join(text.splitlines()[-lines:])


# ------------------------------------------------------------------ 작업 등록
# 업로드 핸들러는 일부러 sync(def): 큰 파일 복사가 스레드풀에서 돌아 이벤트 루프를 막지 않는다
@app.post("/jobs", tags=[TAG_CREATE], summary="영상으로 만들기")
def create_job(
    file: UploadFile = File(..., description=f"영상 1개 ({', '.join(sorted(VIDEO_EXTS))})"),
    fps: float = Form(5, ge=0.1, le=30, description="초당 뽑을 프레임 수 (영상이 길면 자동으로 최대 400장에 맞춤)"),
    options: dict = Depends(job_options),
):
    suffix = Path(file.filename or "").suffix.lower()
    if suffix not in VIDEO_EXTS:
        raise HTTPException(400, f"unsupported video extension: {file.filename} ({', '.join(sorted(VIDEO_EXTS))})")

    meta = {"input_mode": "video", "fps": fps, **options, "filename": file.filename}
    layout = create_job_dir(meta, lambda d: save_upload(file, d / f"input{suffix}"))
    return job_payload(layout)


@app.post("/jobs/images", tags=[TAG_CREATE], summary="사진으로 만들기")
def create_images_job(
    files: list[UploadFile] = File(..., description=f"사진 {MIN_IMAGES}장 이상, 권장 80~200장 ({', '.join(sorted(IMAGE_EXTS))})"),
    options: dict = Depends(job_options),
    fps: float = Form(5, deprecated=True, description="기존 앱 호환용. 사진 모드에서는 쓰지 않음"),
):
    if len(files) < MIN_IMAGES:
        raise HTTPException(400, f"at least {MIN_IMAGES} images required (80+ recommended)")
    for image in files:
        if Path(image.filename or "").suffix.lower() not in IMAGE_EXTS:
            raise HTTPException(400, f"unsupported image extension: {image.filename} ({', '.join(sorted(IMAGE_EXTS))})")

    def save_all(input_dir: Path) -> dict:
        saved = []
        for idx, image in enumerate(files, start=1):
            name = f"{idx:05d}{Path(image.filename).suffix.lower()}"
            save_upload(image, input_dir / name)
            saved.append({"original_filename": image.filename, "saved_filename": name})
        return {"image_count": len(saved), "files": saved}

    layout = create_job_dir({"input_mode": "images", **options}, save_all)
    return {**job_payload(layout), "input_mode": "images", "image_count": len(files)}


# ------------------------------------------------------------------ 진행 상황
@app.get("/jobs", tags=[TAG_STATUS], summary="작업 목록 (최근 순)")
def list_jobs(limit: int = 30):
    dirs = [d for d in JOBS_DIR.iterdir() if d.is_dir() and (d / "meta.json").exists()] if JOBS_DIR.exists() else []
    dirs.sort(key=lambda d: (read_json(d / "meta.json", {}) or {}).get("created_at", ""), reverse=True)
    return {"running_job": jobs.current, "queued": jobs.size(), "jobs": [job_summary(JobLayout(d)) for d in dirs[:limit]]}


@app.get("/jobs/{job_id}", tags=[TAG_STATUS], summary="진행 상황 (앱 폴링용)")
def get_job_status(job_id: str):
    return job_payload(get_layout(job_id))


@app.get("/jobs/{job_id}/report", tags=[TAG_STATUS], summary="품질 리포트")
def get_job_report(job_id: str):
    """입력/카메라 위치 계산/학습 품질 진단 (흐린 사진 수, 위치 계산 성공률, PSNR, 경고 등)."""
    report = read_json(get_layout(job_id).report)
    if report is None:
        raise HTTPException(404, "report not ready")
    return report


@app.get("/jobs/{job_id}/log", tags=[TAG_STATUS], summary="처리 로그")
def get_job_log(job_id: str, tail: int | None = None):
    """tail=N: 마지막 N줄. 생략하면 전체 (기존 앱 호환)."""
    layout = get_layout(job_id)
    return {"job_id": job_id, "stdout": tail_text(layout.stdout_log, tail), "stderr": tail_text(layout.stderr_log, tail)}


@app.get("/jobs/{job_id}/preview", tags=[TAG_STATUS], summary="학습 중 미리보기 (PLY)")
def download_preview(job_id: str, step: int | None = None):
    """학습 중 단계별 미리보기. 앱용 가벼운 PLY (SH 제외, 최대 20만 개), /views 와 같은 좌표.

    GET /jobs/{id} 의 preview.step 이 바뀔 때마다 preview.url 로 다시 불러오면 된다. step 생략 = 최신.
    작업이 끝나면 최종 결과는 /model 로 받는다 (잡티 정리까지 된 것)."""
    layout = get_layout(job_id)
    if step is None:
        step = (read_json(layout.preview_json) or {}).get("step")
        if step is None:
            raise HTTPException(404, "preview not ready (학습이 시작되고 첫 미리보기가 나오기 전)")
    return send_file(layout.preview_ply(step), f"{job_id}_preview_{step}.ply")


@app.post("/jobs/{job_id}/cancel", tags=[TAG_STATUS], summary="작업 취소")
def cancel_job(job_id: str):
    """대기 중이면 줄에서 빼고, 처리 중이면 멈춘다. 상태는 cancelled 가 된다."""
    layout = get_layout(job_id)
    if not jobs.cancel(job_id):
        status = (read_json(layout.status, {}) or {}).get("status")
        raise HTTPException(409, f"취소할 수 없는 상태입니다: {status}")
    return job_payload(layout)


# ------------------------------------------------------------------ 결과 받기
@app.get("/jobs/{job_id}/model", tags=[TAG_RESULT], summary="3D 결과 (PLY)")
def download_model(job_id: str, full: bool = False):
    """기본: 앱용 가벼운 PLY (각도별 색 정보 SH 제외, 약 1/4 크기. GaussianSplats3D 0.2.x 는 SH 를 쓰지 않는다).
    full=true: SH 포함 전체 PLY (SuperSplat 확인용, SH 를 쓰는 뷰어용)."""
    layout = get_layout(job_id)
    if full:
        return send_file(layout.centered_ply, f"{job_id}_full.ply")
    return send_file(layout.app_ply(), f"{job_id}.ply")


@app.get("/jobs/{job_id}/cameras", tags=[TAG_RESULT], summary="촬영 카메라 위치/방향 (cameras.json)")
def download_cameras(job_id: str):
    return send_file(get_layout(job_id).cameras_json, "cameras.json", "application/json")


@app.get("/jobs/{job_id}/views", tags=[TAG_RESULT], summary="앱 뷰어용 시점 (시작 위치, 이동 제한, 시야각)")
def get_views(job_id: str):
    """three.js + GaussianSplats3D 에 그대로 넣을 값. /model 의 PLY 와 같은 좌표계.

    - coordinate_version: 2 = PLY 표준 정렬됨 (+Y 위, cameraUp = [0,1,0]), 1 = 학습기 좌표 그대로
    - cameraUp: Viewer 의 cameraUp 옵션
    - start: initialCameraPosition / initialCameraLookAt, 카메라 fov, 품질
    - path: 촬영 순서대로 이어지는 좋은 시점들 (품질 낮은 시점 제외). path_start_index = start 위치
    - look: path 의 한 시점에서 제자리로 둘러볼 각도(yaw/pitch)와 확대 시야각 범위
    - quality: 시점별 품질 점수가 있는지, PSNR 중앙값, 좋은 시점 수
    - captures: 모든 촬영 시점 + 품질 (확인용)
    - orbit / views: 옛 방식 (한 점 기준 궤도 제한, N장마다 뽑은 시점)

    입력 사진이 옆으로 누운 채(EXIF 회전 정보 없이) 올라오면 위쪽 추정(cameraUp, PLY 정렬)도 옆을 향한다.

    학습이 시작되면(카메라 위치 계산 후) 바로 응답한다. 학습 중 미리보기(/preview)도 같은 좌표.
    품질 점수(quality, path 의 good)는 작업이 끝난 뒤에 채워지므로, 완료 후 한 번 더 받으면 좋은 시점 목록이 갱신된다.
    """
    layout = get_layout(job_id)
    cameras = read_json(layout.cameras_json)
    if not cameras:
        raise HTTPException(404, "cameras.json not found (아직 학습 전이거나 실패)")
    orientation = read_json(layout.orientation_json)
    return {
        "job_id": job_id,
        "model_url": f"/jobs/{job_id}/model",
        "coordinate_version": (orientation or {}).get("coordinate_version", 1),
        **compute_views(cameras, read_json(layout.quality_json)),
    }


_orientation_lock = threading.Lock()


@app.post("/jobs/{job_id}/orientation", include_in_schema=False)
def set_orientation(job_id: str, request: Request, align: bool = True):
    """[테스트 화면용] 완료된 작업의 PLY 를 표준 정렬(align=true)하거나 원래대로(align=false) 되돌린다. 재학습 없이 몇 초."""
    check_ui_access(request)
    layout = get_layout(job_id)
    if (read_json(layout.status, {}) or {}).get("status") != "completed":
        raise HTTPException(409, "완료된 작업만 정렬할 수 있습니다")
    try:
        from pipeline.orient import set_alignment
    except ImportError as e:
        raise HTTPException(500, f"API 환경에 {e.name} 가 없습니다. bash scripts/run_api.sh 로 다시 실행하면 설치됩니다") from e
    with _orientation_lock:  # 같은 파일을 동시에 돌리지 않도록
        state = set_alignment(layout, align)
    return {"job_id": job_id, "aligned": state is not None, "coordinate_version": (state or {}).get("coordinate_version", 1)}


# --- 옛 Unity/앱 호환 주소: 동작은 그대로, /docs 목록에서만 숨김 ---
@app.get("/jobs/{job_id}/result/ply", include_in_schema=False)
def download_result_ply(job_id: str):
    return download_model(job_id)


@app.get("/jobs/{job_id}/mobile", include_in_schema=False)
def get_mobile_bins(job_id: str):
    layout = get_layout(job_id)
    if not layout.mobile_bins_ready():
        raise HTTPException(404, "mobile bins not found")
    return {
        "job_id": job_id,
        "mobile_bins_dir": "mobile_bins",
        "files": {
            name: {
                "filename": filename,
                "url": f"/jobs/{job_id}/mobile/{name}",
                "size_bytes": (layout.result_dir / filename).stat().st_size,
            }
            for name, filename in MOBILE_BIN_FILES.items()
        },
    }


@app.get("/jobs/{job_id}/mobile/{bin_name}", include_in_schema=False)
def download_mobile_bin(job_id: str, bin_name: str):
    if bin_name not in MOBILE_BIN_FILES:
        raise HTTPException(404, "unknown mobile bin name")
    filename = MOBILE_BIN_FILES[bin_name]
    return send_file(get_layout(job_id).result_dir / filename, filename)


@app.get("/jobs/{job_id}/viewer-files", include_in_schema=False)
def get_viewer_files(job_id: str):
    layout = get_layout(job_id)
    if not layout.mobile_bins_ready():
        raise HTTPException(404, "viewer bytes files not found")
    base = f"/jobs/{job_id}/viewer-files"
    result = {"job_id": job_id, **{f"{k}_url": f"{base}/{v}" for k, v in MOBILE_BIN_FILES.items()}}
    result["cameras_url"] = f"{base}/cameras.json"
    if layout.mobile_meta_json.exists():
        result["meta_url"] = f"{base}/mobile_meta.json"
    if layout.viewpoints_json.exists():
        result["viewpoints_url"] = f"{base}/viewpoints.json"
    return result


@app.get("/jobs/{job_id}/viewer-files/{filename}", include_in_schema=False)
def download_viewer_file(job_id: str, filename: str):
    if filename not in VIEWER_FILES:
        raise HTTPException(404, "unknown viewer file")
    media = "application/json" if filename.endswith(".json") else "application/octet-stream"
    return send_file(get_layout(job_id).result_dir / filename, filename, media)


# ------------------------------------------------------------------ 서버
@app.get("/health", tags=[TAG_SERVER], summary="서버 상태")
def health():
    return {"ok": True, "running_job": jobs.current, "queued": jobs.size()}


@app.get("/", include_in_schema=False)
def root():
    return {"ok": True, "message": "gs_docker api running", "ui": "/ui", "docs": "/docs"}


def check_ui_access(request: Request) -> None:
    if UI_LOCAL_ONLY:
        via_tunnel = "cf-connecting-ip" in request.headers  # cloudflared 는 같은 PC에서 접속하므로 헤더로 구분
        if via_tunnel or request.client is None or request.client.host not in ("127.0.0.1", "::1", "localhost"):
            raise HTTPException(403, "이 화면은 서버 PC에서만 열 수 있습니다")


@app.get("/ui", include_in_schema=False)
def ui(request: Request):
    check_ui_access(request)
    return FileResponse(UI_FILE, media_type="text/html")


@app.get("/ui/viewer", include_in_schema=False)
def ui_viewer(request: Request):
    """결과 보기 (앱과 같은 three.js + GaussianSplats3D, /views 의 시점/제한 적용). ?job=<job_id>"""
    check_ui_access(request)
    return FileResponse(VIEWER_FILE, media_type="text/html")
