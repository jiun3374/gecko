from pathlib import Path
import subprocess
from app.job_store import save_status


def run_ffmpeg(video_path: Path, frames_dir: Path):
    frames_dir.mkdir(parents=True, exist_ok=True)

    subprocess.run([
        "ffmpeg",
        "-i", str(video_path),
        "-vf", "fps=2",
        str(frames_dir / "image_%03d.jpg")
    ], check=True)


def run_pipeline(job_root: Path):
    try:
        job_id = job_root.name

        input_dir = job_root / "input"
        frames_dir = job_root / "frames"

        video_path = next(input_dir.glob("*"))

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "extracting"
        })

        run_ffmpeg(video_path, frames_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "colmap"
        })

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "training"
        })

        save_status(job_root, {
            "job_id": job_id,
            "status": "done",
            "stage": "finished"
        })

    except Exception as e:
        save_status(job_root, {
            "job_id": job_root.name,
            "status": "failed",
            "stage": "error",
            "error": str(e)
        })