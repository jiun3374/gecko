"""입력(영상 1개 또는 사진 여러 장)을 frames/ 의 균일한 jpg 시퀀스로 만든다.

- 영상: 목표 프레임 1장당 후보 N장을 뽑아 가장 선명한 것만 남긴다 (모션 블러 감소)
- 사진: EXIF 회전 반영, RGB 변환, 긴 변 max_image_size 로 축소
"""

from __future__ import annotations

import shutil
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageOps

from .context import JobContext, PipelineError, log, run
from .layout import IMAGE_EXTS, VIDEO_EXTS

try:  # 아이폰 HEIC 지원 (없으면 jpg/png만)
    from pillow_heif import register_heif_opener

    register_heif_opener()
except ImportError:  # pragma: no cover
    pass

BLURRY_RATIO = 0.35  # 중앙값 대비 이 비율 미만이면 흐린 사진으로 본다


def sharpness(gray: np.ndarray) -> float:
    h, w = gray.shape[:2]
    if w > 640:
        gray = cv2.resize(gray, (640, int(h * 640 / w)), interpolation=cv2.INTER_AREA)
    return float(cv2.Laplacian(gray, cv2.CV_64F).var())


def run_preprocess(ctx: JobContext) -> None:
    frames = ctx.layout.frames_dir
    shutil.rmtree(frames, ignore_errors=True)
    frames.mkdir(parents=True)

    if ctx.cfg.input_mode == "video":
        scores = _from_video(ctx)
    elif ctx.cfg.input_mode == "images":
        scores = _from_images(ctx)
    else:
        raise PipelineError(f"지원하지 않는 input_mode: {ctx.cfg.input_mode}")

    n = len(scores)
    if n < 3:
        raise PipelineError(f"학습에 쓸 이미지가 {n}장뿐입니다. 최소 3장, 권장 50장 이상 필요합니다.")
    if n < 30:
        ctx.warn(f"이미지가 {n}장으로 적습니다. 50~200장을 권장합니다.")

    median = float(np.median(scores))
    blurry = int(sum(s < median * BLURRY_RATIO for s in scores))
    if blurry > n * 0.25:
        ctx.warn(f"흐린 이미지가 {blurry}/{n}장입니다. 천천히 움직이며 밝은 곳에서 촬영하세요.")

    ctx.report["input"].update(
        {
            "frame_count": n,
            "sharpness_median": round(median, 1),
            "blurry_count": blurry,
        }
    )


def _find_inputs(ctx: JobContext, exts: set[str]) -> list[Path]:
    files = sorted(p for p in ctx.layout.input_dir.iterdir() if p.is_file() and p.suffix.lower() in exts)
    if not files:
        raise PipelineError(f"input 폴더에 입력 파일이 없습니다: {ctx.layout.input_dir}")
    return files


def _from_video(ctx: JobContext) -> list[float]:
    cfg = ctx.cfg
    videos = _find_inputs(ctx, VIDEO_EXTS)
    if len(videos) > 1:
        raise PipelineError("영상은 job당 1개만 지원합니다.")
    video = videos[0]

    duration = float(
        run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(video)],
            capture=True,
        ).strip()
        or 0
    )
    fps = cfg.fps
    if duration > 0 and duration * fps > cfg.max_frames:
        fps = cfg.max_frames / duration
        log(f"[INFO] 영상 {duration:.1f}s: fps {cfg.fps} -> {fps:.2f} (최대 {cfg.max_frames}장)")

    k = max(1, cfg.sharpness_candidates)
    cand_dir = ctx.layout.root / "frames_candidates"
    shutil.rmtree(cand_dir, ignore_errors=True)
    cand_dir.mkdir()

    size = cfg.max_image_size
    vf = f"fps={fps * k:.4f},scale='min({size},iw)':'min({size},ih)':force_original_aspect_ratio=decrease"
    run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(video), "-vf", vf, "-q:v", "2", str(cand_dir / "%06d.jpg")])

    candidates = sorted(cand_dir.glob("*.jpg"))
    if not candidates:
        raise PipelineError("영상에서 프레임을 추출하지 못했습니다. 코덱/파일을 확인하세요.")

    def score(p: Path) -> float:
        return sharpness(cv2.imread(str(p), cv2.IMREAD_GRAYSCALE))

    with ThreadPoolExecutor() as pool:
        cand_scores = list(pool.map(score, candidates))

    selected: list[float] = []
    for start in range(0, len(candidates), k):
        group = range(start, min(start + k, len(candidates)))
        best = max(group, key=lambda i: cand_scores[i])
        candidates[best].rename(ctx.layout.frames_dir / f"{len(selected) + 1:05d}.jpg")
        selected.append(cand_scores[best])

    shutil.rmtree(cand_dir, ignore_errors=True)
    ctx.report["input"].update(
        {
            "video": video.name,
            "duration_sec": round(duration, 2),
            "fps_used": round(fps, 3),
            "candidates_per_frame": k,
            "single_camera": True,
        }
    )
    return selected


def _from_images(ctx: JobContext) -> list[float]:
    files = _find_inputs(ctx, IMAGE_EXTS)
    max_size = ctx.cfg.max_image_size

    def convert(args):
        idx, src = args
        with Image.open(src) as im:
            exif = im.getexif()
            im = ImageOps.exif_transpose(im).convert("RGB")
            im.thumbnail((max_size, max_size), Image.LANCZOS)
            im.save(ctx.layout.frames_dir / f"{idx:05d}.jpg", quality=95)
            gray = np.asarray(im.convert("L"))
        # 같은 카메라 판정: (회전/축소 후 크기, 기종, 초점거리). 가로/세로가 섞이면 크기가 달라 별도 카메라가 된다
        signature = (im.size, exif.get(0x0110), exif.get_ifd(0x8769).get(0x920A))
        has_exif = any(exif.get(tag) is not None for tag in (0x0112, 0x010F, 0x0110))  # 회전, 제조사, 기종
        return signature, sharpness(gray), has_exif

    try:
        with ThreadPoolExecutor() as pool:
            results = list(pool.map(convert, enumerate(files, start=1)))
    except OSError as e:
        raise PipelineError(f"이미지를 읽지 못했습니다: {e}") from e

    signatures = {sig for sig, _, _ in results}
    single_camera = len(signatures) == 1
    if not single_camera:
        log(f"[INFO] 촬영 조건이 {len(signatures)}종류 -> 이미지별 카메라 내부값을 따로 추정")

    no_exif = sum(1 for _, _, has in results if not has)
    if no_exif == len(results):
        # 방향 정보가 없으면 옆으로 누운 사진을 알아낼 수 없다 -> 결과와 PLY 정렬(위쪽 추정)이 같이 누운다
        ctx.warn("사진에 촬영 정보(EXIF)가 없어 사진 방향을 확인할 수 없습니다. "
                 "사진이 옆으로 누운 채 저장돼 있으면 결과도 누워서 만들어집니다.")

    ctx.report["input"].update({"uploaded_images": len(files), "single_camera": single_camera, "no_exif_images": no_exif})
    return [s for _, s, _ in results]
