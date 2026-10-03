"""결과물 PLY 의 좌표계와 앱용 형식. 내보내기(export)와 학습 중 미리보기(preview)가 같이 쓴다.

좌표 = 학습기 좌표 - 중심 -> (align 이면) 표준 정렬 회전.
학습 전에 한 번 정해 두면 학습 중 미리보기와 최종 결과가 같은 좌표가 되어 /views 의 시점을 그대로 쓸 수 있다.
  중심 = COLMAP 3D 점의 중앙값 (중앙값이라 멀리 떨어진 점에 끌려가지 않는다)
  회전 = 촬영 카메라 방향으로 추정 (pipeline/orient.py). 카메라만 보므로 학습 전에도 최종과 같은 값이 나온다
"""

from __future__ import annotations

import json
import math
import re
from dataclasses import dataclass
from typing import TYPE_CHECKING

import numpy as np

from .layout import JobLayout
from .orient import estimate_rotation, rotate_cameras, rotate_vertex, save_state

if TYPE_CHECKING:  # trainers 패키지는 import 하지 않는다 (trainers -> preview -> frame 순환 방지)
    from .trainers.base import CameraPose

# 앱 뷰어(GaussianSplats3D)가 읽는 필드. SH(f_rest_*)는 읽지 않으므로 빼면 크기가 약 1/4 이 된다.
LIGHT_FIELDS = ("x", "y", "z", "f_dc_0", "f_dc_1", "f_dc_2", "opacity",
                "scale_0", "scale_1", "scale_2", "rot_0", "rot_1", "rot_2", "rot_3")


@dataclass
class SceneFrame:
    center: np.ndarray  # 학습기 좌표에서 뺄 중심
    rotation: np.ndarray | None  # 표준 정렬 회전 (None = 정렬 안 함)
    cameras: list[dict]  # cameras.json 내용 (중심 이동 + 회전 후)
    cameras_before: list[dict]  # 회전 전 (orientation.json 의 up_before 계산용)

    def apply(self, vertex: np.ndarray) -> np.ndarray:
        """학습기 좌표의 PLY vertex -> 결과물 좌표."""
        out = vertex.copy()
        for i, k in enumerate("xyz"):
            out[k] = (vertex[k].astype(np.float64) - self.center[i]).astype(vertex.dtype[k])
        return rotate_vertex(out, self.rotation) if self.rotation is not None else out

    def save(self, layout: JobLayout) -> dict | None:
        """cameras.json + orientation.json. 반환: 정렬 상태 (정렬 안 했으면 None)."""
        layout.cameras_json.write_text(json.dumps(self.cameras, ensure_ascii=False, indent=2), encoding="utf-8")
        if self.rotation is None:
            layout.orientation_json.unlink(missing_ok=True)
            return None
        return save_state(layout, self.rotation, self.cameras_before)


def compute_frame(cameras: list[CameraPose], points: np.ndarray, align: bool) -> SceneFrame:
    """points: 중심을 정할 학습기 좌표의 점들 (COLMAP 3D 점, 없으면 결과 가우시안)."""
    center = np.median(np.asarray(points, dtype=np.float64).reshape(-1, 3), axis=0)
    before = _cameras_json(cameras, center)
    if not align:
        return SceneFrame(center, None, before, before)
    rotation = estimate_rotation(before)
    return SceneFrame(center, rotation, rotate_cameras(before, rotation), before)


def light_vertex(vertex: np.ndarray) -> np.ndarray:
    light = np.empty(len(vertex), dtype=[(k, "<f4") for k in LIGHT_FIELDS])
    for k in LIGHT_FIELDS:
        light[k] = vertex[k]
    return light


def _sort_key(name: str):
    nums = re.findall(r"\d+", name)
    return (int(nums[-1]) if nums else math.inf, name)


def _cameras_json(cameras: list[CameraPose], center: np.ndarray) -> list[dict]:
    """기존 Unity 뷰어가 읽던 형식 유지: 중심 정렬된 PLY 좌표계, rotation = camera-to-world 3x3 (OpenCV 축)."""
    out = []
    for i, cam in enumerate(sorted(cameras, key=lambda c: _sort_key(c.name))):
        pos = cam.c2w[:3, 3] - center
        out.append(
            {
                "id": i,
                "img_name": cam.name.rsplit(".", 1)[0],
                "width": cam.width,
                "height": cam.height,
                "position": [float(v) for v in pos],
                "rotation": cam.c2w[:3, :3].astype(float).tolist(),
                "fy": cam.fy,
                "fx": cam.fx,
                "cx": cam.cx,
                "cy": cam.cy,
            }
        )
    return out
