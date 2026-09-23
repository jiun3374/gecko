"""작업 설정. API가 meta.json에 적은 값 위에 기본값을 채운다."""

from __future__ import annotations

from dataclasses import asdict, dataclass, fields

from .layout import JobLayout, read_json


@dataclass
class JobConfig:
    input_mode: str = "video"  # video | images
    trainer: str = "gsplat"

    # --- 전처리 ---
    fps: float = 5.0  # 영상에서 초당 뽑을 프레임 수
    max_frames: int = 400  # 영상이 길면 fps를 낮춰 이 개수 이하로 맞춘다
    sharpness_candidates: int = 3  # 프레임 1장당 후보 수. 그중 가장 선명한 것을 고른다
    max_image_size: int = 1600  # 긴 변 기준. COLMAP과 학습이 같은 해상도를 쓴다

    # --- COLMAP ---
    colmap_use_gpu: bool = True
    exhaustive_limit: int = 300  # 이미지 수가 이 이하면 exhaustive, 초과면 sequential(영상)

    # --- 학습 ---
    iterations: int = 7000
    evaluate: bool = False  # True면 8장 중 1장을 검증용으로 빼고 PSNR/SSIM/LPIPS를 계산
    keep_checkpoints: bool = False

    @classmethod
    def load(cls, layout: JobLayout) -> "JobConfig":
        meta = read_json(layout.meta, {}) or {}
        cfg = cls()
        for f in fields(cls):
            value = meta.get(f.name)
            if value is None:
                continue
            default = getattr(cfg, f.name)
            setattr(cfg, f.name, _to_bool(value) if isinstance(default, bool) else type(default)(value))
        return cfg

    def to_dict(self) -> dict:
        return asdict(self)


def _to_bool(value) -> bool:
    if isinstance(value, str):
        return value.strip().lower() in {"1", "true", "yes", "on"}
    return bool(value)
