"""시점별 품질: 학습 결과를 촬영 위치마다 그려서 원본 사진과 비교(PSNR)하고, 원본 선명도도 같이 남긴다.

/views 가 이 값으로 깨진 시점을 경로에서 빼고, 가장 잘 나온 시점을 시작 위치로 고른다.
PLY 와 cameras.json 은 항상 같이 회전하므로 PLY 정렬 전/후 결과가 같다.

컨테이너 안에서 실행한다 (GPU, gsplat 필요).
  - 새 작업: 파이프라인 마지막에 자동 실행
  - 옛 작업: bash scripts/score_views.sh <job_id> | all   (= python -m pipeline.quality <job_dir>)

result/view_quality.json
  {"version": 1, "render_long_side": 800, "median_psnr": 30.1,
   "views": {"00001": {"psnr": 31.2, "sharpness": 120.5, "holdout": false}, ...}}
  holdout: evaluate 옵션으로 학습에서 뺀 사진 (처음 보는 시점이라 PSNR 이 원래 낮다)
"""

from __future__ import annotations

import sys
import time
from pathlib import Path

import numpy as np

from .context import PipelineError, log
from .layout import JobLayout, now_iso, read_json, write_json_atomic

RENDER_LONG_SIDE = 800  # 비교 해상도 (긴 변). 순위만 보면 되므로 작게 그려 빠르게
TEST_EVERY = 8  # gsplat simple_trainer --test_every (pipeline/trainers/gsplat.py)


def compute(layout: JobLayout) -> dict:
    import cv2
    import torch
    from gsplat import rasterization
    from plyfile import PlyData

    from .preprocess import sharpness

    cameras = read_json(layout.cameras_json)
    if not cameras:
        raise PipelineError("cameras.json 이 없습니다")
    images = {p.stem: p for p in (layout.scene_dir / "images").iterdir() if p.is_file()}
    if not images:
        raise PipelineError("학습 이미지(scene/images)가 없습니다")

    meta = read_json(layout.meta, {}) or {}
    evaluate = str(meta.get("evaluate", "")).lower() in {"1", "true", "yes", "on"}
    names = sorted(c["img_name"] for c in cameras)  # gsplat Parser 와 같은 순서 -> i % 8 == 0 이 평가용
    holdout = {n for i, n in enumerate(names) if evaluate and i % TEST_EVERY == 0}

    v = PlyData.read(str(layout.centered_ply))["vertex"].data
    dev = "cuda"

    def cols(keys):
        return torch.from_numpy(np.stack([np.asarray(v[k], np.float32) for k in keys], axis=1)).to(dev)

    means = cols(("x", "y", "z"))
    quats = torch.nn.functional.normalize(cols(("rot_0", "rot_1", "rot_2", "rot_3")), dim=-1)
    scales = torch.exp(cols(("scale_0", "scale_1", "scale_2")))
    opacities = torch.sigmoid(cols(("opacity",))[:, 0])
    n_rest = sum(1 for k in v.dtype.names if k.startswith("f_rest_"))
    k = n_rest // 3
    sh_degree = {0: 0, 3: 1, 8: 2, 15: 3}[k]
    colors = cols(("f_dc_0", "f_dc_1", "f_dc_2"))[:, None, :]
    if k:  # PLY 는 채널 우선 (N, 3, k) -> gsplat 은 (N, k, 3)
        rest = cols([f"f_rest_{j}" for j in range(n_rest)]).reshape(-1, 3, k).transpose(1, 2)
        colors = torch.cat([colors, rest], dim=1)

    views = {}
    t0 = time.monotonic()
    for cam in cameras:
        name = cam["img_name"]
        path = images.get(name)
        if path is None:
            continue
        gt = cv2.imread(str(path), cv2.IMREAD_COLOR)
        if gt is None:
            continue
        h0, w0 = gt.shape[:2]
        s = min(1.0, RENDER_LONG_SIDE / max(w0, h0))
        w, h = max(1, round(w0 * s)), max(1, round(h0 * s))
        sx, sy = w / cam["width"], h / cam["height"]  # cameras.json 의 내부값은 scene/images 해상도 기준
        K = torch.tensor([[cam["fx"] * sx, 0, cam["cx"] * sx], [0, cam["fy"] * sy, cam["cy"] * sy], [0, 0, 1]],
                         dtype=torch.float32, device=dev)
        c2w = np.eye(4)
        c2w[:3, :3], c2w[:3, 3] = np.asarray(cam["rotation"]), np.asarray(cam["position"])
        viewmat = torch.from_numpy(np.linalg.inv(c2w)).float().to(dev)
        with torch.no_grad():
            render, _, _ = rasterization(
                means, quats, scales, opacities, colors, viewmat[None], K[None], w, h,
                sh_degree=sh_degree, rasterize_mode="antialiased",  # 학습 때와 같은 방식 (--antialiased)
            )
        pred = render[0].clamp(0, 1).cpu().numpy()
        small = cv2.resize(gt, (w, h), interpolation=cv2.INTER_AREA)
        target = cv2.cvtColor(small, cv2.COLOR_BGR2RGB).astype(np.float32) / 255.0
        mse = float(np.mean((pred - target) ** 2))
        views[name] = {
            "psnr": round(-10 * np.log10(max(mse, 1e-10)), 2),
            "sharpness": round(sharpness(cv2.cvtColor(gt, cv2.COLOR_BGR2GRAY)), 1),
            "holdout": name in holdout,
        }
    if not views:
        raise PipelineError("비교할 수 있는 촬영 시점이 없습니다")

    train_psnr = [x["psnr"] for x in views.values() if not x["holdout"]] or [x["psnr"] for x in views.values()]
    result = {
        "version": 1,
        "render_long_side": RENDER_LONG_SIDE,
        "median_psnr": round(float(np.median(train_psnr)), 2),
        "view_count": len(views),
        "seconds": round(time.monotonic() - t0, 1),
        "created_at": now_iso(),
        "views": views,
    }
    write_json_atomic(layout.quality_json, result)
    log(f"[INFO] 시점별 품질: {len(views)}장, PSNR 중앙값 {result['median_psnr']}, {result['seconds']}s")
    return result


def main() -> None:
    if len(sys.argv) != 2:
        print("사용법: python -m pipeline.quality <job_dir>")
        sys.exit(2)
    try:
        compute(JobLayout(Path(sys.argv[1]).resolve()))
    except PipelineError as e:
        print(f"[실패] {e}")
        sys.exit(1)


if __name__ == "__main__":
    main()
