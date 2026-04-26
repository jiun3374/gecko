from fastapi import FastAPI, UploadFile, File, Form, HTTPException
from fastapi.responses import JSONResponse, FileResponse
from pathlib import Path
from datetime import datetime
import subprocess
import uuid
import json
import shutil

app = FastAPI(title="gs_docker API")

API_DIR = Path(__file__).resolve().parent
BASE_DIR = API_DIR.parent
JOBS_DIR = BASE_DIR / "jobs"
SCRIPTS_DIR = BASE_DIR / "scripts"


def write_status(job_dir: Path, status: str, message: str = ""):
    status_file = job_dir / "status.json"
    data = {
        "job_id": job_dir.name,
        "status": status,
        "message": message,
        "updated_at": datetime.now().isoformat(timespec="seconds"),
    }
    status_file.write_text(
        json.dumps(data, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def find_model_ply(job_dir: Path) -> Path | None:
    candidates = [
        *job_dir.glob("output/ply/*_centered.ply"),
        *job_dir.glob("output/ply/*.ply"),
        *job_dir.glob("output_3dgs/point_cloud/iteration_*/point_cloud_centered.ply"),
        *job_dir.glob("output_3dgs/point_cloud/iteration_*/point_cloud.ply"),
        *job_dir.glob("output_fastgs/point_cloud/iteration_*/point_cloud_centered.ply"),
        *job_dir.glob("output_fastgs/point_cloud/iteration_*/point_cloud.ply"),
    ]

    if not candidates:
        return None

    candidates = sorted(candidates, key=lambda p: p.stat().st_mtime, reverse=True)
    return candidates[0]


def status_to_progress(status: str) -> float:
    mapping = {
        "queued": 0.0,
        "processing": 0.5,
        "completed": 1.0,
        "failed": 0.0,
    }
    return mapping.get(status, 0.0)


@app.get("/")
def root():
    return {"ok": True, "message": "gs_docker api running"}


@app.get("/health")
def health():
    return {"ok": True}


@app.post("/jobs")
async def create_job(
    file: UploadFile = File(...),
    trainer: str = Form("gsplat"),
    fps: int = Form(5),
    iterations: int = Form(3000),
):
    if not file.filename:
        raise HTTPException(status_code=400, detail="uploaded file has no filename")

    job_id = f"job_{uuid.uuid4().hex[:8]}"
    job_dir = JOBS_DIR / job_id
    input_videos_dir = job_dir / "input_videos"
    input_videos_dir.mkdir(parents=True, exist_ok=True)

    video_path = input_videos_dir / file.filename
    with video_path.open("wb") as f:
        shutil.copyfileobj(file.file, f)

    stdout_path = job_dir / "stdout.log"
    stderr_path = job_dir / "stderr.log"

    meta = {
        "job_id": job_id,
        "trainer": trainer,
        "fps": fps,
        "iterations": iterations,
        "filename": file.filename,
        "created_at": datetime.now().isoformat(timespec="seconds"),
    }
    (job_dir / "meta.json").write_text(
        json.dumps(meta, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    write_status(job_dir, "queued", "job created")

    cmd = [
        "bash",
        str(SCRIPTS_DIR / "run_job_async.sh"),
        job_id,
        trainer,
        str(fps),
        str(iterations),
    ]

    out_f = stdout_path.open("a", encoding="utf-8")
    err_f = stderr_path.open("a", encoding="utf-8")

    subprocess.Popen(
        cmd,
        cwd=str(BASE_DIR),
        stdout=out_f,
        stderr=err_f,
    )

    return JSONResponse(
        {
            "job_id": job_id,
            "status": "queued",
            "progress": 0.0,
            "model_url": None,
        }
    )


@app.get("/jobs/{job_id}")
def get_job_status(job_id: str):
    job_dir = JOBS_DIR / job_id
    status_file = job_dir / "status.json"

    if not job_dir.exists():
        raise HTTPException(status_code=404, detail="job not found")

    status = "queued"
    if status_file.exists():
        status_data = json.loads(status_file.read_text(encoding="utf-8"))
        status = status_data.get("status", "queued")

    model_path = find_model_ply(job_dir)
    model_url = f"/jobs/{job_id}/model" if status == "completed" and model_path else None

    return {
        "job_id": job_id,
        "status": status,
        "progress": status_to_progress(status),
        "model_url": model_url,
    }


@app.get("/jobs/{job_id}/model")
def download_model(job_id: str):
    job_dir = JOBS_DIR / job_id

    if not job_dir.exists():
        raise HTTPException(status_code=404, detail="job not found")

    model_path = find_model_ply(job_dir)
    if model_path is None or not model_path.exists():
        raise HTTPException(status_code=404, detail="model file not found")

    return FileResponse(
        path=str(model_path),
        media_type="application/octet-stream",
        filename=model_path.name,
    )


@app.get("/jobs/{job_id}/log")
def get_job_log(job_id: str):
    job_dir = JOBS_DIR / job_id
    stdout_file = job_dir / "stdout.log"
    stderr_file = job_dir / "stderr.log"

    if not job_dir.exists():
        raise HTTPException(status_code=404, detail="job not found")

    return {
        "job_id": job_id,
        "stdout": stdout_file.read_text(encoding="utf-8", errors="replace") if stdout_file.exists() else "",
        "stderr": stderr_file.read_text(encoding="utf-8", errors="replace") if stderr_file.exists() else "",
    }