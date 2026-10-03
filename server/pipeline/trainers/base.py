from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
from typing import TYPE_CHECKING

import numpy as np

if TYPE_CHECKING:
    from ..frame import SceneFrame


@dataclass
class CameraPose:
    """학습 결과 PLY와 같은 좌표계의 카메라 (OpenCV 규약 camera-to-world)."""

    name: str
    width: int
    height: int
    fx: float
    fy: float
    cx: float
    cy: float
    c2w: np.ndarray  # (4, 4)


@dataclass
class TrainResult:
    ply: Path
    cameras: list[CameraPose]
    stats: dict = field(default_factory=dict)
    frame: SceneFrame | None = None  # 학습 전에 정한 결과물 좌표 (없으면 내보내기에서 결과 가우시안으로 정한다)
