#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────────────
# CAIRNS one-shot launcher — run the full stack on the current (compute) node.
#
# What it does:
#   • starts Qdrant + Ollama locally and pulls the chat/embed models
#   • builds the ToolDB index (first 300 tools by default — see TOOLDB_LIMIT)
#   • serves the Streamlit web app on http://127.0.0.1:8501
#
# Usage (from the repo root, on a compute node):
#   bash run_cairns_once.sh
#
# Common overrides:
#   TOOLDB_LIMIT=0 bash run_cairns_once.sh        # index the full catalog
#   BUILD_INDEXES=false bash run_cairns_once.sh   # reuse an existing index
#   SERVE_API=true  bash run_cairns_once.sh       # serve FastAPI instead of UI
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CAIRNS_ROOT="$ROOT_DIR"

# Activate the conda env if available (the env file also hard-codes the python).
if [[ -f "$ROOT_DIR/cairns_env.sh" ]]; then
  source "$ROOT_DIR/cairns_env.sh"
fi
if [[ -f "$CONDA_BASE/bin/activate" ]]; then
  # shellcheck disable=SC1091
  source "$CONDA_BASE/bin/activate" "$CONDA_ENV" 2>/dev/null || true
fi

exec bash "$ROOT_DIR/scripts/hpc_run_stack.sh"
