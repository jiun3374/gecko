from pathlib import Path
from fastapi import FastAPI, UploadFile, File, BackgroundTasks, HTTPException
import shutil
import uuid

from app.job_store import save_status, load_status
from app.pipeline import run_pipeline


app = FastAPI()

BASE_DIR = Path("storage/jobs")
BASE_DIR.mkdir(parents=True, exist_ok=True)

@app.get("/")
def root():
    return {"message": "server is running"}

@app.post("/jobs")
async def create_job(background_tasks: BackgroundTasks, file: UploadFile = File(...)):
    job_id = str(uuid.uuid4())
    job_root = BASE_DIR / job_id
    input_dir = job_root / "input"
    input_dir.mkdir(parents=True, exist_ok=True)

    file_path = input_dir / file.filename

    with open(file_path, "wb") as buffer:
        shutil.copyfileobj(file.file, buffer)

    save_status(job_root, {
        "job_id": job_id,
        "status": "queued",
        "stage": "uploaded",
        "filename": file.filename
    })

    background_tasks.add_task(run_pipeline, job_root)

    return {"job_id": job_id, "status": "queued"}

@app.get("/jobs/{job_id}")
def get_job(job_id: str):
    job_root = BASE_DIR / job_id
    if not job_root.exists():
        raise HTTPException(status_code=404, detail="job not found")

    status = load_status(job_root)
    if status is None:
        raise HTTPException(status_code=404, detail="status not found")

    return status