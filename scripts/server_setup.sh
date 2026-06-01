#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VENV_PATH="${VENV_PATH:-$ROOT_DIR/.venv}"
PYTHON_BIN="${PYTHON_BIN:-python3}"

if [[ ! -d "$VENV_PATH" ]]; then
  "$PYTHON_BIN" -m venv "$VENV_PATH"
fi

source "$VENV_PATH/bin/activate"
python -m pip install --upgrade pip
python -m pip install -r requirements.txt

export PYTHONPATH="${PYTHONPATH:-$ROOT_DIR/src}"

if [[ -n "${OLLAMA_HOST:-}" && -z "${OLLAMA_BASE_URL:-}" ]]; then
  export OLLAMA_BASE_URL="http://${OLLAMA_HOST}"
fi

if [[ -n "${COLLECTION:-}" ]]; then
  export QDRANT_COLLECTION_NAME="${QDRANT_COLLECTION_NAME:-$COLLECTION}"
  export TOOLDB_QDRANT_COLLECTION="${TOOLDB_QDRANT_COLLECTION:-$COLLECTION}"
fi

echo "Python environment is ready."
echo "PYTHONPATH=$PYTHONPATH"

if [[ "${START_LOCAL_SERVICES:-0}" != "1" ]]; then
  echo "START_LOCAL_SERVICES is not enabled. Skipping Ollama/Qdrant/FalkorDB startup."
  exit 0
fi

LOG_DIR="${LOG_DIR:-$ROOT_DIR/logs}"
mkdir -p "$LOG_DIR"

cleanup() {
  kill "${OLLAMA_PID:-}" 2>/dev/null || true
  kill "${QDRANT_PID:-}" 2>/dev/null || true
  kill "${FALKORDB_PID:-}" 2>/dev/null || true
}
trap cleanup EXIT

if [[ -z "${OLLAMA_BIN:-}" ]]; then
  echo "OLLAMA_BIN is required when START_LOCAL_SERVICES=1" >&2
  exit 1
fi

if [[ -z "${QDRANT_BIN:-}" ]]; then
  echo "QDRANT_BIN is required when START_LOCAL_SERVICES=1" >&2
  exit 1
fi

export OLLAMA_HOST="${OLLAMA_HOST:-127.0.0.1:11434}"
export OLLAMA_BASE_URL="${OLLAMA_BASE_URL:-http://${OLLAMA_HOST}}"
"$OLLAMA_BIN" serve >"$LOG_DIR/ollama_${SLURM_JOB_ID:-$$}.log" 2>&1 &
OLLAMA_PID=$!

for _ in {1..60}; do
  curl -sf "${OLLAMA_BASE_URL}/api/tags" >/dev/null && break
  sleep 2
done
curl -sf "${OLLAMA_BASE_URL}/api/tags" >/dev/null
echo "Ollama started at ${OLLAMA_BASE_URL}"

QDRANT_URL="${QDRANT_URL:-http://127.0.0.1:6333}"
QDRANT_STORAGE="${QDRANT_STORAGE:-$ROOT_DIR/.qdrant_storage_${SLURM_JOB_ID:-$$}}"
mkdir -p "$QDRANT_STORAGE"
QDRANT__STORAGE__STORAGE_PATH="$QDRANT_STORAGE" \
  "$QDRANT_BIN" >"$LOG_DIR/qdrant_${SLURM_JOB_ID:-$$}.log" 2>&1 &
QDRANT_PID=$!

for _ in {1..60}; do
  curl -sf "${QDRANT_URL}/collections" >/dev/null && break
  sleep 2
done
curl -sf "${QDRANT_URL}/collections" >/dev/null
echo "Qdrant started at ${QDRANT_URL}"

if [[ -n "${FALKORDB_BIN:-}" ]]; then
  REDIS_HOST="${REDIS_HOST:-127.0.0.1}"
  REDIS_PORT="${REDIS_PORT:-6379}"
  "$FALKORDB_BIN" >"$LOG_DIR/falkordb_${SLURM_JOB_ID:-$$}.log" 2>&1 &
  FALKORDB_PID=$!

  for _ in {1..60}; do
    (echo >"/dev/tcp/${REDIS_HOST}/${REDIS_PORT}") >/dev/null 2>&1 && break
    sleep 2
  done
  echo "FalkorDB started at ${REDIS_HOST}:${REDIS_PORT}"
else
  echo "FALKORDB_BIN is not set. Ensure REDIS_HOST/REDIS_PORT points to an existing FalkorDB instance."
fi

echo "Local services are running in this shell session."
wait
