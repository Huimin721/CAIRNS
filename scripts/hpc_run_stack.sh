#!/usr/bin/env bash
# Bring the whole CAIRNS stack up on one node:
#   1) start Qdrant + Ollama (+ pull models)
#   2) build the ToolDB index (subset by default)
#   3) launch the Streamlit app  (set SERVE_API=true to launch FastAPI instead)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$HERE/cairns_env.sh"

# 1. Services
bash "$HERE/scripts/start_services.sh"

# 2. Indexes
if [[ "${BUILD_INDEXES:-true}" == "true" ]]; then
  bash "$HERE/scripts/build_indexes.sh"
else
  echo "[stack] BUILD_INDEXES=false — skipping index build"
fi

# 3. Serve
if [[ "${SERVE_API:-false}" == "true" ]]; then
  echo "[stack] launching FastAPI/langserve on :$API_PORT"
  exec "$PYTHON" -m uvicorn qvkg_app_server:app \
    --host 0.0.0.0 --port "$API_PORT" --app-dir "$CAIRNS_ROOT/src"
else
  echo "[stack] launching Streamlit app on :$APP_PORT"
  exec "$PYTHON" -m streamlit run "$CAIRNS_ROOT/app/cairns_app.py" \
    --server.port "$APP_PORT" --server.address 0.0.0.0 \
    --server.headless true --browser.gatherUsageStats false
fi
