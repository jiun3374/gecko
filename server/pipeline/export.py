"""학습 결과 -> result/ (원본/중심정렬 PLY, cameras.json, viewpoints.json, 모바일 바이너리)."""

from __future__ import annotations

import json
import math
import re
import shutil

import numpy as np
from plyfile import PlyData, PlyElement

from .cleanup import clean_splats
from .context import JobContext, log
from .mobile_bins import write_mobile_bins
from .trainers import CameraPose, TrainResult

MAX_VIEWPOINTS = 24
MIN_VIEWPOINT_DIST = 0.05


def run_export(ctx: JobContext, result: TrainResult) -> None:
    layout = ctx.layout
    shutil.rmtree(layout.result_dir, ignore_errors=True)
    layout.result_dir.mkdir(parents=True)

    ctx.status("exporting", 0.91, "PLY 정리 중")
    shutil.move(str(result.ply), layout.raw_ply)
    ply = PlyData.read(str(layout.raw_ply))
    vertex = ply["vertex"].data

    if ctx.cfg.clean:  # 원본(point_cloud.ply)은 그대로 두고, 앱에 나가는 centered/bytes 에만 적용
        ctx.status("exporting", 0.92, "잡티 정리 중")
        keep, stats = clean_splats(vertex, result.cameras)
        vertex = vertex[keep]
        ctx.report["cleanup"] = stats
        log(f"[INFO] 잡티 정리: {stats}")

    # 중심 정렬: 평균은 멀리 떨어진 floater 에 끌려가므로 중앙값 사용
    xyz = np.stack([vertex["x"], vertex["y"], vertex["z"]], axis=1).astype(np.float64)
    center = np.median(xyz, axis=0)
    for i, k in enumerate("xyz"):
        vertex[k] = (xyz[:, i] - center[i]).astype(vertex.dtype[k])
    PlyData([PlyElement.describe(vertex, "vertex")], text=False).write(str(layout.centered_ply))
    log(f"[INFO] center={center.round(4).tolist()} splats={len(vertex)}")

    ctx.status("exporting", 0.94, "모바일용 바이너리 파일 생성 중")
    mobile_meta = write_mobile_bins(vertex, layout.result_dir)

    ctx.status("exporting", 0.97, "카메라 정보 생성 중")
    cameras = _cameras_json(result.cameras, center)
    layout.cameras_json.write_text(json.dumps(cameras, ensure_ascii=False, indent=2), encoding="utf-8")
    layout.viewpoints_json.write_text(json.dumps(_viewpoints(cameras), ensure_ascii=False, indent=2), encoding="utf-8")

    ctx.report["result"] = {
        "splat_count": mobile_meta["splat_count"],
        "camera_count": len(cameras),
        "center_offset": center.tolist(),
        "ply_size_mb": round(layout.centered_ply.stat().st_size / 1e6, 1),
    }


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


def _viewpoints(cameras: list[dict]) -> dict:
    """Unity 이동 시점 후보: 촬영 경로에서 고르게 최대 24개."""
    step = max(1, len(cameras) // MAX_VIEWPOINTS)
    picked, last = [], None
    for cam in cameras[::step]:
        pos = np.asarray(cam["position"])
        if last is not None and np.linalg.norm(pos - last) < MIN_VIEWPOINT_DIST:
            continue
        picked.append(cam)
        last = pos
        if len(picked) >= MAX_VIEWPOINTS:
            break
    return {
        "coordinate_space": "bytes_centered_ply_local",
        "description": "Unity movement viewpoints generated from camera positions. Use position as localPosition and LookAt target.",
        "target": [0.0, 0.0, 0.0],
        "up": [0.0, 1.0, 0.0],
        "viewpoints": [
            {"id": i, "name": c["img_name"], "position": c["position"], "target": [0.0, 0.0, 0.0]}
            for i, c in enumerate(picked)
        ],
    }
