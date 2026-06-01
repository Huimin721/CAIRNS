#!/usr/bin/env bash
set -euo pipefail

AGENT_BASE_URL="${AGENT_BASE_URL:-http://127.0.0.1:8099}"
KG_BASE_URL="${KG_BASE_URL:-http://127.0.0.1:8094}"
QVKG_BASE_URL="${QVKG_BASE_URL:-http://127.0.0.1:8005}"
ROOT_URL="${ROOT_URL:-/agent}"

agent_endpoint="${AGENT_BASE_URL%/}${ROOT_URL%/}/invoke_test"
kg_endpoint="${KG_BASE_URL%/}/kg-app/invoke"
qvkg_endpoint="${QVKG_BASE_URL%/}/qvkg-app/invoke"

run_post() {
  local name="$1"
  local url="$2"
  local payload="$3"
  local out_file
  out_file="$(mktemp)"

  local code
  code="$(curl -sS -o "$out_file" -w "%{http_code}" -X POST "$url" \
    -H "Content-Type: application/json" \
    -d "$payload")"

  if [[ "$code" != "200" ]]; then
    echo "[FAIL] $name ($url) returned HTTP $code"
    cat "$out_file"
    rm -f "$out_file"
    exit 1
  fi

  echo "[PASS] $name ($url)"
  cat "$out_file"
  echo
  rm -f "$out_file"
}

run_post \
  "agent_server" \
  "$agent_endpoint" \
  '{"query":"Find Linux-compatible RNA-seq tools"}'

run_post \
  "kg_app_server" \
  "$kg_endpoint" \
  '{"input":{"input":"Find Python tools for FASTQ processing on Linux","chat_history":[]}}'

run_post \
  "qvkg_app_server" \
  "$qvkg_endpoint" \
  '{"input":{"input":"Recommend free tools for genome assembly","chat_history":[]}}'

echo "Smoke tests completed."
