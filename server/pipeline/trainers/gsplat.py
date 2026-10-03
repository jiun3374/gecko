"""gsplat simple_trainer 래퍼."""

from __future__ import annotations

import json
import os
import re
import shutil
import sys
from contextlib import nullcontext
from pathlib import Path

import numpy as np

from ..context import JobContext, PipelineError, log, run_with_progress
from ..frame import compute_frame
from ..preview import LivePreview, preview_steps
from .base import CameraPose, TrainResult

GSPLAT_EXAMPLES = Path(os.environ.get("GSPLAT_EXAMPLES", "/opt/gsplat/examples"))
BASE_STEPS = 30_000  # simple_trainer 의 기본 스케줄 (densify/opacity reset 등이 이 길이 기준)
NEVER = "1000000000"


def train(ctx: JobContext) -> TrainResult:
    cfg, layout = ctx.cfg, ctx.layout
    out = layout.train_dir
    shutil.rmtree(out, ignore_errors=True)

    # iterations 만 바꾸면 densify/opacity reset 스케줄이 30k 기준으로 남아 품질이 망가진다.
    # steps_scaler 로 전체 스케줄을 같은 비율로 줄인다. (+0.5 는 int() 내림 오차 보정)
    iterations = max(500, cfg.iterations)
    scaler = (iterations + 0.5) / BASE_STEPS
    total = int(BASE_STEPS * scaler)  # simple_trainer 가 실제로 도는 step 수 (max_steps 와 같은 계산)
    test_every = "8" if cfg.evaluate else NEVER
    if cfg.strategy not in ("default", "mcmc"):
        raise PipelineError(f"지원하지 않는 strategy: {cfg.strategy} (default, mcmc)")

    # 결과물 좌표를 학습 전에 정하고 cameras.json 을 미리 써 둔다 -> 학습 중 미리보기와 /views 가 최종 결과와 같은 좌표
    cameras, points = _parse_scene(layout.scene_dir, test_every)
    frame = compute_frame(cameras, points, cfg.align)
    frame.save(layout)
    ply_steps = [*preview_steps(BASE_STEPS), BASE_STEPS] if cfg.preview else [BASE_STEPS]

    # mcmc 프리셋은 simple_trainer 안에 권장값(init_opa 0.5, opacity/scale_reg 0.01 등)이 이미 들어 있다
    cmd = [
        sys.executable, str(GSPLAT_EXAMPLES / "simple_trainer.py"), cfg.strategy,
        "--data_dir", str(layout.scene_dir),
        "--data_factor", "1",  # 해상도는 전처리에서 이미 max_image_size 로 맞췄다
        "--result_dir", str(out),
        "--steps_scaler", f"{scaler:.8f}",
        "--test_every", test_every,
        "--eval_steps", str(BASE_STEPS) if cfg.evaluate else NEVER,
        "--save_steps", str(BASE_STEPS),
        "--ply_steps", *map(str, ply_steps),
        "--save_ply",
        "--antialiased",
        "--disable_viewer",
        "--disable_video",
    ]
    if cfg.strategy == "mcmc":
        cmd += ["--strategy.cap-max", str(cfg.cap_max)]
    if cfg.depth_loss:
        cmd += ["--depth_loss"]
    if cfg.exposure_fix:
        # 밝기 보정은 학습 사진마다 색을 따로 맞추므로, 평가 때는 색 보정 후 점수(cc_psnr)도 같이 남긴다
        cmd += ["--post_processing", "bilateral_grid", "--use_color_correction_metric"]

    def on_progress(done: int, total: int) -> None:
        ctx.status("training", 0.35 + 0.55 * done / max(total, 1), f"gsplat 학습 중 ({done}/{total})", throttle=2.0)

    extras = [name for name, on in (("depth", cfg.depth_loss), ("exposure", cfg.exposure_fix)) if on]
    ctx.status("training", 0.35, f"gsplat 학습 시작 ({iterations} steps, {'+'.join([cfg.strategy, *extras])})")
    with LivePreview(ctx, frame, out / "ply", total) if cfg.preview else nullcontext():
        run_with_progress(cmd, on_progress)

    plys = sorted((out / "ply").glob("point_cloud_*.ply"), key=_step_of)
    if not plys:
        raise PipelineError("학습은 끝났지만 PLY가 생성되지 않았습니다.")
    ply = plys[-1]

    stats = _read_stats(out / "stats")
    if not cfg.keep_checkpoints:
        shutil.rmtree(out / "ckpts", ignore_errors=True)
    for old in plys[:-1]:
        old.unlink()

    return TrainResult(ply=ply, cameras=cameras, stats=stats, frame=frame)


def _step_of(p: Path) -> int:
    m = re.search(r"(\d+)", p.stem)
    return int(m.group(1)) if m else -1


def _read_stats(stats_dir: Path) -> dict:
    result = {}
    for prefix, key in (("train_step", "train"), ("val_step", "val")):
        files = sorted(stats_dir.glob(f"{prefix}*.json"), key=_step_of)
        if files:
            result[key] = json.loads(files[-1].read_text())
    log(f"[INFO] 학습 통계: {result}")
    return result


def _parse_scene(scene_dir: Path, test_every: str) -> tuple[list[CameraPose], np.ndarray]:
    """(카메라, COLMAP 3D 점) - 둘 다 학습기 좌표.

    simple_trainer 는 normalize_world_space=True 로 월드 좌표를 회전/스케일/이동한 뒤 학습하고,
    PLY 도 그 좌표계로 저장한다. COLMAP 원본 포즈가 아니라 같은 Parser 로 변환된 포즈를 써야 PLY와 맞는다."""
    sys.path.insert(0, str(GSPLAT_EXAMPLES))
    from datasets.colmap import Parser  # type: ignore

    parser = Parser(data_dir=str(scene_dir), factor=1, normalize=True, test_every=int(test_every), load_exposure=False)
    cameras = []
    for i, name in enumerate(parser.image_names):
        cid = parser.camera_ids[i]
        K = parser.Ks_dict[cid]
        w, h = parser.imsize_dict[cid]
        cameras.append(
            CameraPose(
                name=name,
                width=int(w),
                height=int(h),
                fx=float(K[0, 0]),
                fy=float(K[1, 1]),
                cx=float(K[0, 2]),
                cy=float(K[1, 2]),
                c2w=parser.camtoworlds[i],
            )
        )
    points = getattr(parser, "points", None)
    points = np.asarray(points if points is not None else [], dtype=np.float64)
    if points.size < 3:  # 3D 점이 없으면 카메라 위치들의 중앙값을 중심으로
        points = np.array([c.c2w[:3, 3] for c in cameras])
    return cameras, points
