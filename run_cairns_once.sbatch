#!/bin/bash
#SBATCH -J cairns-app
#SBATCH -N 1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=08:00:00
#SBATCH -A chsi
#SBATCH -p chsi-gpu
#SBATCH --gres=gpu:1
#SBATCH -o output/logs/%x-%j.out
#SBATCH -e output/logs/%x-%j.err

# ──────────────────────────────────────────────────────────────────────────────
# Submit the full CAIRNS stack (Qdrant + Ollama + index build + Streamlit) as a
# batch job. After it starts, find the node name in the .out log and open an SSH
# tunnel from your laptop (see START_HERE.md), then browse to localhost:8501.
#
#   cd /path/to/CAIRNS_renew
#   sbatch run_cairns_once.sbatch
#
# Note: edit the #SBATCH -A / -p lines above to match your Slurm account/partition.
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

# Resolve the repo dir from where sbatch was submitted (no hardcoded path).
if [[ -n "${SLURM_SUBMIT_DIR:-}" && -f "${SLURM_SUBMIT_DIR}/run_cairns_once.sh" ]]; then
  REPO_DIR="${SLURM_SUBMIT_DIR}"
else
  REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
cd "$REPO_DIR"
mkdir -p "$REPO_DIR/output/logs"

echo "[sbatch] job=$SLURM_JOB_ID node=$(hostname) repo=$REPO_DIR"
echo "[sbatch] once the app is up, tunnel APP_PORT (default 8501) to this node:"
echo "[sbatch]   ssh -N -J ${USER}@dcc-login.oit.duke.edu ${USER}@$(hostname) -L 8501:127.0.0.1:8501"

exec bash "$REPO_DIR/run_cairns_once.sh"
