"""학습 중 단계별 미리보기 (앱에서 학습 진행 상황을 3D 로 보여주기 위함).

gsplat 이 정해 둔 step 마다 train/ply/point_cloud_<step>.ply 를 저장하면 백그라운드 스레드가 받아서
  - SH 를 빼고 진한(불투명한) 가우시안 MAX_SPLATS 개만 남기고 (모바일 데이터 절약)
  - 최종 결과와 같은 좌표(SceneFrame)로 옮겨
result/preview/step_<step>.ply 로 저장하고 result/preview.json 을 갱신한다.
gsplat 원본(SH 포함, 단계마다 수백 MB)은 변환 후 지운다. 마지막 step 은 최종 결과라 건드리지 않는다.

미리보기가 실패해도 학습은 계속된다 (경고 로그만 남긴다).
"""

from __future__ import annotations

import re
import threading
from pathlib import Path

import numpy as np
from plyfile import PlyData

from .context import JobContext, log
from .frame import SceneFrame, light_vertex
from .layout import now_iso, write_json_atomic
from .orient import write_ply

FRACTIONS = (0.02, 0.05, 0.10, 0.20, 0.35, 0.50, 0.75)  # 전체 학습 대비. 초반에 모습이 크게 바뀌므로 앞쪽을 촘촘하게
MAX_SPLATS = 200_000  # 미리보기 1개 최대 약 11MB
POLL_SEC = 2.0

_PLY_SIZES = {"char": 1, "uchar": 1, "int8": 1, "uint8": 1, "short": 2, "ushort": 2, "int16": 2, "uint16": 2,
              "int": 4, "uint": 4, "int32": 4, "uint32": 4, "float": 4, "float32": 4, "double": 8, "float64": 8}


def preview_steps(base_total: int) -> list[int]:
    """simple_trainer --ply_steps 에 넣을 값. base_total 기준이며 steps_scaler 로 실제 학습 길이에 맞게 같이 줄어든다."""
    return sorted({max(1, int(f * base_total)) for f in FRACTIONS})


class LivePreview:
    """with LivePreview(...): 학습 실행  -> 학습하는 동안 미리보기를 만든다."""

    def __init__(self, ctx: JobContext, frame: SceneFrame, ply_dir: Path, total: int):
        self.ctx, self.frame, self.ply_dir, self.total = ctx, frame, ply_dir, total
        self.steps: list[dict] = []
        self._seen: set[int] = set()
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._loop, name="live-preview", daemon=True)

    def __enter__(self) -> "LivePreview":
        self.ctx.layout.preview_dir.mkdir(parents=True, exist_ok=True)
        self._thread.start()
        return self

    def __exit__(self, *exc) -> None:
        self._stop.set()
        self._thread.join()

    def _loop(self) -> None:
        while True:
            stopping = self._stop.wait(POLL_SEC)
            self._scan()  # 멈추기 직전에도 한 번 더 (마지막 미리보기를 놓치지 않도록)
            if stopping:
                return

    def _scan(self) -> None:
        for path in sorted(self.ply_dir.glob("point_cloud_*.ply"), key=_step_of):
            step = _step_of(path) + 1  # gsplat 은 0부터 센 step 으로 파일 이름을 짓는다
            if step in self._seen or step >= self.total or not _fully_written(path):
                continue
            self._seen.add(step)
            try:
                self._convert(path, step)
            except Exception as e:  # noqa: BLE001 - 미리보기 실패로 학습을 멈추지 않는다
                log(f"[경고] 미리보기 {step} 만들기 실패 (학습에는 영향 없음): {type(e).__name__}: {e}")

    def _convert(self, path: Path, step: int) -> None:
        layout = self.ctx.layout
        vertex = PlyData.read(str(path))["vertex"].data
        if len(vertex) > MAX_SPLATS:
            keep = np.argpartition(-vertex["opacity"], MAX_SPLATS)[:MAX_SPLATS]
            vertex = vertex[np.sort(keep)]
        light = self.frame.apply(light_vertex(vertex))
        out = layout.preview_ply(step)
        write_ply(light, out)
        path.unlink(missing_ok=True)

        self.steps.append({"step": step, "splat_count": int(len(light)), "size_mb": round(out.stat().st_size / 1e6, 1)})
        write_json_atomic(layout.preview_json, {
            "step": step,
            "total": self.total,
            "splat_count": int(len(light)),
            "steps": self.steps,
            "updated_at": now_iso(),
        })
        log(f"[INFO] 미리보기 {len(self.steps)}: step {step}/{self.total}, 가우시안 {len(light)}개")


def _step_of(path: Path) -> int:
    m = re.search(r"(\d+)", path.stem)
    return int(m.group(1)) if m else -1


def _fully_written(path: Path) -> bool:
    """gsplat 이 아직 쓰는 중인 파일은 건너뛴다: 헤더의 점 개수 x 한 점 크기만큼 다 써졌는지 본다 (binary PLY)."""
    try:
        with path.open("rb") as f:
            head = f.read(16384)
        end = head.find(b"end_header\n")
        if end < 0:
            return False
        count = stride = 0
        for line in head[:end].decode("ascii", "replace").splitlines():
            parts = line.split()
            if parts[:2] == ["element", "vertex"]:
                count = int(parts[2])
            elif len(parts) == 3 and parts[0] == "property":
                stride += _PLY_SIZES.get(parts[1], 4)
        return count > 0 and path.stat().st_size >= end + len(b"end_header\n") + count * stride
    except (OSError, ValueError):
        return False
