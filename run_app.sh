#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────────────
# Launch ONLY the Streamlit app (assumes services + index already exist).
# Use this after the first full run_cairns_once.sh, for fast restarts of the UI.
#
#   bash run_app.sh
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CAIRNS_ROOT="$ROOT_DIR"
source "$ROOT_DIR/cairns_env.sh"

# Make sure services are up (idempotent — skips anything already running).
bash "$ROOT_DIR/scripts/start_services.sh"

echo "[app] Streamlit UI → http://127.0.0.1:$APP_PORT"
exec "$PYTHON" -m streamlit run "$ROOT_DIR/app/cairns_app.py" \
  --server.port "$APP_PORT" --server.address 0.0.0.0 \
  --server.headless true --browser.gatherUsageStats false
