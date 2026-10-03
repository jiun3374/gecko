"""[현재 사용 안 함] 3DGS PLY -> Unity GaussianSplatting 호환 바이너리 (pos/color/other/sh/chunk.bytes).

옛 Unity 뷰어용. 앱이 GaussianSplats3D(PLY)로 바뀌어 파이프라인에서는 더 이상 만들지 않는다.
필요하면 단독 실행으로 만들 수 있다.

포맷은 기존 convert_ply_to_mobile_bins.py 와 바이트 단위로 동일하다. (루프만 numpy 벡터화)

  pos.bytes   splat당 12B  float32 x,y,z
  other.bytes splat당 16B  uint32 smallest-3 quaternion + float32 scale xyz (exp 적용)
  color.bytes texel당 8B   float16 RGBA, 2048 x H 텍스처, 16x16 Morton 타일 swizzle
  sh.bytes    splat당 96B  float16, sh1.rgb ~ sh15.rgb interleave + 3 half padding
  chunk.bytes 0B           float32 포맷이라 불필요. API 호환용 빈 파일

단독 실행: python -m pipeline.mobile_bins <input.ply> <output_dir>
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import numpy as np

TEXTURE_WIDTH = 2048
TEXTURE_BLOCK_HEIGHT = 16
SH_REST_COUNT = 45
SH_PADDED_COUNT = 48
SH_C0 = 0.28209479177387814

# 가장 큰 성분을 맨 뒤로 보내는 재배열 (Unity GaussianUtils.PackSmallest3Rotation)
_REORDER = np.array([[1, 2, 3, 0], [0, 2, 3, 1], [0, 1, 3, 2], [0, 1, 2, 3]])


def _field(vertex, name: str) -> np.ndarray:
    if name not in vertex.dtype.names:
        raise RuntimeError(f"PLY에 필요한 필드가 없음: {name}")
    return np.asarray(vertex[name], dtype=np.float32)


def texture_size(splat_count: int) -> tuple[int, int]:
    height = max(1, math.ceil(splat_count / TEXTURE_WIDTH))
    height = math.ceil(height / TEXTURE_BLOCK_HEIGHT) * TEXTURE_BLOCK_HEIGHT
    return TEXTURE_WIDTH, height


def pack_quaternions(q_xyzw: np.ndarray) -> np.ndarray:
    q = q_xyzw.astype(np.float32)
    norm = np.linalg.norm(q, axis=1, keepdims=True)
    bad = norm[:, 0] < 1e-8
    q = q / np.where(bad[:, None], 1.0, norm)
    q[bad] = (0.0, 0.0, 0.0, 1.0)

    idx = np.argmax(np.abs(q), axis=1)
    r = np.take_along_axis(q, _REORDER[idx], axis=1)
    sign = np.where(r[:, 3] >= 0.0, 1.0, -1.0).astype(np.float32)
    three = np.clip(r[:, :3] * sign[:, None] * np.float32(math.sqrt(2.0)) * 0.5 + 0.5, 0.0, 1.0)
    abc = np.clip(np.rint(three.astype(np.float64) * 1023.0), 0, 1023).astype(np.uint32)  # 기존 코드와 같은 double 반올림
    packed = abc[:, 0] | (abc[:, 1] << 10) | (abc[:, 2] << 20) | (idx.astype(np.uint32) << 30)
    return packed.astype("<u4")


def _morton_swizzle(texture: np.ndarray, width: int, height: int) -> np.ndarray:
    total = width * height
    t = np.arange(total, dtype=np.uint32)
    m = (t & 0xFF) | ((t & 0xFE) << 7)
    m &= 0x5555
    m = (m ^ (m >> 1)) & 0x3333
    m = (m ^ (m >> 2)) & 0x0F0F
    in_x, in_y = (m & 0xF).astype(np.int64), (m >> 8).astype(np.int64)
    tile = (t >> 8).astype(np.int64)
    tiles_per_row = width // 16
    px = (tile % tiles_per_row) * 16 + in_x
    py = (tile // tiles_per_row) * 16 + in_y
    out = np.empty_like(texture)
    out[py * width + px] = texture
    return out


def write_mobile_bins(vertex, out_dir: Path) -> dict:
    """vertex: plyfile 의 vertex 구조체 배열. 파일을 쓰고 meta dict 를 반환."""
    out_dir.mkdir(parents=True, exist_ok=True)
    n = len(vertex)
    tex_w, tex_h = texture_size(n)

    # pos
    pos = np.stack([_field(vertex, k) for k in ("x", "y", "z")], axis=1).astype("<f4")

    # color (SH DC -> RGB, opacity -> sigmoid)
    color = np.zeros((tex_w * tex_h, 4), dtype="<f2")
    dc = np.stack([_field(vertex, f"f_dc_{i}") for i in range(3)], axis=1)
    color[:n, :3] = np.clip(dc * SH_C0 + 0.5, 0.0, 1.0)
    color[:n, 3] = 1.0 / (1.0 + np.exp(-np.clip(_field(vertex, "opacity"), -80.0, 80.0)))
    color = _morton_swizzle(color, tex_w, tex_h)

    # other (PLY rot_0..3 = w,x,y,z -> x,y,z,w)
    w, x, y, z = (_field(vertex, f"rot_{i}") for i in range(4))
    other = np.zeros(n, dtype=np.dtype([("rot", "<u4"), ("scale", "<f4", (3,))]))
    other["rot"] = pack_quaternions(np.stack([x, y, z, w], axis=1))
    other["scale"] = np.exp(np.clip(np.stack([_field(vertex, f"scale_{i}") for i in range(3)], axis=1), -20.0, 20.0))

    # sh: f_rest 는 채널 우선(R 15개, G 15개, B 15개) -> 계수 우선 RGB interleave
    rest = np.stack([_field(vertex, f"f_rest_{i}") for i in range(SH_REST_COUNT)], axis=1)
    sh = np.zeros((n, SH_PADDED_COUNT), dtype="<f2")
    sh[:, :SH_REST_COUNT] = rest.reshape(n, 3, 15).transpose(0, 2, 1).reshape(n, SH_REST_COUNT)

    pos.tofile(out_dir / "pos.bytes")
    color.tofile(out_dir / "color.bytes")
    other.tofile(out_dir / "other.bytes")
    sh.tofile(out_dir / "sh.bytes")
    (out_dir / "chunk.bytes").write_bytes(b"")

    expected = {
        "pos.bytes": n * 12,
        "color.bytes": tex_w * tex_h * 8,
        "other.bytes": n * 16,
        "sh.bytes": n * 96,
        "chunk.bytes": 0,
    }
    for name, size in expected.items():
        actual = (out_dir / name).stat().st_size
        if actual != size:
            raise RuntimeError(f"{name} 크기 오류: actual={actual}, expected={size}")

    meta = {
        "splat_count": n,
        "texture_width": tex_w,
        "texture_height": tex_h,
        "pos_format": "Float32",
        "scale_format": "Float32",
        "color_format": "Float16x4",
        "color_layout": "16x16 Morton tiled swizzle matching SplatIndexToPixelIndex",
        "sh_format": "Float16",
        "chunk_count": 0,
        "chunk_required": False,
        "pos_bytes_per_splat": 12,
        "other_bytes_per_splat": 16,
        "color_bytes_per_texel": 8,
        "sh_bytes_per_splat": 96,
        "other_layout": "uint32 packedSmallest3Quaternion + float32 scale_x + float32 scale_y + float32 scale_z",
        "rotation_source": "PLY rot_0~3 interpreted as w,x,y,z -> converted to x,y,z,w -> Unity smallest-3 packed uint32",
        "scale_source": "exp(scale_0), exp(scale_1), exp(scale_2)",
        "color_source": "RGB = clamp(f_dc * SH_C0 + 0.5), A = sigmoid(opacity)",
        "sh_source": "f_rest_0~14 R, f_rest_15~29 G, f_rest_30~44 B -> interleaved as sh1.rgb~sh15.rgb, plus 3 zero half padding",
        "files": expected,
    }
    (out_dir / "mobile_meta.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    return meta


def main() -> None:
    if len(sys.argv) != 3:
        print("사용법: python -m pipeline.mobile_bins <input.ply> <output_dir>")
        sys.exit(1)
    from plyfile import PlyData

    meta = write_mobile_bins(PlyData.read(sys.argv[1])["vertex"].data, Path(sys.argv[2]))
    print(f"[OK] splat_count={meta['splat_count']} texture={meta['texture_width']}x{meta['texture_height']}")


if __name__ == "__main__":
    main()
