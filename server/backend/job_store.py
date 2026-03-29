# 작업 상태

from pathlib import Path #dsdasd
import json

def save_status(job_root: Path, data: dict):
    status_path = job_root / "status.json"
    with open(status_path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)

def load_status(job_root: Path):
    status_path = job_root / "status.json"
    if not status_path.exists():
        return None
    with open(status_path, "r", encoding="utf-8") as f:
        return json.load(f)