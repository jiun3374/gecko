"""학습 결과 -> result/ (전체 PLY, 앱용 가벼운 PLY, cameras.json).

좌표(중심 이동, align 이면 +Y 위 표준 정렬)는 학습기가 학습 전에 정해 둔 SceneFrame 을 그대로 쓴다 (pipeline/frame.py).
그래야 학습 중 미리보기와 최종 결과가 같은 좌표가 된다.

옛 Unity 뷰어용 파일(*.bytes, mobile_meta.json, viewpoints.json)은 앱이 GaussianSplats3D 로 바뀌어 더 이상 만들지 않는다.
"""

from __future__ import annotations

import numpy as np
from plyfile import PlyData, PlyElement

from .cleanup import clean_splats
from .context import JobContext, log
from .frame import compute_frame, light_vertex
from .orient import COORDINATE_VERSION
from .trainers import TrainResult


def run_export(ctx: JobContext, result: TrainResult) -> None:
    layout = ctx.layout
    layout.result_dir.mkdir(parents=True, exist_ok=True)  # 학습 중 미리보기/cameras.json 이 이미 있을 수 있다

    ctx.status("exporting", 0.91, "PLY 정리 중")
    vertex = PlyData.read(str(result.ply))["vertex"].data

    if ctx.cfg.clean:
        ctx.status("exporting", 0.92, "잡티 정리 중")
        keep, stats = clean_splats(vertex, result.cameras)
        vertex = vertex[keep]
        ctx.report["cleanup"] = stats
        log(f"[INFO] 잡티 정리: {stats}")

    frame = result.frame
    if frame is None:  # 학습기가 미리 정하지 않았으면 예전처럼 결과 가우시안의 중앙값을 중심으로
        xyz = np.stack([vertex["x"], vertex["y"], vertex["z"]], axis=1)
        frame = compute_frame(result.cameras, xyz, ctx.cfg.align)
    if frame.rotation is not None:
        ctx.status("exporting", 0.94, "PLY 방향 정렬 중")
    vertex = frame.apply(vertex)

    PlyData([PlyElement.describe(vertex, "vertex")], text=False).write(str(layout.centered_ply))
    PlyData([PlyElement.describe(light_vertex(vertex), "vertex")], text=False).write(str(layout.light_ply))
    result.ply.unlink()  # 학습기 원본은 더 이상 필요 없다 (centered 가 같은 내용 + 좌표 정리)
    log(f"[INFO] center={frame.center.round(4).tolist()} splats={len(vertex)}")

    ctx.status("exporting", 0.96, "카메라 정보 생성 중")
    state = frame.save(layout)
    if state is not None:
        log(f"[INFO] PLY 정렬: 원래 위쪽 {np.round(state['up_before'], 3).tolist()} -> +Y")

    ctx.report["result"] = {
        "splat_count": int(len(vertex)),
        "camera_count": len(frame.cameras),
        "center_offset": frame.center.tolist(),
        "coordinate_version": COORDINATE_VERSION if state is not None else 1,
        "ply_size_mb": round(layout.centered_ply.stat().st_size / 1e6, 1),
        "light_ply_size_mb": round(layout.light_ply.stat().st_size / 1e6, 1),
    }
