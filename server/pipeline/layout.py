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
    point_cloud_centered.ply / point_cloud_light.ply / cameras.json
    orientation.json   PLY 표준 정렬(+Y 위)을 적용했으면 그 회전 (없으면 학습기 좌표 그대로)
    view_quality.json  촬영 시점별 품질 (PSNR, 선명도)
    preview.json       학습 중 미리보기 상태 (최신 step, 단계 목록)
    preview/           학습 중 단계별 미리보기 PLY (step_<step>.ply, 앱용 가벼운 형식)
  cameras.json / orientation.json 은 학습 시작 전에 미리 써 둔다 (학습 중에도 /views 가 응답하도록)
"""

from __future__ import annotations

import json
import os
import threading
import time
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
    centered_ply = property(lambda self: self.result_dir / "point_cloud_centered.ply")  # 전체 (SH 포함)
    light_ply = property(lambda self: self.result_dir / "point_cloud_light.ply")  # 앱용 (SH 제외, 약 1/4 크기)

    def app_ply(self) -> Path:
        """앱에 보낼 PLY. 가벼운 버전이 없는 옛 job 은 전체 버전."""
        return self.light_ply if self.light_ply.exists() else self.centered_ply
    cameras_json = property(lambda self: self.result_dir / "cameras.json")
    orientation_json = property(lambda self: self.result_dir / "orientation.json")  # PLY 표준 정렬 상태 (pipeline/orient.py)
    quality_json = property(lambda self: self.result_dir / "view_quality.json")  # 시점별 품질 (pipeline/quality.py)
    preview_json = property(lambda self: self.result_dir / "preview.json")  # 학습 중 미리보기 상태 (pipeline/preview.py)
    preview_dir = property(lambda self: self.result_dir / "preview")

    def preview_ply(self, step: int) -> Path:
        return self.preview_dir / f"step_{int(step):06d}.ply"
    viewpoints_json = property(lambda self: self.result_dir / "viewpoints.json")
    mobile_meta_json = property(lambda self: self.result_dir / "mobile_meta.json")

    def mobile_bins_ready(self) -> bool:
        return all((self.result_dir / f).exists() for f in MOBILE_BIN_FILES.values())


def now_iso() -> str:
    return datetime.now().isoformat(timespec="seconds")


def write_json_atomic(path: Path, data) -> None:
    """읽는 쪽(API 폴링)이 반쯤 쓰인 파일을 보지 않도록 임시 파일에 쓰고 교체한다.

    - 임시 파일 이름에 프로세스/스레드를 붙여 동시에 쓰는 쪽끼리 겹치지 않게 한다.
    - Windows 파일시스템에서는 누가 읽는 순간 교체가 거부될 수 있어 잠깐 기다렸다 다시 시도한다.
    """
    tmp = path.with_name(f"{path.name}.{os.getpid()}.{threading.get_ident()}.tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    for attempt in range(20):
        try:
            os.replace(tmp, path)
            return
        except PermissionError:
            if attempt == 19:
                tmp.unlink(missing_ok=True)
                raise
            time.sleep(0.05)


def read_json(path: Path, default=None):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):  # 없음, 교체 중 잠김 등은 "아직 없음"으로 본다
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
