#!/usr/bin/env bash
# API 서버 실행 (WSL). 처음이면 api/.venv 를 만든다.
set -euo pipefail
BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$BASE_DIR"

if [ ! -x api/.venv/bin/uvicorn ]; then
  python3 -m venv api/.venv
  api/.venv/bin/pip install -r api/requirements.txt
fi

exec api/.venv/bin/uvicorn api.main:app --host 0.0.0.0 --port "${PORT:-8000}"
