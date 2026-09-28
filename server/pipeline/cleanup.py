"""잡티(floater) 정리 필터. 학습이 끝난 가우시안 중 확실한 쓰레기만 지운다.

지우는 대상 (하나라도 해당하면 제거):
  1. 죽은 점 (opacity < MIN_OPACITY)            -> 보이지도 않으면서 용량만 차지
  2. 카메라 MIN_VIEWS 대 미만에만 보이는 위치   -> 학습 이미지로 검증되지 않은 허공의 잡티
  3. 장면 크기 대비 비정상적으로 큰 것           -> 기본 꺼짐 (MAX_SCALE_RATIO = None)
  4. 가시처럼 한 방향으로만 긴 것                -> 촬영 각도가 부족한 가장자리의 "가시"
     (벽처럼 넓고 납작한 원판 모양은 긴 축이 2개라 해당하지 않는다)

"방 안에서 둘러보기" 기준으로 맞춘 약한 필터다. (job_1fa86723 비교 결과)
- MIN_OPACITY 를 0.01 로 하면 MCMC 가 반투명 점을 겹쳐 만든 표면(책장, 바닥)이 비쳐 보인다.
  0.005 는 gsplat 이 default 에서 지우고 MCMC 에서 "죽은 점"으로 재배치하는 기준과 같다.
- 큰 덩어리는 밖에서 보면 뿌연 껍데기지만 안에서는 천장/벽/창밖 배경을 채운다. 지우면 천장이 검게 뚫린다.

좌표는 cameras 와 같은 좌표계(학습기 출력 PLY)여야 한다.
"""

from __future__ import annotations

import numpy as np

from .trainers import CameraPose

MIN_OPACITY = 0.005
MIN_VIEWS = 3
MAX_SCALE_RATIO: float | None = None  # 장면 반경 대비 가장 긴 축. 밖에서 보는 앱이면 0.1 정도로 켠다
NEEDLE_RATIO = 30.0  # 가장 긴 축 / 두 번째 축
NEEDLE_MIN_LEN = 0.01  # 장면 반경 대비. 이보다 작은 가시는 눈에 안 띄므로 둔다


def _visible_count(xyz: np.ndarray, cameras: list[CameraPose]) -> np.ndarray:
    count = np.zeros(len(xyz), dtype=np.int32)
    for cam in cameras:
        r, t = cam.c2w[:3, :3], cam.c2w[:3, 3]
        p = (xyz - t) @ r  # world -> camera (= R^T (X - t)), OpenCV 축: z 가 앞
        z = p[:, 2]
        front = z > 1e-6
        zs = np.where(front, z, 1.0)
        u = cam.fx * p[:, 0] / zs + cam.cx
        v = cam.fy * p[:, 1] / zs + cam.cy
        count += front & (u >= 0) & (u < cam.width) & (v >= 0) & (v < cam.height)
    return count


def clean_splats(vertex, cameras: list[CameraPose]) -> tuple[np.ndarray, dict]:
    """vertex: plyfile 구조체 배열. (남길 마스크, 통계) 반환."""
    xyz = np.stack([vertex["x"], vertex["y"], vertex["z"]], axis=1).astype(np.float32)
    opacity = 1.0 / (1.0 + np.exp(-np.clip(np.asarray(vertex["opacity"], np.float32), -80, 80)))
    scales = np.sort(np.exp(np.stack([vertex[f"scale_{i}"] for i in range(3)], axis=1).astype(np.float32)), axis=1)
    longest, second = scales[:, 2], scales[:, 1]

    center = np.median(xyz, axis=0)
    radius = float(np.percentile(np.linalg.norm(xyz - center, axis=1), 90)) or 1.0

    rules = {
        "transparent": opacity < MIN_OPACITY,
        "unseen": _visible_count(xyz, cameras) < MIN_VIEWS,
        "oversized": longest > MAX_SCALE_RATIO * radius if MAX_SCALE_RATIO else np.zeros(len(xyz), dtype=bool),
        "needle": (longest > NEEDLE_RATIO * np.maximum(second, 1e-12)) & (longest > NEEDLE_MIN_LEN * radius),
    }
    remove = np.zeros(len(xyz), dtype=bool)
    for m in rules.values():
        remove |= m

    stats = {
        "before": int(len(xyz)),
        "after": int((~remove).sum()),
        "removed": int(remove.sum()),
        "removed_ratio": round(float(remove.mean()), 4),
        **{f"by_{k}": int(m.sum()) for k, m in rules.items()},  # 겹쳐서 셀 수 있음
    }
    return ~remove, stats
