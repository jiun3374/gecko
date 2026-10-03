#!/usr/bin/env bash
# 옛 작업의 시점별 품질(result/view_quality.json)을 계산한다. 새 작업은 파이프라인이 자동으로 만든다.
#   bash scripts/score_views.sh job_xxxxxxxx [job_yyyyyyyy ...]
#   bash scripts/score_views.sh all      # 완료된 작업 중 품질 점수가 없는 것 전부
# GPU 를 쓰므로 처리 중인 작업이 있으면 멈춘다. 작업당 수십 초.
set -euo pipefail
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JOBS_DIR="${GS_JOBS_DIR:-$BASE_DIR/jobs}"
IMAGE="${GS_IMAGE:-gs-pipeline:4}"

if [ $# -eq 0 ]; then
  sed -n '2,5p' "$0"; exit 2
fi
if docker ps --format '{{.Names}}' | grep -q '^gsjob_'; then
  echo "처리 중인 작업이 있습니다. 끝난 뒤 다시 실행하세요."; exit 1
fi

jobs=()
if [ "$1" = "all" ]; then
  for d in "$JOBS_DIR"/job_*; do
    if grep -q '"status": "completed"' "$d/status.json" 2>/dev/null && [ -f "$d/result/cameras.json" ] && [ ! -f "$d/result/view_quality.json" ]; then
      jobs+=("$(basename "$d")")
    fi
  done
else
  jobs=("$@")
fi
[ ${#jobs[@]} -eq 0 ] && { echo "계산할 작업이 없습니다."; exit 0; }

for job in "${jobs[@]}"; do
  echo "== $job"
  docker run --rm --gpus "${GS_GPUS:-all}" \
    -v "$JOBS_DIR/$job:/workspace/jobs/$job" \
    -v "$BASE_DIR/pipeline:/opt/gs_docker/pipeline:ro" \
    --user "$(id -u):$(id -g)" \
    "$IMAGE" python -m pipeline.quality "/workspace/jobs/$job" || echo "   실패: $job"
done
