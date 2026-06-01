"""
CAIRNS — Computational-tool recommendation web app (Streamlit front-end).

This page is the user-facing surface of the Supervisor + KG/QV two-agent RAG
pipeline. It loads the compiled LangGraph (`agents.route_agentic_graph.graph`)
*in-process* and runs every question through:

    intent → supervisor → {KG_lookup, QV_lookup}* → synthesize

so there is no separate API server to babysit. The right-hand rail shows the
evidence the agents actually retrieved (tool cards + matched terms), which is
what makes the recommendation auditable rather than a black box.

Run it with the project launcher:  bash run_app.sh
(or directly:  PYTHONPATH=src streamlit run app/cairns_app.py)
"""
from __future__ import annotations

import asyncio
import os
import sys
import time
import uuid
from pathlib import Path

import streamlit as st

# ── Make `src/` importable no matter where Streamlit is launched from ──────────
ROOT_DIR = Path(__file__).resolve().parents[1]
SRC_DIR = ROOT_DIR / "src"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))


# ── Page config + theme ───────────────────────────────────────────────────────
st.set_page_config(
    page_title="CAIRNS · Tool Recommender",
    page_icon="🧭",
    layout="wide",
    initial_sidebar_state="expanded",
)

CSS = """
<style>
:root {
  --cairns-bg:#0e1117; --cairns-card:#161b26; --cairns-accent:#4f9cf9;
  --cairns-accent2:#7c5cff; --cairns-muted:#8b95a7; --cairns-border:#262d3d;
}
.block-container {padding-top:1.4rem; padding-bottom:3rem; max-width:1300px;}
.cairns-hero{
  background:linear-gradient(120deg,#1b2540 0%,#241b40 55%,#102033 100%);
  border:1px solid var(--cairns-border); border-radius:18px;
  padding:1.4rem 1.6rem; margin-bottom:1.1rem;
}
.cairns-hero h1{margin:0; font-size:1.85rem; letter-spacing:.3px;}
.cairns-hero p{margin:.35rem 0 0; color:var(--cairns-muted); font-size:.95rem;}
.cairns-badge{
  display:inline-block; padding:.18rem .6rem; margin-right:.4rem; margin-top:.6rem;
  border-radius:999px; font-size:.74rem; font-weight:600;
  background:rgba(79,156,249,.14); color:#9ec5ff; border:1px solid rgba(79,156,249,.35);
}
.evi-card{
  background:var(--cairns-card); border:1px solid var(--cairns-border);
  border-left:3px solid var(--cairns-accent); border-radius:12px;
  padding:.7rem .85rem; margin-bottom:.6rem;
}
.evi-card .name{font-weight:700; font-size:.95rem;}
.evi-card .tid{color:var(--cairns-muted); font-size:.74rem; font-family:monospace;}
.evi-card .snip{color:#c4ccda; font-size:.83rem; margin-top:.3rem; line-height:1.35;}
.evi-card .why{color:#9ad0a0; font-size:.74rem; margin-top:.35rem;}
.evi-card .score{float:right; color:#ffcf6b; font-size:.74rem; font-weight:600;}
.src-pill{font-size:.7rem; padding:.05rem .45rem; border-radius:6px; margin-left:.3rem;}
.src-kg{background:rgba(124,92,255,.18); color:#c3b3ff;}
.src-qv{background:rgba(79,156,249,.18); color:#9ec5ff;}
.stChatMessage{border-radius:12px;}
small.meta{color:var(--cairns-muted);}
</style>
"""
st.markdown(CSS, unsafe_allow_html=True)


# ── Heavy, cached singletons ──────────────────────────────────────────────────
@st.cache_resource(show_spinner="Booting the CAIRNS agent graph…")
def load_graph():
    """Import config + compiled graph once per server process."""
    import config  # noqa: F401  (validates env wiring early)
    from agents.route_agentic_graph import graph

    return config, graph


def _service_status(config) -> dict:
    """Lightweight reachability probes for the sidebar status panel."""
    import requests

    status = {}
    try:
        r = requests.get(f"{config.QDRANT_URL}/collections", timeout=2)
        cols = r.json().get("result", {}).get("collections", [])
        names = {c.get("name") for c in cols}
        ok = config.TOOLDB_QDRANT_COLLECTION in names
        status["qdrant"] = ("ok" if ok else "warn",
                            f"{config.TOOLDB_QDRANT_COLLECTION} "
                            f"({'loaded' if ok else 'collection missing'})")
    except Exception as e:
        status["qdrant"] = ("err", f"unreachable: {e.__class__.__name__}")

    if config.MODEL_BACKEND == "ollama":
        try:
            r = requests.get(f"{config.OLLAMA_BASE_URL}/api/tags", timeout=2)
            tags = {m.get("name", "").split(":")[0] for m in r.json().get("models", [])}
            chat = config.OLLAMA_CHAT_MODEL.split(":")[0]
            emb = config.OLLAMA_EMBED_MODEL.split(":")[0]
            miss = [m for m in (chat, emb) if m not in tags]
            status["ollama"] = ("ok" if not miss else "warn",
                                "ready" if not miss else f"pull needed: {', '.join(miss)}")
        except Exception as e:
            status["ollama"] = ("err", f"unreachable: {e.__class__.__name__}")
    else:
        status["llm"] = ("ok", f"backend={config.MODEL_BACKEND}")

    kg_path = Path(config.KG_SQLITE_PATH)
    status["kg"] = (("ok", "built") if kg_path.exists()
                    else ("err", "tooldb_kg.sqlite missing — run build_indexes.sh"))
    return status


@st.cache_resource
def _get_event_loop():
    """One persistent event loop for the whole Streamlit process.

    Creating + closing a fresh loop on every turn (the previous approach) breaks
    the async Ollama/Qdrant clients: langchain caches loop-bound resources on the
    first call, so the second turn — running on a new loop after the first was
    closed — raises 'Event loop is closed'. A single long-lived loop avoids that.
    """
    loop = asyncio.new_event_loop()
    asyncio.set_event_loop(loop)
    return loop


def run_graph_sync(graph, question: str, chat_history: list, thread_id: str) -> dict:
    """Invoke the async LangGraph from Streamlit's sync context.

    Each call uses a UNIQUE thread_id (passed in). The checkpointer must not
    carry KG/QV 'done' flags across turns — if it did, the supervisor would see
    the previous turn's kg_done/qv_done and skip retrieval entirely. Conversation
    context flows through chat_history instead, so per-turn threads are correct.
    """
    cfg = {"configurable": {"thread_id": thread_id}}
    payload = {"input": question, "chat_history": chat_history}

    async def _go():
        return await graph.ainvoke(payload, config=cfg)

    loop = _get_event_loop()
    return loop.run_until_complete(_go())


def extract_answer(result: dict) -> str:
    out = result.get("output")
    if out is None:
        return "_(no answer was produced — check the evidence panel and service status)_"
    return getattr(out, "content", str(out))


def collect_evidence(result: dict) -> list[dict]:
    """Pull a unified, deduped evidence list out of the final state's extra dict."""
    extra = result.get("extra", {}) or {}
    cards = extra.get("evidence_cards")
    if cards:
        return cards
    kg = (extra.get("kg_result") or {}).get("evidence_cards", [])
    qv = (extra.get("qv_result") or {}).get("evidence_cards", [])
    by_id = {}
    for src, lst in (("kg", kg), ("qv", qv)):
        for c in lst:
            tid = str(c.get("tool_id", "")).strip()
            if not tid:
                continue
            c = {**c}
            c.setdefault("_sources", set())
            existing = by_id.get(tid)
            if existing:
                existing["_sources"].add(src)
                existing["score"] = max(existing.get("score", 0), c.get("score", 0))
            else:
                c["_sources"] = {src}
                by_id[tid] = c
    return sorted(by_id.values(), key=lambda x: float(x.get("score", 0)), reverse=True)


def render_evidence(cards: list[dict], extra: dict):
    if not cards:
        st.info("No ToolDB evidence was retrieved for the last query.")
        return
    st.caption(f"{len(cards)} evidence-backed tools retrieved")
    for c in cards[:25]:
        name = (c.get("name") or c.get("tool_id") or "—").strip()
        tid = str(c.get("tool_id", "")).strip()
        snip = (c.get("snippet") or "").strip()
        score = float(c.get("score", 0))
        why = c.get("why_matched") or []
        srcs = c.get("_sources", set())
        pills = "".join(
            f"<span class='src-pill src-{s}'>{s.upper()}</span>" for s in sorted(srcs)
        )
        why_html = (
            f"<div class='why'>↳ {'; '.join(map(str, why[:2]))}</div>" if why else ""
        )
        st.markdown(
            f"""<div class='evi-card'>
                  <span class='score'>{score:.2f}</span>
                  <span class='name'>{name}</span>{pills}<br>
                  <span class='tid'>[{tid}]</span>
                  <div class='snip'>{snip[:280]}</div>
                  {why_html}
                </div>""",
            unsafe_allow_html=True,
        )
    terms = (extra.get("matched_terms")
             or (extra.get("kg_result") or {}).get("matched_terms") or [])
    if terms:
        st.markdown("**Matched terms**")
        st.markdown(" ".join(f"`{t}`" for t in terms[:20]))


# ── Session state ─────────────────────────────────────────────────────────────
if "messages" not in st.session_state:
    st.session_state.messages = []          # list[{role, content}]
if "history_pairs" not in st.session_state:
    st.session_state.history_pairs = []     # list[[user, assistant]] for the graph
if "thread_id" not in st.session_state:
    st.session_state.thread_id = f"ui-{uuid.uuid4().hex[:8]}"
if "last_extra" not in st.session_state:
    st.session_state.last_extra = {}
if "last_cards" not in st.session_state:
    st.session_state.last_cards = []


# ── Boot ──────────────────────────────────────────────────────────────────────
config, graph = load_graph()


# ── Sidebar ───────────────────────────────────────────────────────────────────
with st.sidebar:
    st.markdown("### ⚙️ Runtime")
    statuses = _service_status(config)
    icon = {"ok": "🟢", "warn": "🟡", "err": "🔴"}
    for key, (level, msg) in statuses.items():
        st.markdown(f"{icon[level]} **{key}** — <small class='meta'>{msg}</small>",
                    unsafe_allow_html=True)

    st.divider()
    st.markdown("### 🧠 Backend")
    st.markdown(
        f"<small class='meta'>chat: <code>{config.GEN_MODEL_NAME}</code><br>"
        f"embed: <code>{config.EMB_MODEL_NAME}</code><br>"
        f"backend: <code>{config.MODEL_BACKEND}</code></small>",
        unsafe_allow_html=True,
    )

    st.divider()
    st.markdown("### 💡 Try asking")
    examples = [
        "Recommend Linux tools for RNA-seq differential expression",
        "Which Python tools handle FASTQ quality control?",
        "Give me 3 open-source variant calling tools",
        "Tools for single-cell RNA-seq clustering in R",
    ]
    for ex in examples:
        if st.button(ex, use_container_width=True, key=f"ex-{ex[:12]}"):
            st.session_state._pending = ex

    st.divider()
    if st.button("🗑️ Clear conversation", use_container_width=True):
        st.session_state.messages = []
        st.session_state.history_pairs = []
        st.session_state.last_extra = {}
        st.session_state.last_cards = []
        st.session_state.thread_id = f"ui-{uuid.uuid4().hex[:8]}"
        st.rerun()


# ── Header ────────────────────────────────────────────────────────────────────
st.markdown(
    """
    <div class="cairns-hero">
      <h1>🧭 CAIRNS — Computational Tool Recommender</h1>
      <p>Ask in plain language and get <b>evidence-grounded</b> tool recommendations,
      retrieved from ToolDB by a knowledge-graph agent and a semantic-search agent,
      coordinated by a supervisor.</p>
      <span class="cairns-badge">Supervisor + KG/QV RAG</span>
      <span class="cairns-badge">Grounded in ToolDB</span>
      <span class="cairns-badge">Citations as [tool_id]</span>
    </div>
    """,
    unsafe_allow_html=True,
)

chat_col, evi_col = st.columns([0.62, 0.38], gap="large")


# ── Render prior turns ────────────────────────────────────────────────────────
with chat_col:
    for m in st.session_state.messages:
        with st.chat_message(m["role"], avatar="🧭" if m["role"] == "assistant" else "🧑‍🔬"):
            st.markdown(m["content"])

with evi_col:
    st.markdown("#### 🔎 Retrieved evidence")
    render_evidence(st.session_state.last_cards, st.session_state.last_extra)


# ── Handle input (chat box or example button) ─────────────────────────────────
prompt = st.chat_input("Describe your task, data, OS, language, constraints…")
if not prompt and st.session_state.get("_pending"):
    prompt = st.session_state.pop("_pending")

if prompt:
    st.session_state.messages.append({"role": "user", "content": prompt})
    with chat_col:
        with st.chat_message("user", avatar="🧑‍🔬"):
            st.markdown(prompt)

        with st.chat_message("assistant", avatar="🧭"):
            placeholder = st.empty()
            placeholder.markdown("_Routing through intent → supervisor → KG/QV → synthesize…_")
            t0 = time.time()
            try:
                # Fresh thread_id per turn so the checkpointer never carries
                # the previous turn's kg_done/qv_done into this run. Context is
                # preserved via history_pairs, not the checkpointer.
                turn_thread_id = f"{st.session_state.thread_id}-{uuid.uuid4().hex[:6]}"
                result = run_graph_sync(
                    graph,
                    prompt,
                    st.session_state.history_pairs,
                    turn_thread_id,
                )
                answer = extract_answer(result)
                extra = result.get("extra", {}) or {}
                cards = collect_evidence(result)
            except Exception as e:  # surface failures instead of a blank box
                answer = (
                    f"⚠️ The pipeline raised **{e.__class__.__name__}**: `{e}`\n\n"
                    "Check the sidebar service status — usually Qdrant/Ollama is "
                    "not up or the ToolDB index has not been built yet."
                )
                extra, cards = {}, []
            dt = time.time() - t0
            placeholder.markdown(answer + f"\n\n<small class='meta'>⏱ {dt:.1f}s</small>",
                                 unsafe_allow_html=True)

    st.session_state.messages.append({"role": "assistant", "content": answer})
    st.session_state.history_pairs.append([prompt, answer])
    st.session_state.last_extra = extra
    st.session_state.last_cards = cards
    st.rerun()
