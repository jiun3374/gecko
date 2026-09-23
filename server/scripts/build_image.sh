#!/usr/bin/env bash
# 파이프라인 도커 이미지 빌드 (FFmpeg + COLMAP CUDA + gsplat). 처음 1회 30~60분.
#   CUDA_ARCH=8.6 bash scripts/build_image.sh   # RTX 30xx 등 다른 GPU
set -euo pipefail
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

docker build \
  -t "${GS_IMAGE:-gs-pipeline:2}" \
  --build-arg CUDA_ARCH="${CUDA_ARCH:-8.9}" \
  -f "$BASE_DIR/docker/Dockerfile" \
  "$BASE_DIR/docker"
