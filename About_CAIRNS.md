# CAIRNS
CAIRNS is an evidence-grounded search assistant for ToolDB. It helps users discover bioinformatics tools and understand why a tool matches their needs by answering questions in natural language.

CAIRNS uses retrieval-augmented generation (RAG), which means answers are generated from retrieved ToolDB evidence instead of unsupported free-form guesses. The system is designed to prefer grounded tool recommendations, explicit constraints, and clear evidence over broad but unverified responses.

## Data Behind CAIRNS

CAIRNS is backed by ToolDB-derived data prepared for two complementary retrieval systems:

1. Vector retrieval documents stored in Qdrant for semantic search.
2. Structured knowledge graph records stored in a graph backend for relationship-based lookup.

The indexed evidence is based on ToolDB metadata such as:

- tool names and identifiers
- descriptions
- operating systems
- programming languages
- topics
- operations
- input and output formats
- application categories

## How CAIRNS Works

CAIRNS answers a request in several stages:

1. Request routing: The system first decides whether the user is asking for documentation about the system itself or asking for a ToolDB lookup question.
2. Intent understanding: For lookup questions, the system extracts the user goal, constraints, and preferred output style.
3. Vector retrieval: CAIRNS performs semantic retrieval over ToolDB-derived documents to find tools and snippets relevant to the question.
4. Knowledge graph retrieval: CAIRNS matches structured terms such as operating system, format, topic, or operation and retrieves connected ToolDB tools from the graph.
5. Evidence merging: Results from vector retrieval and graph retrieval are combined and deduplicated by `tool_id`.
6. Answer generation: The language model generates a response using only the retrieved ToolDB evidence.
7. Citation enforcement: If the draft answer includes missing or invalid citations, the system falls back to a more conservative evidence-backed response.

## What CAIRNS Can Help With

CAIRNS is best suited for questions such as:

- Find Linux-compatible RNA-seq tools.
- Recommend free tools for genome assembly.
- Identify Python tools for FASTQ processing on Linux.
- Compare evidence-backed options for a specific analysis task.
- Narrow tool recommendations using constraints like operating system, file format, programming language, topic, or workflow step.

It can also explain, at a high level, how the current system works and what kinds of ToolDB-backed questions it is designed to answer.

## What CAIRNS Returns

Depending on the endpoint and question type, CAIRNS may return:

- a grounded natural-language answer
- ToolDB evidence cards
- matched knowledge graph terms
- a small knowledge graph subgraph
- conservative fallback text when the retrieved evidence is insufficient

For ToolDB lookup questions, the preferred behavior is to cite tools using the retrieved `tool_id` values and avoid unsupported claims.

## Reliability and Limits

CAIRNS is designed to improve reliability in two ways:

- Evidence grounding: Answers should be based only on retrieved ToolDB context.
- Citation validation: Generated tool citations are checked against the retrieved evidence before the answer is returned.

CAIRNS is still limited by the quality and coverage of the available ToolDB-derived evidence. If the relevant metadata, documentation, or methods details are not present in the indexed sources, the system may return a conservative answer or state that the evidence is insufficient.

## Current Scope

CAIRNS is currently focused on ToolDB-backed tool discovery and evidence-grounded question answering. It is not intended to replace complete product documentation, benchmark papers, or full tool manuals unless those sources are explicitly indexed into the system.
