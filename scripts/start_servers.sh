#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VENV_PATH="${VENV_PATH:-$ROOT_DIR/.venv}"
if [[ -d "$VENV_PATH" ]]; then
  source "$VENV_PATH/bin/activate"
fi

export PYTHONPATH="${PYTHONPATH:-$ROOT_DIR/src}"
export PYTHONUNBUFFERED=1

LOG_DIR="${LOG_DIR:-$ROOT_DIR/logs}"
mkdir -p "$LOG_DIR"

echo "Starting API servers..."
echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] starting agent_server" >"$LOG_DIR/agent_server.log"
python3 -u src/agent_server.py >>"$LOG_DIR/agent_server.log" 2>&1 &
AGENT_PID=$!
echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] starting kg_app_server" >"$LOG_DIR/kg_app_server.log"
python3 -u src/kg_app_server.py >>"$LOG_DIR/kg_app_server.log" 2>&1 &
KG_PID=$!
echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] starting qvkg_app_server" >"$LOG_DIR/qvkg_app_server.log"
python3 -u src/qvkg_app_server.py >>"$LOG_DIR/qvkg_app_server.log" 2>&1 &
QVKG_PID=$!

cleanup() {
  kill "${AGENT_PID:-}" 2>/dev/null || true
  kill "${KG_PID:-}" 2>/dev/null || true
  kill "${QVKG_PID:-}" 2>/dev/null || true
}
trap cleanup EXIT

echo "agent_server PID: $AGENT_PID (8099)"
echo "kg_app_server PID: $KG_PID (8094)"
echo "qvkg_app_server PID: $QVKG_PID (8005)"
echo "Logs: $LOG_DIR"

sleep 3

check_alive() {
  local pid="$1"
  local name="$2"
  local log_file="$3"
  if ! kill -0 "$pid" >/dev/null 2>&1; then
    echo "[FAIL] $name exited during startup"
    tail -n 120 "$log_file" || true
    exit 1
  fi
}

check_alive "$AGENT_PID" "agent_server" "$LOG_DIR/agent_server.log"
check_alive "$KG_PID" "kg_app_server" "$LOG_DIR/kg_app_server.log"
check_alive "$QVKG_PID" "qvkg_app_server" "$LOG_DIR/qvkg_app_server.log"

for url in "http://127.0.0.1:8099/docs" "http://127.0.0.1:8094/docs" "http://127.0.0.1:8005/docs"; do
  if curl -fsS "$url" >/dev/null 2>&1; then
    echo "[UP] $url"
  else
    echo "[WAIT] $url not ready yet"
  fi
done

wait
