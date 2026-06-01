#!/usr/bin/env bash
# Build ToolDB indexes: prepare docs → embeddings → Qdrant + SQLite KG.
# Honours TOOLDB_LIMIT (subset) and REUSE_* flags from cairns_env.sh.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$HERE/cairns_env.sh"

PREP="$TOOLDB_PREPARED_DOCS_PATH"
EMB="$TOOLDB_EMBEDDED_DOCS_PATH"
KG="$KG_SQLITE_PATH"
COLLECTION="$TOOLDB_QDRANT_COLLECTION"
LIMIT="${TOOLDB_LIMIT:-0}"

: "${TOOLDB_JSON_PATH:?Set TOOLDB_JSON_PATH to the ToolDB JSON}"
if [[ ! -f "$TOOLDB_JSON_PATH" ]]; then
  echo "[build] ERROR: TOOLDB_JSON_PATH not found: $TOOLDB_JSON_PATH" >&2
  exit 1
fi

# Pre-flight: the embedding step needs the model backend reachable. Fail fast
# with a clear message instead of a deep urllib3 stack trace.
if [[ "$MODEL_BACKEND" == "ollama" ]]; then
  if ! curl -sf "$OLLAMA_BASE_URL/api/tags" >/dev/null 2>&1; then
    echo "[build] ERROR: Ollama is not reachable at $OLLAMA_BASE_URL" >&2
    echo "[build]   The embedding step cannot run without it." >&2
    echo "[build]   Start services first:  bash scripts/start_services.sh" >&2
    echo "[build]   (or just run the full stack:  bash run_cairns_once.sh)" >&2
    echo "[build]   NOTE: do this on a COMPUTE node, not the login node." >&2
    exit 1
  fi
fi
if ! curl -sf "$QDRANT_URL/collections" >/dev/null 2>&1; then
  echo "[build] ERROR: Qdrant is not reachable at $QDRANT_URL" >&2
  echo "[build]   Start services first:  bash scripts/start_services.sh" >&2
  exit 1
fi

REUSE_PREPARED_DOCS="${REUSE_PREPARED_DOCS:-false}"
REUSE_EMBEDDINGS="${REUSE_EMBEDDINGS:-false}"
REUSE_KG="${REUSE_KG:-false}"

# 1. Prepare normalized docs (one record == one tool; --limit takes a subset).
if [[ "$REUSE_PREPARED_DOCS" == "true" && -s "$PREP" ]]; then
  echo "[build] [1/4] reuse prepared docs: $PREP ($(wc -l <"$PREP") lines)"
else
  echo "[build] [1/4] prepare docs from $TOOLDB_JSON_PATH (limit=$LIMIT)"
  "$PYTHON" db_builder/tooldb_prepare_docs.py \
    --input "$TOOLDB_JSON_PATH" --output "$PREP" \
    --chunk-size "${TOOLDB_CHUNK_SIZE:-0}" --limit "$LIMIT"
fi

# 2. Embeddings (via the configured MODEL_BACKEND / EMB_MODEL_NAME).
if [[ "$REUSE_EMBEDDINGS" == "true" && -s "$EMB" ]]; then
  echo "[build] [2/4] reuse embeddings: $EMB"
else
  echo "[build] [2/4] create embeddings via $MODEL_BACKEND/$EMB_MODEL_NAME"
  "$PYTHON" db_builder/tooldb_create_embeddings.py --input "$PREP" --output "$EMB"
fi

# 3. Qdrant load (recreate to stay consistent with the current embeddings).
echo "[build] [3/4] load into qdrant collection '$COLLECTION' @ $QDRANT_URL"
"$PYTHON" db_builder/qdrant_loader_toodb.py \
  --input "$EMB" --qdrant-url "$QDRANT_URL" --collection "$COLLECTION" --recreate

# 4. SQLite KG (same subset via --limit; --clear rebuilds the file).
if [[ "$REUSE_KG" == "true" && -s "$KG" ]]; then
  echo "[build] [4/4] reuse KG: $KG"
else
  echo "[build] [4/4] build sqlite KG → $KG (limit=$LIMIT)"
  "$PYTHON" db_builder/build_kg_sqlite.py \
    --input "$TOOLDB_JSON_PATH" --output "$KG" --limit "$LIMIT" --clear
fi

echo "[build] done."
