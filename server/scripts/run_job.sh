#!/usr/bin/env bash
# 이미 만들어진 job 을 API 없이 다시 실행 (디버깅용): bash scripts/run_job.sh job_xxxxxxxx
set -euo pipefail
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$BASE_DIR/api/worker.py" "${1:?job_id required}"
