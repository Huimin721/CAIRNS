# CAIRNS — Run the tool-recommendation app (step by step)

CAIRNS takes a plain-language question (e.g. *"Recommend Linux tools for
RNA-seq differential expression"*) and returns **evidence-grounded** tool
recommendations. A supervisor routes the question to two retrieval agents — a
**K**nowledge-**G**raph agent (SQLite) and a semantic **Q**uestion-**V**ector
agent (Qdrant) — then synthesizes one grounded answer that cites tools as
`[tool_id]`.

```
intent → supervisor → {KG_lookup, QV_lookup}* → synthesize → answer + evidence
```

---

## 0. One-time setup: tell CAIRNS where your stuff is

All machine-specific paths live in a single **git-ignored** file. Copy the
template and fill in your values:

```bash
cd <path-to-CAIRNS_renew>          # the repo root
cp .cairns_local.env.example .cairns_local.env
# edit .cairns_local.env:
#   CONDA_BASE       → your miniconda install (holds the `ag` env)
#   APPS_DIR         → dir containing qdrant/ and ollama/ binaries
#   TOOLDB_JSON_PATH → your ToolDB catalog JSON
```

`.cairns_local.env` is never committed, so your absolute paths stay private.
Anything you leave unset is auto-detected (e.g. `qdrant`/`ollama` on `PATH`).

---

## What runs where

| Component | How it runs | Port |
|-----------|-------------|------|
| Ollama (LLM + embeddings) | local binary (`$APPS_DIR/ollama/bin/ollama`) | 11434 / 11435* |
| Qdrant (vector store) | local binary (`$APPS_DIR/qdrant/qdrant`) | 6333 |
| SQLite KG | a file: `db_builder/output/tooldb_kg.sqlite` | — |
| Streamlit web app | `app/cairns_app.py` | 8501 |

\* If 11434 is busy (shared node), `cairns_env.sh` auto-falls back to 11435.

> ⚠️ **Run on a compute node, not the login node.** Building the index and
> serving the LLM are heavy. `srun` onto a node first (step 1).

---

## Option A — One command (recommended for the first run)

Brings up Ollama + Qdrant, pulls the models, builds a **300-tool** subset index
(usable in minutes), and launches the web app.

```bash
# 1. Get an interactive GPU node (adjust account/partition for your cluster):
srun -A <account> -p <gpu-partition> --gres=gpu:1 -c 16 --mem=64G --pty bash -i

# 2. Go to the repo and run it:
cd <path-to-CAIRNS_renew>
bash run_cairns_once.sh
```

When it prints `You can now view your Streamlit app…`, the app is live on
port **8501** of that node. Note the node name (`hostname`), then tunnel to it
(Option C).

Useful overrides:

```bash
TOOLDB_LIMIT=0       bash run_cairns_once.sh   # full catalog (slow first time)
BUILD_INDEXES=false  bash run_cairns_once.sh   # reuse an existing index
OLLAMA_CHAT_MODEL=llama3.2:3b bash run_cairns_once.sh   # lighter/faster model
```

---

## Option B — Submit as a batch job

Edit the `#SBATCH -A` / `-p` lines in `run_cairns_once.sbatch` for your cluster, then:

```bash
cd <path-to-CAIRNS_renew>
sbatch run_cairns_once.sbatch

squeue -u "$USER"                     # find the node it landed on
tail -f output/logs/cairns-app-*.out  # header prints the exact tunnel command
```

---

## Option C — Open the app in your laptop browser (SSH tunnel)

The app listens on the **compute node**, so tunnel through the login node.
Replace `<compute-node>` with the node you got (`hostname` on the node) and
`<your-netid>` with your username:

```bash
# Run this on YOUR laptop:
ssh -N -J <your-netid>@<login-host> <your-netid>@<compute-node> -L 8501:127.0.0.1:8501
```

Then open **http://127.0.0.1:8501**.

> If you get `bind [127.0.0.1]:8501: Address already in use`, a previous tunnel
> is still holding the port. Either kill it, or use a different LOCAL port:
> `... -L 8601:127.0.0.1:8501` and browse to `http://127.0.0.1:8601`.

---

## After the first run — fast restarts

The index and models are cached, so to just bring the UI back up:

```bash
cd <path-to-CAIRNS_renew>
bash run_app.sh        # starts services if needed, then the app (no rebuild)
```

---

## Using the app

1. Type a task in plain language — include OS, data format, language, and how
   many options you want, e.g.
   *"Give me 3 open-source Linux tools for FASTQ quality control."*
2. Left pane = the chat answer (tools cited as `[tool_id]`).
3. Right pane (**Retrieved evidence**) = the actual ToolDB cards the agents
   pulled, tagged **KG** / **QV**, with scores and matched terms.
4. Sidebar = live service status (🟢/🟡/🔴) and example buttons.

You can ask follow-up questions; each turn is a fresh graph run with the prior
conversation passed as context.

---

## Troubleshooting

**Port 11434 already in use.** Handled automatically (→ 11435). To force:
`export OLLAMA_BASE_URL="http://127.0.0.1:11435"` before launching.

**`Connection refused` on port 11434 during the build.** Ollama isn't running —
you ran `build_indexes.sh` without starting services, or you're on the login
node. Run `bash scripts/start_services.sh` first (on a compute node), or just
use `bash run_cairns_once.sh`.

**CPU is slow.** Without a GPU each LLM call can take ~40s. Use a GPU node or a
smaller model: `export OLLAMA_CHAT_MODEL="llama3.2:3b"`.

**Sidebar shows 🔴 kg / qdrant.** The index isn't built:
`bash scripts/build_indexes.sh`.

**Rebuild the index from scratch:**

```bash
REUSE_PREPARED_DOCS=false REUSE_EMBEDDINGS=false REUSE_KG=false \
TOOLDB_LIMIT=300 bash scripts/build_indexes.sh
```

**Logs** live in `output/logs/`:
`ollama.log`, `qdrant.log`, `build_indexes.log`, `streamlit.log`.

---

## File map

| File | Purpose |
|------|---------|
| `.cairns_local.env.example` | template for your machine paths (copy → `.cairns_local.env`) |
| `cairns_env.sh` | shared env: auto-detect + env overrides + local file (no hardcoded paths) |
| `app/cairns_app.py` | the Streamlit web app (chat + evidence panel) |
| `run_cairns_once.sh` | one-shot: services → index → app |
| `run_app.sh` | fast UI-only restart |
| `run_cairns_once.sbatch` | submit the whole stack as a batch job |
| `scripts/start_services.sh` | idempotent launcher for Qdrant + Ollama (+ model pulls) |
| `scripts/build_indexes.sh` | prepare docs → embed → Qdrant + SQLite KG (honours `TOOLDB_LIMIT`) |
| `scripts/hpc_run_stack.sh` | orchestrates the three steps above |
