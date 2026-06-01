from __future__ import annotations

import argparse
from pathlib import Path
import sys

from falkordb import FalkorDB

ROOT_DIR = Path(__file__).resolve().parents[1]
SRC_DIR = ROOT_DIR / "src"
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import config as app_config
from tooldb_utils import (
    as_text,
    collect_text_list,
    ensure_list,
    extract_io_data,
    extract_papers,
    load_json_array,
    normalize_entity,
    normalize_tool_id,
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Build ToolDB KG into Redis/FalkorDB graph.")
    parser.add_argument("--input", dest="input_path", default=app_config.TOOLDB_JSON_PATH)
    parser.add_argument("--redis-host", dest="redis_host", default=app_config.REDIS_HOST)
    parser.add_argument("--redis-port", dest="redis_port", type=int, default=app_config.REDIS_PORT)
    parser.add_argument("--redis-password", dest="redis_password", default=app_config.REDIS_PASSWORD)
    parser.add_argument("--graph-name", dest="graph_name", default=app_config.REDIS_GRAPH_NAME or "tooldb")
    parser.add_argument("--clear", action="store_true", help="Delete all existing nodes and edges first")
    parser.add_argument("--limit", dest="limit", type=int, default=0)
    return parser.parse_args()


def _escape(value: str) -> str:
    return (value or "").replace("\\", "\\\\").replace("'", "\\'")


def _q(value: str) -> str:
    return f"'{_escape(value)}'"


def merge_node(graph, label: str, key_name: str, key_value: str, properties: dict):
    assignments = ", ".join([f"n.{k} = {_q(str(v))}" for k, v in properties.items() if v not in (None, "")])
    cypher = f"MERGE (n:{label} {{{key_name}: {_q(key_value)}}})"
    if assignments:
        cypher += f" SET {assignments}"
    graph.query(cypher)


def merge_edge(graph, source_label: str, source_key: str, source_value: str, edge: str, target_label: str, target_key: str, target_value: str):
    cypher = (
        f"MATCH (a:{source_label} {{{source_key}: {_q(source_value)}}}), "
        f"(b:{target_label} {{{target_key}: {_q(target_value)}}}) "
        f"MERGE (a)-[:{edge}]->(b)"
    )
    graph.query(cypher)


def load_tool(graph, record: dict):
    tool_id = normalize_tool_id(record)
    if not tool_id:
        return

    tool_name = as_text(record.get("name")) or tool_id
    tool_description = as_text(record.get("description"))
    identifier = as_text(record.get("identifier"))
    merge_node(
        graph,
        label="Tool",
        key_name="tool_id",
        key_value=tool_id,
        properties={
            "tool_id": tool_id,
            "identifier": identifier,
            "name": tool_name,
            "description": tool_description,
            "url": as_text(record.get("url")),
        },
    )

    for topic in [normalize_entity(item) for item in ensure_list(record.get("topicCategory"))]:
        node_id = topic["id"] or topic["name"]
        if not node_id:
            continue
        merge_node(
            graph,
            label="EDAM_TOPIC",
            key_name="node_id",
            key_value=node_id,
            properties={"node_id": node_id, "name": topic["name"], "url": topic["url"]},
        )
        merge_edge(graph, "Tool", "tool_id", tool_id, "HAS_TOPIC", "EDAM_TOPIC", "node_id", node_id)

    for operation in [normalize_entity(item) for item in ensure_list(record.get("featureList"))]:
        node_id = operation["id"] or operation["name"]
        if not node_id:
            continue
        merge_node(
            graph,
            label="EDAM_OPERATION",
            key_name="node_id",
            key_value=node_id,
            properties={"node_id": node_id, "name": operation["name"], "url": operation["url"]},
        )
        merge_edge(graph, "Tool", "tool_id", tool_id, "HAS_OPERATION", "EDAM_OPERATION", "node_id", node_id)

    io_data = extract_io_data(record)
    for io_item in io_data["inputs"]:
        for fmt in io_item["formats"]:
            fmt_id = fmt["id"] or fmt["name"]
            if not fmt_id:
                continue
            merge_node(
                graph,
                label="FORMAT",
                key_name="node_id",
                key_value=fmt_id,
                properties={"node_id": fmt_id, "name": fmt["name"], "url": fmt["url"]},
            )
            merge_edge(graph, "Tool", "tool_id", tool_id, "HAS_INPUT_FORMAT", "FORMAT", "node_id", fmt_id)

    for io_item in io_data["outputs"]:
        for fmt in io_item["formats"]:
            fmt_id = fmt["id"] or fmt["name"]
            if not fmt_id:
                continue
            merge_node(
                graph,
                label="FORMAT",
                key_name="node_id",
                key_value=fmt_id,
                properties={"node_id": fmt_id, "name": fmt["name"], "url": fmt["url"]},
            )
            merge_edge(graph, "Tool", "tool_id", tool_id, "HAS_OUTPUT_FORMAT", "FORMAT", "node_id", fmt_id)

    for language in collect_text_list(record.get("programmingLanguage")):
        merge_node(graph, "LANGUAGE", "name", language, {"name": language})
        merge_edge(graph, "Tool", "tool_id", tool_id, "USES_LANGUAGE", "LANGUAGE", "name", language)

    for category in collect_text_list(record.get("applicationCategory")):
        merge_node(graph, "APP_CATEGORY", "name", category, {"name": category})
        merge_edge(graph, "Tool", "tool_id", tool_id, "HAS_APP_CATEGORY", "APP_CATEGORY", "name", category)

    for os_name in collect_text_list(record.get("operatingSystem")):
        merge_node(graph, "OS", "name", os_name, {"name": os_name})
        merge_edge(graph, "Tool", "tool_id", tool_id, "RUNS_ON", "OS", "name", os_name)

    for paper in extract_papers(record):
        merge_node(
            graph,
            label="PAPER",
            key_name="paper_id",
            key_value=paper["paper_id"],
            properties={
                "paper_id": paper["paper_id"],
                "doi": paper.get("doi", ""),
                "pmid": paper.get("pmid", ""),
                "title": paper.get("title", ""),
                "abstract": paper.get("abstract", ""),
            },
        )
        merge_edge(graph, "Tool", "tool_id", tool_id, "CITES", "PAPER", "paper_id", paper["paper_id"])


def query_scalar(graph, query: str) -> int:
    result = graph.query(query)
    if not result.result_set:
        return 0
    return int(result.result_set[0][0])


def print_verification(graph):
    print("Node counts:")
    for label in ("Tool", "EDAM_TOPIC", "EDAM_OPERATION", "FORMAT", "LANGUAGE", "APP_CATEGORY", "OS", "PAPER"):
        count = query_scalar(graph, f"MATCH (n:{label}) RETURN count(n)")
        print(f"  {label}: {count}")

    print("Edge counts:")
    for edge in (
        "HAS_TOPIC",
        "HAS_OPERATION",
        "HAS_INPUT_FORMAT",
        "HAS_OUTPUT_FORMAT",
        "USES_LANGUAGE",
        "HAS_APP_CATEGORY",
        "RUNS_ON",
        "CITES",
    ):
        count = query_scalar(graph, f"MATCH ()-[r:{edge}]->() RETURN count(r)")
        print(f"  {edge}: {count}")

    sample = graph.query(
        "MATCH (t:Tool)-[r]->(n) RETURN t.tool_id, type(r), labels(n), n.name LIMIT 5"
    )
    print("Sample traversals:")
    for row in sample.result_set:
        print(f"  {row[0]} -[{row[1]}]-> {row[2]} :: {row[3]}")


def main():
    args = parse_args()
    if not args.input_path:
        raise ValueError("Missing --input path. Provide ToolDB JSON via --input or TOOLDB_JSON_PATH env var.")

    records = load_json_array(args.input_path)
    if args.limit and args.limit > 0:
        records = records[: args.limit]

    redis = FalkorDB(
        host=args.redis_host,
        port=args.redis_port,
        password=args.redis_password,
    )
    graph = redis.select_graph(args.graph_name)

    if args.clear:
        graph.query("MATCH (n) DELETE n")

    for idx, record in enumerate(records, start=1):
        load_tool(graph, record)
        if idx % 100 == 0:
            print(f"Loaded tools: {idx}/{len(records)}")

    print(f"Loaded tools: {len(records)}")
    print_verification(graph)


if __name__ == "__main__":
    main()
