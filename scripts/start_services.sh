#!/usr/bin/env bash
# Start Qdrant + Ollama locally (idempotent) and pull the required models.
# Safe to run repeatedly: it skips anything already up.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$HERE/cairns_env.sh"

wait_for() {
  local url="$1" name="$2" tries="${3:-60}"
  for _ in $(seq 1 "$tries"); do
    if curl -sf "$url" >/dev/null 2>&1; then echo "[svc] $name is up"; return 0; fi
    sleep 1
  done
  echo "[svc] WARNING: $name not ready at $url"; return 1
}

# ── Qdrant ────────────────────────────────────────────────────────────────────
if curl -sf "$QDRANT_URL/collections" >/dev/null 2>&1; then
  echo "[svc] qdrant already running at $QDRANT_URL"
elif [[ -x "$QDRANT_BIN" ]]; then
  echo "[svc] launching qdrant ($QDRANT_BIN) storage=$QDRANT_STORAGE"
  QDRANT__STORAGE__STORAGE_PATH="$QDRANT_STORAGE" \
    "$QDRANT_BIN" >"$LOG_DIR/qdrant.log" 2>&1 &
  echo $! > "$LOG_DIR/qdrant.pid"
  wait_for "$QDRANT_URL/collections" "qdrant" 60 || true
else
  echo "[svc] ERROR: qdrant not running and QDRANT_BIN not executable: $QDRANT_BIN" >&2
fi

# ── Ollama ────────────────────────────────────────────────────────────────────
if curl -sf "$OLLAMA_BASE_URL/api/tags" >/dev/null 2>&1; then
  echo "[svc] ollama already running at $OLLAMA_BASE_URL"
elif [[ -x "$OLLAMA_BIN" ]]; then
  echo "[svc] launching ollama ($OLLAMA_BIN)"
  OLLAMA_HOST="$OLLAMA_BASE_URL" OLLAMA_MODELS="$OLLAMA_MODELS" \
    "$OLLAMA_BIN" serve >"$LOG_DIR/ollama.log" 2>&1 &
  echo $! > "$LOG_DIR/ollama.pid"
  wait_for "$OLLAMA_BASE_URL/api/tags" "ollama" 60 || true
else
  echo "[svc] ERROR: ollama not running and OLLAMA_BIN not executable: $OLLAMA_BIN" >&2
fi

# ── Pull models (no-op if present) ────────────────────────────────────────────
if [[ -x "$OLLAMA_BIN" ]]; then
  have() { [[ -n "$1" ]] && OLLAMA_HOST="$OLLAMA_BASE_URL" "$OLLAMA_BIN" list 2>/dev/null | grep -q "$1"; }
  for m in "$OLLAMA_CHAT_MODEL" "$OLLAMA_EMBED_MODEL"; do
    base="${m%%:*}"
    if have "$base"; then
      echo "[svc] model present: $m"
    else
      echo "[svc] pulling $m …"
      OLLAMA_HOST="$OLLAMA_BASE_URL" OLLAMA_MODELS="$OLLAMA_MODELS" \
        "$OLLAMA_BIN" pull "$m" || echo "[svc] WARN: pull failed for $m"
    fi
  done
fi

echo "[svc] done."
