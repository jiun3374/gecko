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
    mapper: str = "glomap"  # glomap | colmap. glomap 이 실패하거나 성공률이 낮으면 colmap 으로 자동 재시도
    exhaustive_limit: int = 300  # 이미지 수가 이 이하면 exhaustive, 초과면 sequential(영상)
    fast_matching: bool = False  # 사진이 vocab_tree_min 장 이상이면 모든 쌍 대신 비슷한 사진끼리만 매칭 (vocab tree)
    vocab_tree_min: int = 150

    # --- 학습 ---
    iterations: int = 15000
    strategy: str = "mcmc"  # mcmc | default. mcmc 는 가우시안 수를 cap_max 로 고정하고 가장자리 가시가 훨씬 적다 (학습 1.7배)
    cap_max: int = 800_000  # mcmc 일 때 가우시안 최대 개수 (모바일 용량/속도와 직결)
    depth_loss: bool = False  # COLMAP 3D 점의 깊이로 학습을 보조 (바닥/벽 같은 면 안정화)
    exposure_fix: bool = False  # 밝기 보정 (bilateral grid). 자동 노출 얼룩/조명 번짐 완화
    evaluate: bool = False  # True면 8장 중 1장을 검증용으로 빼고 PSNR/SSIM/LPIPS를 계산
    keep_checkpoints: bool = False
    preview: bool = True  # 학습 중 단계별 미리보기 PLY (앱에서 진행 상황을 3D 로 보여주기, pipeline/preview.py)

    # --- 내보내기 ---
    clean: bool = True  # 잡티 정리 필터 (pipeline/cleanup.py)
    align: bool = True  # PLY 표준 정렬: +Y 위, 정면 -Z (pipeline/orient.py)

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
