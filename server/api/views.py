"""앱 3D 뷰어(three.js + GaussianSplats3D)용 시점 정보.

result/cameras.json (중심 정렬된 PLY 좌표계, rotation = camera-to-world, OpenCV 축: x 오른쪽 / y 아래 / z 앞)
에서 뷰어가 그대로 쓸 값을 계산한다. GaussianSplats3D 는 PLY 좌표를 변환 없이 쓰므로 좌표계가 그대로 맞는다.

  cameraUp       모델의 실제 위쪽 (촬영 카메라들의 위쪽 평균). PLY 정렬(orientation.json)이 된 작업은 [0, 1, 0]
  start          처음 보여줄 시점 (장면을 정면으로 보는 촬영 위치 중 품질이 좋은 곳)
  path           촬영 순서대로 이어지는 좋은 시점들. 품질이 낮은 시점은 빠진다
  captures       모든 촬영 시점 + 품질 (확인용)
  look           path 의 한 시점에서 제자리로 둘러볼 수 있는 범위와 확대(시야각) 범위
  views          [옛 방식] N장마다 하나씩 뽑은 촬영 위치
  orbit          [옛 방식] OrbitControls 제한 (회전 중심, 거리, 위아래/좌우 각도)
  fov            사진과 같은 시야각

품질은 result/view_quality.json (pipeline/quality.py) 을 쓴다. 없으면 위치만 보고 고른다.

API 서버에는 numpy 가 없어도 되도록 순수 파이썬으로 계산한다. (카메라 수백 개 수준이라 충분히 빠르다)
"""

from __future__ import annotations

import math
import statistics

Vec = list[float]

MAX_VIEWS = 12
POLAR_MARGIN = math.radians(10)
AZIMUTH_MARGIN = math.radians(15)
FULL_CIRCLE = math.radians(300)  # 촬영이 이 이상 한 바퀴를 돌았으면 좌우 제한을 두지 않는다

QUALITY_DROP_DB = 2.5  # 작업 전체 PSNR 중앙값보다 이만큼 낮으면 깨진 시점으로 본다
BLURRY_RATIO = 0.35  # 선명도 중앙값 대비. pipeline/preprocess.py 와 같은 기준
PATH_MIN_STEP = 0.08  # 경로 간격: 촬영 범위 크기 대비 이만큼 움직였거나
PATH_MIN_TURN = math.radians(10)  # 이만큼 방향이 바뀌면 경로에 새 지점을 둔다
MAX_PATH = 60
LOOK_YAW_DEG, LOOK_PITCH_DEG = 15, 10  # 제자리에서 좌우/위아래로 둘러볼 수 있는 각도
ZOOM_MIN_FOV_RATIO = 0.6  # 확대는 시야각을 사진의 60% 까지 (앞으로 걸어가는 대신 확대)


# ---------------------------------------------------------------- 벡터 도우미
def _add(a: Vec, b: Vec) -> Vec: return [a[i] + b[i] for i in range(3)]
def _sub(a: Vec, b: Vec) -> Vec: return [a[i] - b[i] for i in range(3)]
def _mul(a: Vec, s: float) -> Vec: return [v * s for v in a]
def _dot(a: Vec, b: Vec) -> float: return sum(a[i] * b[i] for i in range(3))
def _cross(a: Vec, b: Vec) -> Vec: return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
def _norm(a: Vec) -> float: return math.sqrt(_dot(a, a))


def _unit(a: Vec) -> Vec:
    n = _norm(a)
    return _mul(a, 1.0 / n) if n > 1e-12 else [0.0, 1.0, 0.0]


def _mean(vs: list[Vec]) -> Vec:
    return [sum(v[i] for v in vs) / len(vs) for i in range(3)]


def _col(rot: list[list[float]], j: int) -> Vec:
    return [rot[0][j], rot[1][j], rot[2][j]]


def _round(v: Vec, nd: int = 4) -> Vec:
    return [round(x, nd) for x in v]


def _angle(a: Vec, b: Vec) -> float:
    return math.acos(max(-1.0, min(1.0, _dot(_unit(a), _unit(b)))))


def _to_y_up(up: Vec):
    """three.js OrbitControls 와 같은 방식: up 을 +Y 로 돌리는 최소 회전 (Quaternion.setFromUnitVectors)."""
    y = [0.0, 1.0, 0.0]
    axis, c = _cross(up, y), _dot(up, y)
    if c < -0.999999:  # 정반대: x 축으로 180도
        return lambda v: [v[0], -v[1], -v[2]]
    k = 1.0 / (1.0 + c)

    def rotate(v: Vec) -> Vec:  # Rodrigues: v*c + (axis x v) + axis * (axis . v) / (1 + c)
        return _add(_add(_mul(v, c), _cross(axis, v)), _mul(axis, _dot(axis, v) * k))
    return rotate


def _angles(offset: Vec, up: Vec, to_y) -> tuple[float, float]:
    """OrbitControls 의 spherical 좌표: polar = up 과의 각, azimuth = atan2(x, z) (up 을 +Y 로 돌린 뒤)."""
    polar = math.acos(max(-1.0, min(1.0, _dot(_unit(offset), up))))
    o = to_y(offset)
    return polar, math.atan2(o[0], o[2])


def _azimuth_range(az: list[float]) -> tuple[float, float] | None:
    """모든 촬영 방향을 덮는 가장 짧은 호. 거의 한 바퀴면 None (제한 없음)."""
    s = sorted(az)
    gaps = [(s[(i + 1) % len(s)] - s[i]) % (2 * math.pi) for i in range(len(s))]
    i = max(range(len(s)), key=lambda k: gaps[k])
    start, end = s[(i + 1) % len(s)], s[i]  # 가장 큰 빈틈 반대편이 촬영된 호
    span = (end - start) % (2 * math.pi)
    if span + 2 * AZIMUTH_MARGIN >= FULL_CIRCLE:
        return None

    def wrap(a: float) -> float:
        return (a + math.pi) % (2 * math.pi) - math.pi
    return wrap(start - AZIMUTH_MARGIN), wrap(end + AZIMUTH_MARGIN)


# ---------------------------------------------------------------- 품질
def _quality_rows(cameras: list[dict], quality: dict | None) -> tuple[list[dict], float | None]:
    """카메라별 {psnr, sharpness, holdout, score, good}. score 는 0~1 (0.5 = 작업 중앙값)."""
    table = (quality or {}).get("views") or {}
    raw = [table.get(c.get("img_name")) for c in cameras]
    train = [r["psnr"] for r in raw if r and not r.get("holdout") and r.get("psnr") is not None]
    if not train:
        return [{"psnr": None, "sharpness": None, "holdout": False, "score": None, "good": True} for _ in cameras], None
    median = statistics.median(train)
    sharp = [r["sharpness"] for r in raw if r and r.get("sharpness")]
    sharp_median = statistics.median(sharp) if sharp else None

    rows = []
    for r in raw:
        if not r:  # 점수가 없는 시점은 근거 없이 빼지 않는다
            rows.append({"psnr": None, "sharpness": None, "holdout": False, "score": None, "good": True})
            continue
        blurry = bool(sharp_median and r.get("sharpness") is not None and r["sharpness"] < sharp_median * BLURRY_RATIO)
        if r.get("holdout"):  # 학습에 안 쓴 평가용 사진: PSNR 이 원래 낮으므로 선명도만 본다
            score, good = None, not blurry
        else:
            rel = r["psnr"] - median
            score = round(max(0.0, min(1.0, 0.5 + rel / (2 * QUALITY_DROP_DB))), 3)
            good = rel >= -QUALITY_DROP_DB and not blurry
        rows.append({"psnr": r.get("psnr"), "sharpness": r.get("sharpness"), "holdout": bool(r.get("holdout")),
                     "score": score, "good": good})
    return rows, median


def _thin_path(indices: list[int], pos: list[Vec], fwd: list[Vec], scale: float) -> list[int]:
    """촬영 순서를 유지하면서 가까이 붙은 시점은 건너뛴다."""
    kept: list[int] = []
    for i in indices:
        if not kept:
            kept.append(i)
            continue
        j = kept[-1]
        if _norm(_sub(pos[i], pos[j])) >= PATH_MIN_STEP * scale or _angle(fwd[i], fwd[j]) >= PATH_MIN_TURN:
            kept.append(i)
    if len(kept) > MAX_PATH:
        stride = math.ceil(len(kept) / MAX_PATH)
        kept = kept[::stride]
    return kept


# ---------------------------------------------------------------- 본체
def compute_views(cameras: list[dict], quality: dict | None = None) -> dict:
    if not cameras:
        raise ValueError("cameras.json 이 비어 있음")

    pos = [list(map(float, c["position"])) for c in cameras]
    fwd = [_unit(_col(c["rotation"], 2)) for c in cameras]  # 카메라 +z = 앞
    up = _unit(_mul(_mean([_col(c["rotation"], 1) for c in cameras]), -1.0))  # 카메라 +y = 아래

    # 각 카메라가 보던 지점: 장면 중심(원점)에 가장 가까워지는 지점까지 앞으로 간 곳
    dist_to_origin = [_norm(p) for p in pos]
    fallback = statistics.median(dist_to_origin) or 1.0
    look = []
    for p, f in zip(pos, fwd):
        d = _dot(_mul(p, -1.0), f)
        look.append(_add(p, _mul(f, d if d > 0.2 * fallback else fallback)))

    to_y = _to_y_up(up)
    rows, median_psnr = _quality_rows(cameras, quality)
    has_quality = median_psnr is not None
    good = [i for i, r in enumerate(rows) if r["good"]] or list(range(len(cameras)))

    def spherical(center: Vec):
        offsets = [_sub(p, center) for p in pos]
        polar, azimuth = zip(*(_angles(o, up, to_y) for o in offsets))
        return [_norm(o) for o in offsets], polar, azimuth

    # 시작 시점: 장면 중심을 정면으로 보면서 촬영 경로 가운데쯤이고, 품질이 좋은 카메라
    scene_center = _mean(look)
    _, _, azimuth = spherical(scene_center)
    az_mid = statistics.median(azimuth)

    def score(i: int) -> float:
        facing = math.degrees(_angle(fwd[i], _sub(scene_center, pos[i])))
        spread = math.degrees(abs((azimuth[i] - az_mid + math.pi) % (2 * math.pi) - math.pi))
        # 점수가 없는 시점(평가용 사진 등)은 품질을 확인할 수 없으니 점수가 있는 작업에서는 가장 뒤로 미룬다
        s = rows[i]["score"]
        quality_penalty = 30.0 * (1.0 - s) if s is not None else (30.0 if has_quality else 0.0)
        return facing + 0.5 * spread + quality_penalty
    best = min(good, key=score)

    # 회전 중심 = 시작 카메라가 보던 지점. 그래야 처음 화면이 촬영 사진과 같은 구도가 된다
    target = look[best]
    dists, polar, azimuth = spherical(target)

    def view(i: int) -> dict:
        return {"name": cameras[i].get("img_name", str(i)), "position": _round(pos[i]), "lookAt": _round(look[i])}

    def quality_view(i: int) -> dict:
        r = rows[i]
        return {**view(i), "psnr": r["psnr"], "score": r["score"], "good": r["good"], "holdout": r["holdout"]}

    step = max(1, len(cameras) // MAX_VIEWS)
    views = [view(i) for i in range(0, len(cameras), step)][:MAX_VIEWS]

    center = _mean(pos)
    scale = statistics.median(_norm(_sub(p, center)) for p in pos) or 1.0
    path = _thin_path(good, pos, fwd, scale)
    if best not in path:
        path = sorted([*path, best])

    cam0 = cameras[best]
    fov_y = math.degrees(2 * math.atan(cam0["height"] / (2 * cam0["fy"])))
    fov_x = math.degrees(2 * math.atan(cam0["width"] / (2 * cam0["fx"])))
    az_range = _azimuth_range(list(azimuth))

    return {
        "coordinate_space": "result/point_cloud_centered.ply (= /jobs/{id}/model)",
        "cameraUp": _round(up),
        "start": {**quality_view(best), "fov": round(fov_y, 2)},
        "fov": {"vertical_deg": round(fov_y, 2), "horizontal_deg": round(fov_x, 2), "photo_aspect": round(cam0["width"] / cam0["height"], 4)},
        "path": [quality_view(i) for i in path],
        "path_start_index": path.index(best),
        "look": {
            "yaw_deg": LOOK_YAW_DEG,
            "pitch_deg": LOOK_PITCH_DEG,
            "min_fov_deg": round(fov_y * ZOOM_MIN_FOV_RATIO, 2),
            "max_fov_deg": round(fov_y, 2),
        },
        "quality": {
            "available": has_quality,
            "median_psnr": median_psnr,
            "drop_db": QUALITY_DROP_DB,
            "good_count": sum(1 for r in rows if r["good"]),
            "total_count": len(rows),
        },
        "captures": [quality_view(i) for i in range(len(cameras))],
        "orbit": {
            "target": _round(target),
            "minDistance": round(min(dists) * 0.5, 4),
            "maxDistance": round(max(dists) * 1.15, 4),
            "minPolarAngle": round(max(0.0, min(polar) - POLAR_MARGIN), 4),
            "maxPolarAngle": round(min(math.pi, max(polar) + POLAR_MARGIN), 4),
            "minAzimuthAngle": round(az_range[0], 4) if az_range else None,
            "maxAzimuthAngle": round(az_range[1], 4) if az_range else None,
        },
        "views": views,
        "camera_count": len(cameras),
    }
