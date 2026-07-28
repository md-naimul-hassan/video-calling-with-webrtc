#!/usr/bin/env bash
set -euo pipefail

PORT="${PORT:-3000}"
ROOT="$(cd "$(dirname "$0")" && pwd)"

echo "Stopping anything on port $PORT..."
if command -v lsof >/dev/null 2>&1; then
  PIDS="$(lsof -tiTCP:"$PORT" -sTCP:LISTEN || true)"
  if [[ -n "${PIDS}" ]]; then
    # shellcheck disable=SC2086
    kill -9 $PIDS || true
    sleep 1
  fi
fi

cd "$ROOT"
echo "Starting Socket.IO signaling server on $PORT..."
exec env PORT="$PORT" node src/index.js
