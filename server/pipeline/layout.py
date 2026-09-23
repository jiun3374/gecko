"""job 폴더 구조와 status.json 입출력.

API(호스트)와 파이프라인(컨테이너)이 같이 import 하므로 표준 라이브러리만 사용한다.

jobs/<job_id>/
  meta.json          업로드 시 API가 기록한 작업 파라미터
  status.json        진행 상태 (Flutter 폴링용)
  report.json        입력/결과 품질 진단
  stdout.log, stderr.log
  input/             원본 업로드 (영상 1개 또는 사진들)
  frames/            정규화된 학습용 이미지 (EXIF 회전 반영, 리사이즈, jpg)
  colmap/            COLMAP database, sparse 모델
  scene/             undistort 된 images/ + sparse/0 (학습기 입력)
  train/             학습기 원본 출력
  result/            최종 결과물 (API가 내려주는 파일은 전부 여기)
"""

from __future__ import annotations

import json
import os
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

SUPPORTED_TRAINERS = ("gsplat",)  # pipeline/trainers/__init__.py 의 TRAINERS 와 맞춘다
VIDEO_EXTS = {".mp4", ".mov", ".avi", ".mkv", ".m4v", ".webm"}
IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".heic", ".heif", ".webp"}

# Unity 뷰어용 바이너리 (API 필드명 -> 파일명)
MOBILE_BIN_FILES = {
    "pos": "pos.bytes",
    "color": "color.bytes",
    "sh": "sh.bytes",
    "other": "other.bytes",
    "chunk": "chunk.bytes",
}


@dataclass(frozen=True)
class JobLayout:
    root: Path

    @property
    def job_id(self) -> str:
        return self.root.name

    meta = property(lambda self: self.root / "meta.json")
    status = property(lambda self: self.root / "status.json")
    report = property(lambda self: self.root / "report.json")
    stdout_log = property(lambda self: self.root / "stdout.log")
    stderr_log = property(lambda self: self.root / "stderr.log")
    input_dir = property(lambda self: self.root / "input")
    frames_dir = property(lambda self: self.root / "frames")
    colmap_dir = property(lambda self: self.root / "colmap")
    scene_dir = property(lambda self: self.root / "scene")
    train_dir = property(lambda self: self.root / "train")
    result_dir = property(lambda self: self.root / "result")

    # 결과물
    raw_ply = property(lambda self: self.result_dir / "point_cloud.ply")
    centered_ply = property(lambda self: self.result_dir / "point_cloud_centered.ply")
    cameras_json = property(lambda self: self.result_dir / "cameras.json")
    viewpoints_json = property(lambda self: self.result_dir / "viewpoints.json")
    mobile_meta_json = property(lambda self: self.result_dir / "mobile_meta.json")

    def mobile_bins_ready(self) -> bool:
        return all((self.result_dir / f).exists() for f in MOBILE_BIN_FILES.values())


def now_iso() -> str:
    return datetime.now().isoformat(timespec="seconds")


def write_json_atomic(path: Path, data) -> None:
    """읽는 쪽(API 폴링)이 반쯤 쓰인 파일을 보지 않도록 임시 파일에 쓰고 교체한다."""
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(tmp, path)


def read_json(path: Path, default=None):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (FileNotFoundError, json.JSONDecodeError):
        return default


def write_status(
    layout: JobLayout,
    status: str,
    stage: str,
    progress: float,
    message: str = "",
) -> None:
    write_json_atomic(
        layout.status,
        {
            "job_id": layout.job_id,
            "status": status,
            "stage": stage,
            "progress": round(float(progress), 4),
            "message": message,
            "updated_at": now_iso(),
        },
    )
