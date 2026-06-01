# CAIRNS (ToolDB Adaptation)

This repository runs CAIRNS as a LangGraph/LangChain multi-agent RAG system with:

- ToolDB-backed vector retrieval in Qdrant
- ToolDB-backed knowledge graph retrieval in FalkorDB/Redis graph
- Pluggable model backend (`ollama` or `openai`) through configuration
- Existing server endpoints preserved:
  - `src/agent_server.py` (port `8099`)
  - `src/kg_app_server.py` (port `8094`)
  - `src/qvkg_app_server.py` (port `8005`)

## Architecture Summary

- `QuestionLookupChain`: retrieves ToolDB evidence cards from Qdrant
- `KGChain`: deterministic ToolDB term matching + graph traversal
- `QVKGChain`: merges KG + QV evidence by `tool_id`
- `LLMFactory`: uses `MODEL_BACKEND` to route chat + embeddings

## Server Run Map (Linux/HPC, No Docker Required)

### 1) Prepare Python environment

```bash
cd /path/to/CAIRNS
python3 -m venv .venv
source .venv/bin/activate
pip install --upgrade pip
pip install -r requirements.txt
export PYTHONPATH=/path/to/CAIRNS/src
```

Or use:

```bash
bash scripts/server_setup.sh
```

### 2) Set model + database environment variables

```bash
export MODEL_BACKEND=ollama
export OLLAMA_BASE_URL=http://127.0.0.1:11434
export OLLAMA_CHAT_MODEL=gemma3
export OLLAMA_EMBED_MODEL=nomic-embed-text
export MODEL_TIMEOUT_SECONDS=120

export QDRANT_URL=http://127.0.0.1:6333
export QDRANT_COLLECTION_NAME=tool_questions
export TOOLDB_QDRANT_COLLECTION=tool_questions

export REDIS_HOST=127.0.0.1
export REDIS_PORT=6379
export REDIS_GRAPH_NAME=tooldb
```

### 3) Start Ollama + Qdrant + FalkorDB from local binaries

Example (HPC-style):

```bash
export OLLAMA_BIN=/path/to/ollama
export QDRANT_BIN=/path/to/qdrant
export FALKORDB_BIN=/path/to/falkordb
export LOG_DIR=/path/to/logs
export QDRANT_STORAGE=/path/to/qdrant_storage_${SLURM_JOB_ID}
mkdir -p "$LOG_DIR" "$QDRANT_STORAGE"

$OLLAMA_BIN serve > "$LOG_DIR/ollama_${SLURM_JOB_ID}.log" 2>&1 &
QDRANT__STORAGE__STORAGE_PATH="$QDRANT_STORAGE" \
  $QDRANT_BIN > "$LOG_DIR/qdrant_${SLURM_JOB_ID}.log" 2>&1 &
$FALKORDB_BIN > "$LOG_DIR/falkordb_${SLURM_JOB_ID}.log" 2>&1 &
```

If FalkorDB is already running elsewhere, only set `REDIS_HOST` and `REDIS_PORT`.

Your existing HPC launch pattern is also supported:

```bash
source /path/to/miniconda3/bin/activate <env-name>
export OLLAMA_MODELS=/path/to/ollama/models
export PYTHONPATH=/path/to/CAIRNS/src:$PYTHONPATH
export MODEL_BACKEND=ollama
export OLLAMA_BASE_URL=http://127.0.0.1:11434
export OLLAMA_CHAT_MODEL=gemma3
export OLLAMA_EMBED_MODEL=nomic-embed-text
/path/to/ollama/bin/ollama serve &
sleep 10
```

### 4) Build ToolDB indexes

```bash
export TOOLDB_JSON_PATH=/path/to/tooldb_records.json
bash scripts/build_indexes.sh
```

Equivalent explicit commands:

```bash
python3 db_builder/tooldb_prepare_docs.py --input "$TOOLDB_JSON_PATH"
python3 db_builder/tooldb_create_embeddings.py
python3 db_builder/qdrant_loader_toodb.py --collection "$TOOLDB_QDRANT_COLLECTION" --qdrant-url "$QDRANT_URL" --recreate
python3 db_builder/build_kg_toodb.py --input "$TOOLDB_JSON_PATH" --graph-name "$REDIS_GRAPH_NAME" --clear
```

### 5) Start API servers

```bash
python3 src/agent_server.py
python3 src/kg_app_server.py
python3 src/qvkg_app_server.py
```

Or start all in one command:

```bash
bash scripts/start_servers.sh
```

### 6) Run smoke tests

```bash
bash scripts/smoke_test_server.sh
```

Full one-command HPC stack (start Ollama/Qdrant, build indexes, start APIs, smoke test):

```bash
export TOOLDB_JSON_PATH=/path/to/tooldb_records.json
export OLLAMA_BIN=/path/to/ollama
export QDRANT_BIN=/path/to/qdrant
bash scripts/hpc_run_stack.sh
```

Equivalent curl tests:

```bash
curl -sS -X POST http://127.0.0.1:8099/agent/invoke_test \
  -H "Content-Type: application/json" \
  -d '{"query":"Find Linux-compatible RNA-seq tools"}'
```

```bash
curl -sS -X POST http://127.0.0.1:8094/kg-app/invoke \
  -H "Content-Type: application/json" \
  -d '{"input":{"input":"Find Python tools for FASTQ processing on Linux","chat_history":[]}}'
```

```bash
curl -sS -X POST http://127.0.0.1:8005/qvkg-app/invoke \
  -H "Content-Type: application/json" \
  -d '{"input":{"input":"Recommend free tools for genome assembly","chat_history":[]}}'
```

## ToolDB Build Scripts

- `db_builder/tooldb_prepare_docs.py`: converts ToolDB JSON to retrieval documents
- `db_builder/tooldb_create_embeddings.py`: creates embeddings via configured backend
- `db_builder/qdrant_loader_toodb.py`: loads embedded docs into Qdrant
- `db_builder/build_kg_toodb.py`: builds ToolDB KG into FalkorDB

## Model Backend Configuration

Primary switch:

```bash
export MODEL_BACKEND=ollama   # or openai
```

Ollama options:

```bash
export OLLAMA_BASE_URL=http://127.0.0.1:11434
export OLLAMA_CHAT_MODEL=gemma3
export OLLAMA_EMBED_MODEL=nomic-embed-text
```

OpenAI-compatible options:

```bash
export MODEL_BACKEND=openai
export OPENAI_API_KEY=...
export OPENAI_BASE_URL=...
export OPENAI_CHAT_MODEL=...
export OPENAI_EMBED_MODEL=...
```

## Prompt Source Note

Prompt resolution priority:
1) Langfuse (if `LANGFUSE_ENABLED=true`)
2) Optional local prompt file (`PROMPTS_FILE`)
3) Built-in default prompts in code

For offline/HPC-only runs, built-in defaults are enough.

Optional Langfuse config:

```bash
export LANGFUSE_ENABLED=true
export LANGFUSE_HOST=...
export LANGFUSE_PUBLIC_KEY=...
export LANGFUSE_SECRET_KEY=...
```

Input guardrails are disabled by default for server robustness:

```bash
export INPUT_GUARD_ENABLED=false
```

## License

MIT
# CAIRNS
