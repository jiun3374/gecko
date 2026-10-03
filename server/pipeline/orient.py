"""PLY 표준 정렬: 결과물을 +Y 가 위, 정면이 -Z 가 되도록 돌린다. 원점(장면 중앙)은 그대로.

gsplat 은 학습 전에 월드 좌표를 PCA 로 정규화해서 작업마다 위쪽 축이 제각각이다 (+Z, -X, +Y ...).
result/ 의 PLY(전체/앱용/학습 중 미리보기)와 cameras.json 을 같은 회전으로 함께 돌린다. 회전만 하므로 화질 손실은 없다.

  위쪽 = 촬영 카메라들의 위쪽(-y) 평균. 사진이 옆으로 누운 채(EXIF 없이) 올라오면 이 추정도 틀린다.
  정면 = 카메라들이 대체로 한 방향을 보면 그 방향, 빙 둘러 찍었으면 촬영 경로 가운데 카메라가 보던 방향.

적용 상태는 result/orientation.json 에 남긴다 (없으면 정렬 전 = coordinate_version 1).
되돌리기는 저장해 둔 회전의 역회전을 적용한다.

API(호스트)와 파이프라인(컨테이너)이 같이 쓰므로 numpy, plyfile 만 사용한다.
"""

from __future__ import annotations

import os
from pathlib import Path

import numpy as np
from plyfile import PlyData, PlyElement

from .layout import JobLayout, now_iso, read_json, write_json_atomic

COORDINATE_VERSION = 2
HEADING_MIN_AGREEMENT = 0.5  # 카메라 수평 방향 평균의 길이. 이 이상이면 "대체로 한 방향을 봤다"로 본다
_Y = np.array([0.0, 1.0, 0.0])
_NEG_Z = np.array([0.0, 0.0, -1.0])


# ---------------------------------------------------------------- 회전 추정
def _unit(v: np.ndarray) -> np.ndarray:
    return v / max(float(np.linalg.norm(v)), 1e-12)


def _rotation_between(a: np.ndarray, b: np.ndarray, flip_axis: np.ndarray) -> np.ndarray:
    """단위벡터 a 를 b 로 보내는 최소 회전. 정반대면 flip_axis 로 180도."""
    c = float(a @ b)
    if c < -1 + 1e-9:
        n = _unit(flip_axis - (flip_axis @ a) * a)
        return 2 * np.outer(n, n) - np.eye(3)
    v = np.cross(a, b)
    vx = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + vx + vx @ vx / (1 + c)


def estimate_rotation(cameras: list[dict]) -> np.ndarray:
    """cameras.json (촬영 순서, rotation = camera-to-world OpenCV 축) -> 월드 회전 3x3."""
    rots = np.array([c["rotation"] for c in cameras], dtype=np.float64)
    up = _unit(-rots[:, :, 1].mean(axis=0))  # 카메라 +y = 아래
    r_up = _rotation_between(up, _Y, np.array([1.0, 0.0, 0.0]))

    forward = rots[:, :, 2] @ r_up.T  # 위쪽을 맞춘 뒤의 카메라 앞 방향
    horiz = forward * np.array([1.0, 0.0, 1.0])
    lengths = np.linalg.norm(horiz, axis=1)
    horiz = horiz[lengths > 1e-6] / lengths[lengths > 1e-6, None]
    if not len(horiz):  # 전부 바닥/천장만 찍은 경우: 정면은 그대로 둔다
        return r_up
    mean = horiz.mean(axis=0)
    ref = mean if np.linalg.norm(mean) >= HEADING_MIN_AGREEMENT else horiz[len(horiz) // 2]
    r_yaw = _rotation_between(_unit(ref), _NEG_Z, _Y)
    return r_yaw @ r_up


# ---------------------------------------------------------------- 회전 적용
def _quat_from_matrix(r: np.ndarray) -> np.ndarray:
    """회전행렬 -> (w, x, y, z). 180도 근처에서도 안정적인 방식 (가장 큰 성분을 기준으로 계산)."""
    t = np.trace(r)
    if t > 0:
        s = 2 * np.sqrt(1 + t)
        q = [s / 4, (r[2, 1] - r[1, 2]) / s, (r[0, 2] - r[2, 0]) / s, (r[1, 0] - r[0, 1]) / s]
    elif r[0, 0] >= r[1, 1] and r[0, 0] >= r[2, 2]:
        s = 2 * np.sqrt(1 + r[0, 0] - r[1, 1] - r[2, 2])
        q = [(r[2, 1] - r[1, 2]) / s, s / 4, (r[0, 1] + r[1, 0]) / s, (r[0, 2] + r[2, 0]) / s]
    elif r[1, 1] >= r[2, 2]:
        s = 2 * np.sqrt(1 + r[1, 1] - r[0, 0] - r[2, 2])
        q = [(r[0, 2] - r[2, 0]) / s, (r[0, 1] + r[1, 0]) / s, s / 4, (r[1, 2] + r[2, 1]) / s]
    else:
        s = 2 * np.sqrt(1 + r[2, 2] - r[0, 0] - r[1, 1])
        q = [(r[1, 0] - r[0, 1]) / s, (r[0, 2] + r[2, 0]) / s, (r[1, 2] + r[2, 1]) / s, s / 4]
    return np.array(q)


def _quat_mul(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """a (4,) x b (N, 4), (w, x, y, z)"""
    aw, ax, ay, az = a
    bw, bx, by, bz = b.T
    return np.stack([
        aw * bw - ax * bx - ay * by - az * bz,
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
    ], axis=1)


def _sh_basis(d: np.ndarray, degree: int) -> np.ndarray:
    """3DGS/gsplat 과 같은 실수 SH 기저 (DC 제외). d: (S, 3) 단위벡터 -> (S, (degree+1)^2 - 1)"""
    x, y, z = d.T
    cols = [-0.4886025119029199 * y, 0.4886025119029199 * z, -0.4886025119029199 * x]
    if degree >= 2:
        xx, yy, zz = x * x, y * y, z * z
        cols += [1.0925484305920792 * x * y, -1.0925484305920792 * y * z, 0.31539156525252005 * (2 * zz - xx - yy),
                 -1.0925484305920792 * x * z, 0.5462742152960396 * (xx - yy)]
    if degree >= 3:
        cols += [-0.5900435899266435 * y * (3 * xx - yy), 2.890611442640554 * x * y * z,
                 -0.4570457994644658 * y * (4 * zz - xx - yy), 0.3731763325901154 * z * (2 * zz - 3 * xx - 3 * yy),
                 -0.4570457994644658 * x * (4 * zz - xx - yy), 1.445305721320277 * z * (xx - yy),
                 -0.5900435899266435 * x * (xx - 3 * yy)]
    return np.stack(cols, axis=1)


def _sh_rotation(r: np.ndarray, degree: int) -> list[np.ndarray]:
    """차수별 계수 변환 행렬. 새 계수(행벡터) = 옛 계수 @ M.

    회전 후 색은 color'(d) = color(R^T d) 이므로 B(R^T d) = M B(d) 인 M 을 표본 방향으로 푼다.
    """
    rng = np.random.default_rng(0)
    d = rng.normal(size=(512, 3))
    d /= np.linalg.norm(d, axis=1, keepdims=True)
    b, b_rot = _sh_basis(d, degree), _sh_basis(d @ r, degree)  # (d @ r)[i] = R^T d_i
    mats = []
    for l in range(1, degree + 1):
        s = slice(l * l - 1, (l + 1) * (l + 1) - 1)
        m_t, *_ = np.linalg.lstsq(b[:, s], b_rot[:, s], rcond=None)
        mats.append(m_t.T)
    return mats


def rotate_vertex(vertex: np.ndarray, r: np.ndarray) -> np.ndarray:
    """plyfile vertex 구조체 배열을 회전한 새 배열. 위치, 가우시안 회전(rot_*), 법선, SH(f_rest_*) 를 돌린다."""
    out = vertex.copy()
    names = vertex.dtype.names

    def rotate_vec(keys):
        v = np.stack([vertex[k] for k in keys], axis=1).astype(np.float64) @ r.T
        for i, k in enumerate(keys):
            out[k] = v[:, i]

    rotate_vec(("x", "y", "z"))
    if {"nx", "ny", "nz"} <= set(names):
        rotate_vec(("nx", "ny", "nz"))
    if {"rot_0", "rot_1", "rot_2", "rot_3"} <= set(names):  # (w, x, y, z), 정규화 안 된 값 그대로 곱해도 된다
        q = _quat_mul(_quat_from_matrix(r), np.stack([vertex[f"rot_{i}"] for i in range(4)], axis=1).astype(np.float64))
        for i in range(4):
            out[f"rot_{i}"] = q[:, i]

    n_rest = sum(1 for k in names if k.startswith("f_rest_"))
    if n_rest:
        k = n_rest // 3  # 채널당 계수 수 (DC 제외). 저장 순서는 채널 우선: f_rest_{c * k + i}
        degree = {3: 1, 8: 2, 15: 3}.get(k)
        if degree is None or n_rest != 3 * k:
            raise ValueError(f"지원하지 않는 SH 구성: f_rest {n_rest}개")
        coefs = np.stack([vertex[f"f_rest_{j}"] for j in range(n_rest)], axis=1).astype(np.float64).reshape(-1, 3, k)
        for l, m in enumerate(_sh_rotation(r, degree), start=1):
            s = slice(l * l - 1, (l + 1) * (l + 1) - 1)
            coefs[:, :, s] = coefs[:, :, s] @ m
        coefs = coefs.reshape(len(vertex), n_rest)
        for j in range(n_rest):
            out[f"f_rest_{j}"] = coefs[:, j]
    return out


def rotate_cameras(cameras: list[dict], r: np.ndarray) -> list[dict]:
    out = []
    for c in cameras:
        pos = r @ np.asarray(c["position"], dtype=np.float64)
        rot = r @ np.asarray(c["rotation"], dtype=np.float64)
        out.append({**c, "position": [float(v) for v in pos], "rotation": rot.tolist()})
    return out


# ---------------------------------------------------------------- 파일 단위
def write_ply(vertex: np.ndarray, path: Path) -> None:
    """임시 파일에 쓰고 교체 (내려받는 중인 쪽이 반쯤 쓰인 파일을 보지 않도록)."""
    tmp = path.with_name(path.name + ".tmp")
    PlyData([PlyElement.describe(vertex, "vertex")], text=False).write(str(tmp))
    os.replace(tmp, path)


def save_state(layout: JobLayout, r: np.ndarray, cameras_before: list[dict]) -> dict:
    state = {
        "coordinate_version": COORDINATE_VERSION,
        "rotation": r.tolist(),  # 정렬 전(학습기 좌표 - 중심) -> 정렬 후
        "up_before": [float(v) for v in _unit(-np.array([c["rotation"] for c in cameras_before])[:, :, 1].mean(axis=0))],
        "applied_at": now_iso(),
    }
    write_json_atomic(layout.orientation_json, state)
    return state


def set_alignment(layout: JobLayout, align: bool) -> dict | None:
    """완료된 작업의 result/ 를 정렬(align=True)하거나 원래대로 되돌린다. 이미 그 상태면 아무것도 안 한다.
    반환: 적용 후 orientation 상태 (정렬 안 된 상태면 None)."""
    state = read_json(layout.orientation_json)
    if bool(state) == align:
        return state
    cameras = read_json(layout.cameras_json)
    if not cameras:
        raise FileNotFoundError("cameras.json 이 없습니다")
    r = estimate_rotation(cameras) if align else np.asarray(state["rotation"], dtype=np.float64).T

    for ply in (layout.centered_ply, layout.light_ply, *sorted(layout.preview_dir.glob("step_*.ply"))):
        if ply.exists():
            write_ply(rotate_vertex(PlyData.read(str(ply))["vertex"].data, r), ply)
    write_json_atomic(layout.cameras_json, rotate_cameras(cameras, r))

    if align:
        return save_state(layout, r, cameras)
    layout.orientation_json.unlink(missing_ok=True)
    return None
