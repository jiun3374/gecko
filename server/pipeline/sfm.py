"""COLMAP SfM: 특징점 추출/매칭(GPU) -> mapper -> undistort -> scene/ (학습기 입력)."""

from __future__ import annotations

import os
import re
import shutil
import struct
import subprocess
from functools import lru_cache
from pathlib import Path

from .context import JobContext, PipelineError, log, run

STAGE = "preprocessing"  # 기존 Flutter 화면과 맞추기 위해 SfM도 preprocessing 단계로 보고한다


@lru_cache(maxsize=None)
def _help(command: str) -> str:
    proc = subprocess.run(["colmap", command, "-h"], capture_output=True, text=True)
    return proc.stdout + proc.stderr


def _supported(command: str, *options: str) -> list[str]:
    """COLMAP 버전마다 옵션 이름이 달라서, 설치된 colmap이 아는 옵션만 넘긴다. options = (이름, 값, 이름, 값...)"""
    args = []
    for name, value in zip(options[::2], options[1::2]):
        if f"--{name}" in _help(command):
            args += [f"--{name}", value]
        else:
            log(f"[INFO] colmap {command}: {name} 옵션 없음, 생략")
    return args


def _gpu_args(command: str, new: str, old: str, use_gpu: bool) -> list[str]:
    """COLMAP 3.12+ 에서 SiftExtraction/SiftMatching.use_gpu 가 FeatureExtraction/FeatureMatching 으로 바뀌었다."""
    prefix = new if f"--{new}.use_gpu" in _help(command) else old
    return [f"--{prefix}.use_gpu", "1" if use_gpu else "0"]


def _num_registered(model_dir: Path) -> int:
    with (model_dir / "images.bin").open("rb") as f:
        return struct.unpack("<Q", f.read(8))[0]


def _models(sparse: Path) -> list[Path]:
    return [d for d in sparse.iterdir() if (d / "images.bin").exists()]


GLOMAP_MIN_RATIO = 0.8  # GLOMAP 결과가 이보다 적게 등록하면 COLMAP 으로 다시 돌려 더 나은 쪽을 쓴다


def _run_mapper(ctx: JobContext, db: Path, sparse: Path, n_images: int) -> str:
    """카메라 위치 계산. GLOMAP(전역, 빠름)을 먼저 쓰고 실패/저조하면 COLMAP(점진적)으로 재시도. 쓴 mapper 이름 반환."""
    frames = str(ctx.layout.frames_dir)
    colmap_cmd = [
        "colmap", "mapper", "--database_path", str(db), "--image_path", frames, "--output_path", str(sparse),
        # 전역 BA 수렴 기준 완화: 품질 차이는 거의 없고 mapper가 크게 빨라진다
        *_supported("mapper", "Mapper.ba_global_function_tolerance", "0.000001"),
    ]

    glomap_ok = False
    if ctx.cfg.mapper == "glomap":
        if shutil.which("glomap") is None:
            log("[INFO] glomap 이 설치되지 않은 이미지 -> COLMAP mapper 사용")
        else:
            ctx.status(STAGE, 0.28, "카메라 위치 계산 중 (GLOMAP)")
            try:
                run(["glomap", "mapper", "--database_path", str(db), "--image_path", frames, "--output_path", str(sparse)])
                models = _models(sparse)
                best = max(map(_num_registered, models), default=0)
                glomap_ok = best >= n_images * GLOMAP_MIN_RATIO
                if not glomap_ok:
                    ctx.warn(f"GLOMAP 이 {best}/{n_images}장만 위치 계산 -> COLMAP 으로 재시도")
            except PipelineError as e:
                ctx.warn(f"GLOMAP 실패 -> COLMAP 으로 재시도 ({e})")
    if glomap_ok:
        return "glomap"

    glomap_sparse = sparse.parent / "sparse_glomap"
    if _models(sparse):  # 저조했던 GLOMAP 결과는 비교용으로 옆에 치워둔다
        shutil.rmtree(glomap_sparse, ignore_errors=True)
        sparse.rename(glomap_sparse)
        sparse.mkdir()
    ctx.status(STAGE, 0.28, "카메라 위치 계산 중 (COLMAP)")
    try:
        run(colmap_cmd)
    except PipelineError:
        if not glomap_sparse.exists():
            raise
    if glomap_sparse.exists():  # 둘 다 있으면 더 많이 등록한 쪽을 쓴다
        colmap_best = max(map(_num_registered, _models(sparse)), default=0)
        glomap_best = max(map(_num_registered, _models(glomap_sparse)), default=0)
        if glomap_best > colmap_best:
            shutil.rmtree(sparse)
            glomap_sparse.rename(sparse)
            return "glomap"
        shutil.rmtree(glomap_sparse)
    if not _models(sparse):
        raise PipelineError("카메라 위치를 하나도 계산하지 못했습니다. 이미지끼리 충분히 겹치게 촬영하세요.")
    return "colmap"


def run_sfm(ctx: JobContext) -> None:
    cfg, layout = ctx.cfg, ctx.layout
    shutil.rmtree(layout.colmap_dir, ignore_errors=True)
    shutil.rmtree(layout.scene_dir, ignore_errors=True)
    sparse = layout.colmap_dir / "sparse"
    sparse.mkdir(parents=True)
    db = layout.colmap_dir / "database.db"

    n_images = ctx.report["input"]["frame_count"]
    single_camera = ctx.report["input"].get("single_camera", True)

    # ---- 1. 특징점 추출 ----
    ctx.status(STAGE, 0.15, f"COLMAP 특징점 추출 중 ({n_images}장)")
    use_gpu = cfg.colmap_use_gpu

    def extract(gpu: bool) -> None:
        db.unlink(missing_ok=True)
        run(
            [
                "colmap", "feature_extractor",
                "--database_path", str(db),
                "--image_path", str(layout.frames_dir),
                "--ImageReader.single_camera", "1" if single_camera else "0",
                "--ImageReader.camera_model", "OPENCV" if single_camera else "SIMPLE_RADIAL",
                *_gpu_args("feature_extractor", "FeatureExtraction", "SiftExtraction", gpu),
            ]
        )

    try:
        extract(use_gpu)
    except PipelineError:
        if not use_gpu:
            raise
        ctx.warn("COLMAP GPU 특징점 추출 실패 -> CPU로 재시도 (COLMAP이 CUDA 빌드인지 확인하세요)")
        use_gpu = False
        extract(False)

    # ---- 2. 매칭 ----
    # 영상: 프레임이 많으면 앞뒤 프레임끼리만 (sequential).
    # 사진: 순서가 없으므로 모든 쌍 (exhaustive). fast_matching 이면 많을 때 비슷한 사진끼리만 (vocab tree).
    vocab_tree = os.environ.get("VOCAB_TREE_PATH", "")
    if cfg.input_mode == "images":
        use_vocab = cfg.fast_matching and n_images >= cfg.vocab_tree_min and Path(vocab_tree).is_file()
        if cfg.fast_matching and n_images >= cfg.vocab_tree_min and not use_vocab:
            log("[INFO] vocab tree 파일 없음 -> exhaustive 매칭")
        matcher = "vocab_tree_matcher" if use_vocab else "exhaustive_matcher"
    else:
        matcher = "exhaustive_matcher" if n_images <= cfg.exhaustive_limit else "sequential_matcher"
    ctx.status(STAGE, 0.22, f"COLMAP 특징점 매칭 중 ({matcher.rsplit('_', 1)[0]})")
    match_cmd = ["colmap", matcher, "--database_path", str(db), *_gpu_args(matcher, "FeatureMatching", "SiftMatching", use_gpu)]
    if matcher == "sequential_matcher":
        match_cmd += _supported(matcher, "SequentialMatching.overlap", "20", "SequentialMatching.quadratic_overlap", "1")
    elif matcher == "vocab_tree_matcher":
        # 사진마다 비슷한 사진 상위 N장과만 매칭. 전체의 약 1/4 (최소 50장)
        num_images = str(max(50, n_images // 4))
        match_cmd += ["--VocabTreeMatching.vocab_tree_path", vocab_tree,
                      *_supported(matcher, "VocabTreeMatching.num_images", num_images)]
    run(match_cmd)

    # ---- 3. 카메라 포즈 복원 ----
    mapper = _run_mapper(ctx, db, sparse, n_images)
    models = _models(sparse)
    best = max(models, key=_num_registered)
    registered = _num_registered(best)
    log(f"[INFO] mapper={mapper}, sparse 모델 {len(models)}개, 선택: {best.name} ({registered}장)")

    # ---- 4. 왜곡 보정 -> scene/ ----
    ctx.status(STAGE, 0.33, "이미지 왜곡 보정 중")
    run(
        [
            "colmap", "image_undistorter",
            "--image_path", str(layout.frames_dir),
            "--input_path", str(best),
            "--output_path", str(layout.scene_dir),
            "--output_type", "COLMAP",
        ]
    )
    scene_sparse = layout.scene_dir / "sparse"
    model0 = scene_sparse / "0"
    model0.mkdir()
    for f in scene_sparse.iterdir():
        if f.is_file():
            f.rename(model0 / f.name)

    stats = _analyze(model0)
    ratio = registered / max(n_images, 1)
    # mapper 는 초반에 실패한 2~6장짜리 조각을 남기기도 한다. 그런 찌꺼기는 빼고,
    # 가장 큰 조각에 없는 이미지로 이루어진 "의미 있는 크기"의 조각만 끊김으로 본다
    min_piece = max(10, int(n_images * 0.1))
    fragments = 1 + sum(1 for m in models if m != best and _num_registered(m) >= min_piece) if registered < n_images else 1
    ctx.report["sfm"] = {
        "gpu": use_gpu,
        "matcher": matcher,
        "mapper": mapper,
        "models_found": fragments,
        "models_raw": len(models),
        "registered_images": registered,
        "total_images": n_images,
        "registered_ratio": round(ratio, 3),
        **stats,
    }

    if registered < 3:
        raise PipelineError(f"위치 계산에 성공한 이미지가 {registered}장뿐입니다. 촬영을 다시 해주세요.")
    if ratio < 0.8:
        ctx.warn(f"{n_images}장 중 {registered}장만 위치 계산 성공. 인접 사진끼리 60% 이상 겹치게 촬영하세요.")
    if fragments > 1:
        ctx.warn(f"장면이 {fragments}조각으로 나뉘어 가장 큰 조각만 사용했습니다. 끊김 없이 이어서 촬영하세요.")
    if stats.get("points", 0) < 3000:
        ctx.warn("특징점이 적습니다. 흰 벽/유리/거울처럼 무늬 없는 면이 많으면 품질이 떨어집니다.")
    if stats.get("mean_reprojection_error_px", 0) > 1.5:
        ctx.warn("카메라 위치 오차가 큽니다. 흔들림/롤링셔터/움직이는 물체를 확인하세요.")


_ANALYZER_KEYS = {
    "Points": "points",
    "Mean track length": "mean_track_length",
    "Mean observations per image": "mean_observations_per_image",
    "Mean reprojection error": "mean_reprojection_error_px",
}
_ANALYZER_RE = re.compile(r"(" + "|".join(_ANALYZER_KEYS) + r"):\s*([\d.]+)")


def _analyze(model: Path) -> dict:
    try:
        out = run(["colmap", "model_analyzer", "--path", str(model)], capture=True)
    except PipelineError as e:  # 진단용이므로 실패해도 진행
        log(f"[경고] model_analyzer 실패: {e}")
        return {}
    stats = {}
    for key, value in _ANALYZER_RE.findall(out):
        stats[_ANALYZER_KEYS[key]] = int(float(value)) if key == "Points" else round(float(value), 3)
    log(f"[INFO] SfM 통계: {stats}")
    return stats
