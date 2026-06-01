#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────────────
# CAIRNS shared environment — `source` this from every CAIRNS script.
#
# No machine-specific absolute paths are committed here. Everything is either:
#   • auto-detected relative to this repo, or
#   • read from environment variables you export, or
#   • read from a local, git-ignored override file: .cairns_local.env
#
# To configure your machine once, copy the template and edit it:
#     cp .cairns_local.env.example .cairns_local.env
#     # edit .cairns_local.env  (it is git-ignored, never committed)
#
# Or override anything inline:  TOOLDB_LIMIT=0 source cairns_env.sh
# ──────────────────────────────────────────────────────────────────────────────

# Resolve the repo root from THIS file's location (works wherever the repo lives).
_this="${BASH_SOURCE[0]:-$0}"
export CAIRNS_ROOT="${CAIRNS_ROOT:-$(cd "$(dirname "$_this")" && pwd)}"

# Load machine-specific overrides if present (git-ignored). This is where you put
# real absolute paths for conda / ollama / qdrant / ToolDB on your system.
if [[ -f "$CAIRNS_ROOT/.cairns_local.env" ]]; then
  # shellcheck disable=SC1090
  source "$CAIRNS_ROOT/.cairns_local.env"
fi

# ── Conda / Python ────────────────────────────────────────────────────────────
# Prefer (in order): explicit env var → CONDA_BASE → `conda` on PATH → plain python3.
export CONDA_ENV="${CONDA_ENV:-ag}"
if [[ -z "${CAIRNS_PYTHON:-}" ]]; then
  if [[ -n "${CONDA_BASE:-}" && -x "$CONDA_BASE/envs/$CONDA_ENV/bin/python" ]]; then
    export CAIRNS_PYTHON="$CONDA_BASE/envs/$CONDA_ENV/bin/python"
  elif command -v conda >/dev/null 2>&1; then
    _cbase="$(conda info --base 2>/dev/null)"
    if [[ -n "$_cbase" && -x "$_cbase/envs/$CONDA_ENV/bin/python" ]]; then
      export CONDA_BASE="$_cbase"
      export CAIRNS_PYTHON="$_cbase/envs/$CONDA_ENV/bin/python"
    fi
  fi
fi
export CAIRNS_PYTHON="${CAIRNS_PYTHON:-$(command -v python3 || command -v python)}"
export PYTHON="$CAIRNS_PYTHON"

export PYTHONPATH="$CAIRNS_ROOT/src:${PYTHONPATH:-}"
cd "$CAIRNS_ROOT"

# ── Local service binaries ────────────────────────────────────────────────────
# Looked up in order: env var → APPS_DIR (set in .cairns_local.env) → PATH.
# APPS_DIR lets you point at a directory that contains qdrant/ and ollama/.
_find_bin() {  # _find_bin VAR_NAME relpath1 [relpath2 ...] fallback_on_PATH
  local var="$1"; shift
  [[ -n "${!var:-}" ]] && return 0           # already set (env / local file)
  local cand
  for cand in "$@"; do
    if [[ -x "$cand" ]]; then printf -v "$var" '%s' "$cand"; export "${var?}"; return 0; fi
  done
  return 1
}

export QDRANT_BIN="${QDRANT_BIN:-}"
_find_bin QDRANT_BIN \
  "${APPS_DIR:-}/qdrant/qdrant" \
  "$(command -v qdrant 2>/dev/null || true)" || true

export OLLAMA_BIN="${OLLAMA_BIN:-}"
_find_bin OLLAMA_BIN \
  "${APPS_DIR:-}/ollama/bin/ollama" \
  "${APPS_DIR:-}/ollama/ollama" \
  "$(command -v ollama 2>/dev/null || true)" || true

# Where Ollama stores pulled models (defaults under the repo's output dir).
export OLLAMA_MODELS="${OLLAMA_MODELS:-$CAIRNS_ROOT/output/ollama_models}"

# ── Model backend (Ollama, fully local) ───────────────────────────────────────
export MODEL_BACKEND="${MODEL_BACKEND:-ollama}"

# Pick an Ollama port. On a shared node the default 11434 is often held by
# another user's process; if it's occupied but NOT serving Ollama, fall back to
# 11435 so we can run our own server. Pin OLLAMA_BASE_URL yourself to override.
if [[ -z "${OLLAMA_BASE_URL:-}" ]]; then
  _ollama_port=11434
  if curl -sf "http://127.0.0.1:11434/api/tags" >/dev/null 2>&1; then
    _ollama_port=11434                       # a working Ollama is already there — reuse it
  elif (exec 3<>/dev/tcp/127.0.0.1/11434) 2>/dev/null; then
    _ollama_port=11435                       # 11434 occupied but not serving Ollama
    echo "[cairns-env] port 11434 busy (not Ollama) -> using 11435"
  fi
  export OLLAMA_BASE_URL="http://127.0.0.1:${_ollama_port}"
fi

export OLLAMA_CHAT_MODEL="${OLLAMA_CHAT_MODEL:-llama3.1:8b}"
export OLLAMA_EMBED_MODEL="${OLLAMA_EMBED_MODEL:-nomic-embed-text}"
export GEN_MODEL_NAME="${GEN_MODEL_NAME:-$OLLAMA_CHAT_MODEL}"
export EMB_MODEL_NAME="${EMB_MODEL_NAME:-$OLLAMA_EMBED_MODEL}"
export GEN_TEMPERATURE="${GEN_TEMPERATURE:-0}"
export MODEL_TIMEOUT_SECONDS="${MODEL_TIMEOUT_SECONDS:-180}"

# ── Vector store (Qdrant) ─────────────────────────────────────────────────────
export QDRANT_URL="${QDRANT_URL:-http://127.0.0.1:6333}"
export QDRANT_COLLECTION_NAME="${QDRANT_COLLECTION_NAME:-tooldb_tools}"
export TOOLDB_QDRANT_COLLECTION="${TOOLDB_QDRANT_COLLECTION:-$QDRANT_COLLECTION_NAME}"
export QDRANT_STORAGE="${QDRANT_STORAGE:-$CAIRNS_ROOT/output/.qdrant_storage}"

# ── Knowledge graph (SQLite) ──────────────────────────────────────────────────
export KG_BACKEND="${KG_BACKEND:-sqlite}"
export KG_SQLITE_PATH="${KG_SQLITE_PATH:-$CAIRNS_ROOT/db_builder/output/tooldb_kg.sqlite}"

# ── ToolDB source data + index build settings ─────────────────────────────────
# REQUIRED for building indexes: point this at your ToolDB JSON (set it in
# .cairns_local.env or export it). Left empty in the committed repo on purpose.
export TOOLDB_JSON_PATH="${TOOLDB_JSON_PATH:-}"
# Small subset for the first working run; set TOOLDB_LIMIT=0 to index everything.
export TOOLDB_LIMIT="${TOOLDB_LIMIT:-300}"
export OUT_DIR="${OUT_DIR:-$CAIRNS_ROOT/db_builder/output}"
export TOOLDB_PREPARED_DOCS_PATH="${TOOLDB_PREPARED_DOCS_PATH:-$OUT_DIR/tooldb_docs.jsonl}"
export TOOLDB_EMBEDDED_DOCS_PATH="${TOOLDB_EMBEDDED_DOCS_PATH:-$OUT_DIR/tooldb_docs_with_embeddings.jsonl}"

# ── App / server ports ────────────────────────────────────────────────────────
export APP_PORT="${APP_PORT:-8501}"     # Streamlit UI
export API_PORT="${API_PORT:-8005}"     # (optional) FastAPI/langserve backend

# ── Misc runtime ──────────────────────────────────────────────────────────────
export LANGFUSE_ENABLED="${LANGFUSE_ENABLED:-false}"
export INPUT_GUARD_ENABLED="${INPUT_GUARD_ENABLED:-false}"
export LOG_DIR="${LOG_DIR:-$CAIRNS_ROOT/output/logs}"
mkdir -p "$LOG_DIR" "$OUT_DIR" "$QDRANT_STORAGE" "$OLLAMA_MODELS" 2>/dev/null || true

echo "[cairns-env] root=$CAIRNS_ROOT  python=$CAIRNS_PYTHON"
echo "[cairns-env] backend=$MODEL_BACKEND chat=$OLLAMA_CHAT_MODEL embed=$OLLAMA_EMBED_MODEL"
echo "[cairns-env] qdrant=$QDRANT_URL collection=$TOOLDB_QDRANT_COLLECTION limit=$TOOLDB_LIMIT"
