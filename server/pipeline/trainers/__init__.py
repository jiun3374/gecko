"""학습기 레지스트리.

새 학습기를 추가하려면 train(ctx) -> TrainResult 를 구현한 모듈을 만들고 TRAINERS에 등록한다.
입력은 ctx.layout.scene_dir (undistort 된 images/ + sparse/0), 출력은 ctx.layout.train_dir 아래에 둔다.
반환하는 cameras 는 반드시 PLY와 같은 좌표계여야 한다 (학습기가 월드 좌표를 정규화하는 경우 주의).
"""

from __future__ import annotations

from typing import Callable

from ..context import JobContext, PipelineError
from . import gsplat
from .base import CameraPose, TrainResult

TRAINERS: dict[str, Callable[[JobContext], TrainResult]] = {
    "gsplat": gsplat.train,
}


def get_trainer(name: str) -> Callable[[JobContext], TrainResult]:
    try:
        return TRAINERS[name]
    except KeyError:
        raise PipelineError(f"지원하지 않는 trainer: {name} (지원: {', '.join(TRAINERS)})") from None


__all__ = ["TRAINERS", "get_trainer", "CameraPose", "TrainResult"]
