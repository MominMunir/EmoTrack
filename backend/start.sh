#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
export PORT="${PORT:-5000}"
exec gunicorn app:app --bind "0.0.0.0:${PORT}" --workers 1 --threads 2 --timeout 300
