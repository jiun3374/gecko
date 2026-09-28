"""gs_docker API (Flutter/Unity 용).

실행: bash scripts/run_api.sh   (= uvicorn api.main:app --host 0.0.0.0 --port 8000)

엔드포인트와 응답 필드는 기존 Flutter 앱과 호환되도록 유지한다.
"""

from __future__ import annotations

import re
import shutil
import sys
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Literal

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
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
from worker import JOBS_DIR, JobQueue  # noqa: E402

VIEWER_FILES = {*MOBILE_BIN_FILES.values(), "cameras.json", "mobile_meta.json", "viewpoints.json"}
JOB_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
MIN_IMAGES = 3
COPY_CHUNK = 1024 * 1024

jobs = JobQueue()


@asynccontextmanager
async def lifespan(_: FastAPI):
    JOBS_DIR.mkdir(exist_ok=True)
    jobs.start()
    yield


app = FastAPI(title="gs_docker API", lifespan=lifespan)


# ------------------------------------------------------------------ helpers
def get_layout(job_id: str) -> JobLayout:
    if not JOB_ID_RE.match(job_id) or not (JOBS_DIR / job_id).is_dir():
        raise HTTPException(status_code=404, detail="job not found")
    return JobLayout(JOBS_DIR / job_id)


def validate_params(trainer: str, fps: float, iterations: int, strategy: str, cap_max: int) -> None:
    if trainer not in SUPPORTED_TRAINERS:
        raise HTTPException(400, f"unsupported trainer: {trainer} (supported: {', '.join(SUPPORTED_TRAINERS)})")
    if not 0.1 <= fps <= 30:
        raise HTTPException(400, "fps must be between 0.1 and 30")
    if not 500 <= iterations <= 100_000:
        raise HTTPException(400, "iterations must be between 500 and 100000")
    if strategy not in ("default", "mcmc"):
        raise HTTPException(400, "strategy must be 'default' or 'mcmc'")
    if not 100_000 <= cap_max <= 3_000_000:
        raise HTTPException(400, "cap_max must be between 100000 and 3000000")


def save_upload(upload: UploadFile, dest: Path) -> None:
    with dest.open("wb") as f:
        shutil.copyfileobj(upload.file, f, COPY_CHUNK)


def new_job(meta: dict) -> JobLayout:
    job_id = f"job_{uuid.uuid4().hex[:8]}"
    layout = JobLayout(JOBS_DIR / job_id)
    layout.input_dir.mkdir(parents=True)
    meta.update(job_id=job_id, created_at=now_iso())
    return layout


def enqueue(layout: JobLayout, meta: dict, message: str) -> None:
    write_json_atomic(layout.meta, meta)
    write_status(layout, "queued", "queued", 0.0, message)
    jobs.submit(layout.job_id)


def job_payload(layout: JobLayout) -> dict:
    """GET /jobs/{id} 응답. 필드 구성은 기존 앱과 동일 (+ queue_position, warnings, report_url 추가)."""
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
    }


def send_file(path: Path, filename: str, media_type: str = "application/octet-stream") -> FileResponse:
    if not path.exists():
        raise HTTPException(status_code=404, detail=f"{filename} not found")
    return FileResponse(path=str(path), media_type=media_type, filename=filename)


# ------------------------------------------------------------------ routes
@app.get("/")
def root():
    return {"ok": True, "message": "gs_docker api running"}


@app.get("/health")
def health():
    return {"ok": True, "running_job": jobs.current, "queued": jobs.size()}


# 업로드 핸들러는 일부러 sync(def) 로 둔다: 큰 파일 복사가 스레드풀에서 돌아 이벤트 루프를 막지 않는다
@app.post("/jobs")
def create_job(
    file: UploadFile = File(...),
    trainer: str = Form("gsplat"),
    fps: float = Form(5),
    iterations: int = Form(15000),
    evaluate: bool = Form(False),
    strategy: Literal["mcmc", "default"] = Form("mcmc", description="mcmc: 가장자리 가시 적음(학습 1.7배) / default: 기존 방식"),
    cap_max: int = Form(800_000, description="mcmc 일 때 가우시안 최대 개수"),
    clean: bool = Form(True, description="잡티 정리 필터 (죽은 점/가시/안 보이는 곳 제거)"),
    fast_matching: bool = Form(False, description="사진 150장 이상일 때 비슷한 사진끼리만 매칭 (COLMAP 단축)"),
    depth_loss: bool = Form(False, description="깊이 보조 학습 (바닥/벽 같은 면 안정화)"),
    exposure_fix: bool = Form(False, description="밝기 보정 (자동 노출 얼룩/조명 번짐 완화)"),
):
    validate_params(trainer, fps, iterations, strategy, cap_max)
    suffix = Path(file.filename or "").suffix.lower()
    if suffix not in VIDEO_EXTS:
        raise HTTPException(400, f"unsupported video extension: {file.filename} ({', '.join(sorted(VIDEO_EXTS))})")

    meta = {"input_mode": "video", "trainer": trainer, "fps": fps, "iterations": iterations,
            "evaluate": evaluate, "strategy": strategy, "cap_max": cap_max, "clean": clean,
            "fast_matching": fast_matching, "depth_loss": depth_loss, "exposure_fix": exposure_fix, "filename": file.filename}
    layout = new_job(meta)
    save_upload(file, layout.input_dir / f"input{suffix}")
    enqueue(layout, meta, "job created")
    return job_payload(layout)


@app.post("/jobs/images")
def create_images_job(
    files: list[UploadFile] = File(...),
    trainer: str = Form("gsplat"),
    fps: float = Form(5),  # 사진 모드에서는 쓰지 않지만 기존 앱이 보내므로 받는다
    iterations: int = Form(15000),
    evaluate: bool = Form(False),
    strategy: Literal["mcmc", "default"] = Form("mcmc", description="mcmc: 가장자리 가시 적음(학습 1.7배) / default: 기존 방식"),
    cap_max: int = Form(800_000, description="mcmc 일 때 가우시안 최대 개수"),
    clean: bool = Form(True, description="잡티 정리 필터 (죽은 점/가시/안 보이는 곳 제거)"),
    fast_matching: bool = Form(False, description="사진 150장 이상일 때 비슷한 사진끼리만 매칭 (COLMAP 단축)"),
    depth_loss: bool = Form(False, description="깊이 보조 학습 (바닥/벽 같은 면 안정화)"),
    exposure_fix: bool = Form(False, description="밝기 보정 (자동 노출 얼룩/조명 번짐 완화)"),
):
    validate_params(trainer, fps, iterations, strategy, cap_max)
    if len(files) < MIN_IMAGES:
        raise HTTPException(400, f"at least {MIN_IMAGES} images required (50+ recommended)")
    for image in files:
        if Path(image.filename or "").suffix.lower() not in IMAGE_EXTS:
            raise HTTPException(400, f"unsupported image extension: {image.filename} ({', '.join(sorted(IMAGE_EXTS))})")

    meta = {"input_mode": "images", "trainer": trainer, "iterations": iterations, "evaluate": evaluate,
            "strategy": strategy, "cap_max": cap_max, "clean": clean,
            "fast_matching": fast_matching, "depth_loss": depth_loss, "exposure_fix": exposure_fix}
    layout = new_job(meta)
    saved = []
    for idx, image in enumerate(files, start=1):
        name = f"{idx:05d}{Path(image.filename).suffix.lower()}"
        save_upload(image, layout.input_dir / name)
        saved.append({"original_filename": image.filename, "saved_filename": name})
    meta.update(image_count=len(saved), files=saved)
    enqueue(layout, meta, "images job created")
    return {**job_payload(layout), "input_mode": "images", "image_count": len(saved)}


@app.get("/jobs/{job_id}")
def get_job_status(job_id: str):
    return job_payload(get_layout(job_id))


@app.get("/jobs/{job_id}/report")
def get_job_report(job_id: str):
    """입력/SfM/학습 품질 진단 (흐린 사진 수, 카메라 위치 계산 성공률, 경고 등)."""
    layout = get_layout(job_id)
    report = read_json(layout.report)
    if report is None:
        raise HTTPException(404, "report not ready")
    return report


@app.get("/jobs/{job_id}/model")
def download_model(job_id: str):
    return send_file(get_layout(job_id).centered_ply, f"{job_id}.ply")


@app.get("/jobs/{job_id}/result/ply")
def download_result_ply(job_id: str):
    return download_model(job_id)


@app.get("/jobs/{job_id}/cameras")
def download_cameras(job_id: str):
    return send_file(get_layout(job_id).cameras_json, "cameras.json", "application/json")


@app.get("/jobs/{job_id}/mobile")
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


@app.get("/jobs/{job_id}/mobile/{bin_name}")
def download_mobile_bin(job_id: str, bin_name: str):
    if bin_name not in MOBILE_BIN_FILES:
        raise HTTPException(404, "unknown mobile bin name")
    filename = MOBILE_BIN_FILES[bin_name]
    return send_file(get_layout(job_id).result_dir / filename, filename)


@app.get("/jobs/{job_id}/viewer-files")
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


@app.get("/jobs/{job_id}/viewer-files/{filename}")
def download_viewer_file(job_id: str, filename: str):
    if filename not in VIEWER_FILES:
        raise HTTPException(404, "unknown viewer file")
    media = "application/json" if filename.endswith(".json") else "application/octet-stream"
    return send_file(get_layout(job_id).result_dir / filename, filename, media)


@app.get("/jobs/{job_id}/log")
def get_job_log(job_id: str, tail: int | None = None):
    """tail=N 이면 마지막 N줄만 (학습 로그가 길어서)."""
    layout = get_layout(job_id)

    def read(path: Path) -> str:
        if not path.exists():
            return ""
        text = path.read_text(encoding="utf-8", errors="replace")
        return "\n".join(text.splitlines()[-tail:]) if tail else text

    return {"job_id": job_id, "stdout": read(layout.stdout_log), "stderr": read(layout.stderr_log)}
