# 서버의 입구

from pathlib import Path
from fastapi import FastAPI, UploadFile, File, BackgroundTasks, HTTPException # FastAPI: 서버 생성 라이브러리, # HTTPException: 에러 응답(예: 404 not found)을 보낼 때 사용
from fastapi.responses import FileResponse
import shutil # 파일 복사할 때 사용
import uuid # 겹치지 않는 고유한 ID를 만들 때 사용

from backend.job_store import save_status, load_status
from backend.pipeline import run_pipeline


app = FastAPI()

BASE_DIR = Path("storage/jobs") # 모든 작업(job)을 저장할 기본 폴더 경로
BASE_DIR.mkdir(parents=True, exist_ok=True)

@app.get("/")
def root(): # 브라우저로 http://127.0.0.1:8000/ 접속 시 실행됨
    return {"message": "server is running"}

@app.post("/jobs")
async def create_job(background_tasks: BackgroundTasks, file: UploadFile = File(...)):
    job_id = str(uuid.uuid4())
    job_root = BASE_DIR / job_id

    upload_dir = job_root / "upload"
    upload_dir.mkdir(parents=True, exist_ok=True)

    file_path = upload_dir / file.filename

    with open(file_path, "wb") as buffer:
        shutil.copyfileobj(file.file, buffer)

    save_status(job_root, {
        "job_id": job_id,
        "status": "queued",
        "stage": "uploaded",
        "progress": 0.0,
        "filename": file.filename
    })

    background_tasks.add_task(run_pipeline, job_root)

    return {"job_id": job_id, "status": "queued"}

# ── 서버팀 요청 1: 작업 상태 조회 ──────────────────────────
@app.get("/jobs/{job_id}")
def get_job(job_id: str):
    job_root = BASE_DIR / job_id
    if not job_root.exists():
        raise HTTPException(status_code=404, detail="job not found")

    data = load_status(job_root)
    if data is None:
        raise HTTPException(status_code=404, detail="status not found")

    # 서버팀이 요청한 4개 필드만 추려서 반환
    return {
        "job_id":    data.get("job_id", job_id),
        "status":    data.get("status", "queued"),
        "progress":  data.get("progress", 0.0),
        "model_url": f"/jobs/{job_id}/model" if data.get("status") == "completed" else None
    }


# ── 서버팀 요청 2: PLY 파일 다운로드 ───────────────────────
@app.get("/jobs/{job_id}/model")
def download_model(job_id: str):
    job_root = BASE_DIR / job_id
    if not job_root.exists():
        raise HTTPException(status_code=404, detail="job not found")

    data = load_status(job_root)
    if data is None or data.get("status") != "completed":
        raise HTTPException(status_code=404, detail="model not ready")

    # PLY 파일 위치: storage/jobs/{job_id}/scene/model/point_cloud/iteration_7000/point_cloud.ply
    ply_path = job_root / "scene" / "model" / "point_cloud" / "iteration_7000" / "point_cloud.ply"
    if not ply_path.exists():
        raise HTTPException(status_code=404, detail="PLY file not found")

    return FileResponse(
        path=str(ply_path),
        media_type="application/octet-stream",
        filename=f"{job_id}.ply"
    )