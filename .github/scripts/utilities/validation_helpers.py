"""Shared helpers for cross-component validation scripts.

Stateless, lightweight utilities for kubectl / AWS CLI execution,
Kafka broker discovery, Milvus in-pod inspection, log searching,
and Windows-safe filename sanitisation.

These helpers are intentionally decoupled from ``SanityBase`` so that
both the existing per-component sanity scripts *and* the cross-component
EM / Kafka / Milvus validation can share common logic without tying
everything to the SanityBase reporting model.

All functions are **read-only** — they never create, modify, or delete
any Kubernetes or AWS resource.  Secret values are never logged.
"""

from __future__ import annotations

import json
import re
import subprocess
import textwrap
from typing import Final

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------
KUBECTL_TIMEOUT: Final[int] = 30
KUBECTL_EXEC_TIMEOUT: Final[int] = 60
AWS_CLI_TIMEOUT: Final[int] = 30
DEFAULT_LOG_TAIL: Final[int] = 200

_ILLEGAL_FILENAME_RE = re.compile(r'[/\\:"\'*?<>|]+')


# ============================================================================
# Low-level command runners
# ============================================================================

def run_kubectl(*args: str, timeout: int = KUBECTL_TIMEOUT) -> subprocess.CompletedProcess[str]:
    """Run a ``kubectl`` command and return the :class:`CompletedProcess`.

    Returns a synthetic ``CompletedProcess`` on timeout or missing binary
    instead of raising, so callers can always inspect *returncode*.
    """
    cmd = ["kubectl", *args]
    try:
        return subprocess.run(cmd, capture_output=True, text=True,
                              timeout=timeout, check=False)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(cmd, 124, "",
                                           f"TIMEOUT after {timeout}s")
    except FileNotFoundError:
        return subprocess.CompletedProcess(cmd, 127, "",
                                           "kubectl not found in PATH")
    except OSError as exc:
        return subprocess.CompletedProcess(cmd, 1, "", f"OSError: {exc}")


def run_aws(*args: str, timeout: int = AWS_CLI_TIMEOUT) -> subprocess.CompletedProcess[str]:
    """Run an ``aws`` CLI command and return the :class:`CompletedProcess`."""
    cmd = ["aws", *args]
    try:
        return subprocess.run(cmd, capture_output=True, text=True,
                              timeout=timeout, check=False)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(cmd, 124, "",
                                           f"TIMEOUT after {timeout}s")
    except FileNotFoundError:
        return subprocess.CompletedProcess(cmd, 127, "",
                                           "aws CLI not found in PATH")
    except OSError as exc:
        return subprocess.CompletedProcess(cmd, 1, "", f"OSError: {exc}")


def kubectl_exec(ns: str, pod: str, command: str, *,
                 container: str | None = None,
                 timeout: int = KUBECTL_EXEC_TIMEOUT
                 ) -> subprocess.CompletedProcess[str]:
    """Run ``kubectl exec`` inside *pod* in *ns* and return the result."""
    a: list[str] = ["exec", "-n", ns]
    if container:
        a.extend(["-c", container])
    a.extend([pod, "--", "sh", "-c", command])
    return run_kubectl(*a, timeout=timeout)


# ============================================================================
# Pod / container helpers
# ============================================================================

def get_pods(ns: str) -> list[str]:
    """Return a list of pod names in *ns*."""
    r = run_kubectl("get", "pods", "-n", ns, "-o",
                    r"jsonpath={range .items[*]}{.metadata.name}{'\n'}{end}")
    return [p.strip() for p in (r.stdout or "").splitlines() if p.strip()]


def get_containers(ns: str, pod: str) -> list[str]:
    """Return container names for *pod* in *ns*."""
    r = run_kubectl("get", "pod", pod, "-n", ns,
                    "-o", "jsonpath={.spec.containers[*].name}")
    return (r.stdout or "").strip().split() if r.returncode == 0 else []


def get_logs(ns: str, pod: str, *, container: str | None = None,
             previous: bool = False, tail: int = DEFAULT_LOG_TAIL,
             since: str | None = None) -> str:
    """Retrieve the last *tail* log lines from *pod* in *ns*."""
    a = ["logs", pod, "-n", ns, "--tail", str(tail)]
    if container:
        a.extend(["-c", container])
    else:
        a.append("--all-containers=true")
    if previous:
        a.append("--previous")
    if since:
        # kubectl uses --since for relative durations (for example 30m) and
        # --since-time for RFC3339 timestamps.  Accept both through the shared
        # --since option so every caller gets the same bounded-log behavior.
        if re.fullmatch(r"\d+(?:s|m|h)", since.strip()):
            a.extend(["--since", since.strip()])
        else:
            a.extend(["--since-time", since.strip()])
    r = run_kubectl(*a, timeout=KUBECTL_TIMEOUT)
    return r.stdout or "" if r.returncode == 0 else ""


# ============================================================================
# Kafka helpers — read-only, reuses broker discovery from kafka_smoke_test.py
# ============================================================================

def discover_kafka_broker(ns: str) -> tuple[str, str | None]:
    """Discover a Kafka broker pod in *ns*.

    Returns ``(broker_pod_name, kafka_container_name)`` or ``("", None)``
    if no broker is found.

    Mirrors the discovery heuristic in ``kafka_smoke_test.py`` without
    importing the module (which would trigger ``SanityBase`` init).
    """
    all_p = get_pods(ns)
    broker = ""
    for pat in ("kafka-cluster-kafka-brokers-0",
                "kafka-cluster-kafka-0", "-kafka-0"):
        m = [p for p in all_p if pat in p]
        if m:
            broker = m[0]
            break
    if not broker:
        skip = ("operator", "exporter", "connect", "zookeeper", "entity")
        cands = [p for p in all_p
                 if "kafka" in p.lower()
                 and not any(s in p.lower() for s in skip)]
        broker = cands[0] if cands else ""
    if not broker:
        return "", None
    ctrs = get_containers(ns, broker)
    kc = "kafka" if "kafka" in ctrs else (ctrs[0] if ctrs else None)
    return broker, kc


def discover_kafka_bin(ns: str, broker: str, container: str | None) -> str:
    """Find the path to Kafka CLI binaries inside *broker*."""
    for cand in ("/opt/kafka/bin", "/usr/local/bin", "/usr/bin"):
        t = kubectl_exec(ns, broker,
                         f"test -f {cand}/kafka-topics.sh && echo found",
                         container=container)
        if "found" in (t.stdout or ""):
            return cand
    return "/opt/kafka/bin"


def list_kafka_topics(ns: str, broker: str, container: str | None,
                      kafka_bin: str, bootstrap: str = "localhost:9092"
                      ) -> str:
    """List all Kafka topics via ``kafka-topics.sh --list``.

    Returns the raw stdout text.
    """
    r = kubectl_exec(ns, broker,
                     f"{kafka_bin}/kafka-topics.sh --bootstrap-server "
                     f"{bootstrap} --list 2>&1",
                     container=container)
    return r.stdout or ""


def describe_kafka_topic(ns: str, broker: str, container: str | None,
                         kafka_bin: str, topic: str,
                         bootstrap: str = "localhost:9092"
                         ) -> str:
    """Describe a single Kafka topic.  Returns raw stdout."""
    r = kubectl_exec(ns, broker,
                     f"{kafka_bin}/kafka-topics.sh --bootstrap-server "
                     f"{bootstrap} --describe --topic {topic} 2>&1",
                     container=container)
    return r.stdout or ""


def parse_kafka_topic_description(raw: str) -> dict[str, object]:
    """Parse topic summary and partition leadership from Kafka CLI output."""
    parsed: dict[str, object] = {
        "topic": None,
        "partition_count": None,
        "replication_factor": None,
        "partitions": [],
    }
    summary = re.search(
        r"Topic:\s*(\S+).*?PartitionCount:\s*(\d+).*?"
        r"ReplicationFactor:\s*(\d+)",
        raw,
    )
    if summary:
        parsed.update(
            topic=summary.group(1),
            partition_count=int(summary.group(2)),
            replication_factor=int(summary.group(3)),
        )
    partitions: list[dict[str, object]] = []
    for line in raw.splitlines():
        match = re.search(
            r"Topic:\s*(\S+)\s+Partition:\s*(\d+)\s+Leader:\s*(-?\d+)"
            r"\s+Replicas:\s*([0-9,]+)\s+Isr:\s*([0-9,]*)",
            line,
        )
        if not match:
            continue
        partitions.append({
            "topic": match.group(1),
            "partition": int(match.group(2)),
            "leader": int(match.group(3)),
            "replicas": [
                int(value) for value in match.group(4).split(",") if value],
            "isr": [
                int(value) for value in match.group(5).split(",") if value],
        })
    parsed["partitions"] = partitions
    return parsed


def get_kafka_topic_offsets(
    ns: str,
    broker: str,
    container: str | None,
    kafka_bin: str,
    topic: str,
    bootstrap: str = "localhost:9092",
) -> dict[str, object]:
    """Return per-partition end offsets using the existing Kafka executor."""
    commands = (
        f"{kafka_bin}/kafka-get-offsets.sh --bootstrap-server "
        f"{bootstrap} --topic {topic} 2>&1",
        f"{kafka_bin}/kafka-run-class.sh kafka.tools.GetOffsetShell "
        f"--broker-list {bootstrap} --topic {topic} --time -1 2>&1",
    )
    last_raw = ""
    for command in commands:
        result = kubectl_exec(
            ns, broker, command, container=container,
            timeout=KUBECTL_EXEC_TIMEOUT)
        last_raw = result.stdout or ""
        partitions: list[dict[str, int | str]] = []
        for line in last_raw.splitlines():
            match = re.fullmatch(r"\s*(.+):(\d+):(-?\d+)\s*", line)
            if not match:
                continue
            partitions.append({
                "topic": match.group(1),
                "partition": int(match.group(2)),
                "log_end_offset": int(match.group(3)),
            })
        if result.returncode == 0 and partitions:
            return {
                "available": True,
                "partitions": partitions,
                "raw": last_raw,
            }
    return {"available": False, "partitions": [], "raw": last_raw}


def list_kafka_consumer_groups(ns: str, broker: str, container: str | None,
                               kafka_bin: str,
                               bootstrap: str = "localhost:9092"
                               ) -> str:
    """List Kafka consumer groups.  Returns raw stdout."""
    r = kubectl_exec(ns, broker,
                     f"{kafka_bin}/kafka-consumer-groups.sh "
                     f"--bootstrap-server {bootstrap} --list 2>&1",
                     container=container)
    return r.stdout or ""


def describe_kafka_consumer_group(ns: str, broker: str,
                                  container: str | None, kafka_bin: str,
                                  group: str,
                                  bootstrap: str = "localhost:9092"
                                  ) -> str:
    """Describe a Kafka consumer group.  Returns raw stdout."""
    r = kubectl_exec(ns, broker,
                     f"{kafka_bin}/kafka-consumer-groups.sh "
                     f"--bootstrap-server {bootstrap} "
                     f"--describe --group {group} 2>&1",
                     container=container,
                     timeout=KUBECTL_EXEC_TIMEOUT)
    return r.stdout or ""


def parse_consumer_group_description(cg_output: str) -> dict[str, object]:
    """Parse Kafka ``--describe --group`` output without discarding gaps.

    Kafka renders an unavailable committed offset as ``-``.  That is evidence,
    not an empty value, so rows preserve it as ``None`` and expose a dedicated
    ``committed_offset_available`` flag.
    """
    result: dict[str, object] = {
        "state": None,
        "members": None,
        "assignments": [],
        "total_lag": 0,
        "lag_available": False,
        "unavailable_committed_offsets": 0,
    }
    header: list[str] | None = None

    state_match = re.search(
        r"\bstate\s*[:=]\s*([A-Za-z_-]+)", cg_output, flags=re.IGNORECASE)
    if state_match:
        result["state"] = state_match.group(1)
    members_match = re.search(
        r"\bmembers?\s*[:=]\s*(\d+)", cg_output, flags=re.IGNORECASE)
    if members_match:
        result["members"] = int(members_match.group(1))

    assignments: list[dict[str, object]] = []
    total_lag = 0
    lag_available = False
    unavailable = 0
    for raw_line in cg_output.splitlines():
        parts = raw_line.split()
        if not parts:
            continue
        upper = [part.upper().replace("-", "_") for part in parts]
        if "TOPIC" in upper and "PARTITION" in upper and (
                "CURRENT_OFFSET" in upper or "CURRENT-OFFSET" in
                [part.upper() for part in parts]):
            header = upper
            continue
        if header is None or len(parts) < len(header):
            continue

        row = dict(zip(header, parts))
        topic = row.get("TOPIC")
        partition_raw = row.get("PARTITION")
        if topic is None or partition_raw is None:
            continue
        try:
            partition = int(partition_raw)
        except ValueError:
            continue

        def _integer_or_none(value: str | None) -> int | None:
            if value in (None, "-"):
                return None
            try:
                return int(value)
            except ValueError:
                return None

        current_raw = row.get("CURRENT_OFFSET")
        log_end_raw = row.get("LOG_END_OFFSET")
        lag_raw = row.get("LAG")
        current = _integer_or_none(current_raw)
        log_end = _integer_or_none(log_end_raw)
        lag = _integer_or_none(lag_raw)
        committed_available = current_raw not in (None, "-")
        if not committed_available:
            unavailable += 1
        if lag is not None:
            total_lag += lag
            lag_available = True

        consumer_id = row.get("CONSUMER_ID")
        host = row.get("HOST")
        client_id = row.get("CLIENT_ID")
        assignments.append({
            "group": row.get("GROUP"),
            "topic": topic,
            "partition": partition,
            "current_offset": current,
            "current_offset_raw": current_raw,
            "committed_offset_available": committed_available,
            "log_end_offset": log_end,
            "log_end_offset_raw": log_end_raw,
            "lag": lag,
            "lag_raw": lag_raw,
            "consumer_id": consumer_id,
            "host": host,
            "client_id": client_id,
            "assigned": bool(
                consumer_id and consumer_id != "-"
                and host and host != "-"
                and client_id and client_id != "-"),
        })

    if result["members"] is None:
        active_consumers = {
            str(row["consumer_id"]) for row in assignments
            if row.get("consumer_id") not in (None, "-")
        }
        result["members"] = len(active_consumers)
    if result["state"] is None:
        lowered = cg_output.lower()
        if "no active members" in lowered:
            result["state"] = "Empty"
        elif assignments:
            result["state"] = "Stable" if int(result["members"] or 0) else "Empty"
        elif "does not exist" in lowered:
            result["state"] = "Dead"

    result["assignments"] = assignments
    result["total_lag"] = total_lag
    result["lag_available"] = lag_available
    result["unavailable_committed_offsets"] = unavailable
    return result


def parse_consumer_lag(cg_output: str) -> tuple[int, bool]:
    """Compatibility wrapper returning total lag from the structured parser."""
    parsed = parse_consumer_group_description(cg_output)
    return int(parsed["total_lag"]), bool(parsed["lag_available"])


# ============================================================================
# Milvus helpers — read-only, pymilvus-in-pod inspection
# ============================================================================

_PYMILVUS_INSPECT_TEMPLATE: Final[str] = textwrap.dedent(r"""
import json, sys
try:
    from pymilvus import MilvusClient
except ImportError:
    print(json.dumps({"error": "pymilvus not installed"}))
    sys.exit(0)
try:
    client = MilvusClient(uri="%URI%", timeout=15)
    version = "unknown"
    try:
        version = client.get_server_version()
    except Exception:
        pass
    colls = client.list_collections()
    details = []
    for c in colls:
        d = {"name": c}
        try:
            desc = client.describe_collection(c)
            if isinstance(desc, dict):
                flds = desc.get("fields", [])
                d["field_count"] = len(flds)
                d["fields"] = [f.get("name","") for f in flds]
                d["has_bm25"] = any("bm25" in str(fn.get("type","")).lower()
                                    for fn in desc.get("functions", []))
        except Exception as e:
            d["describe_error"] = str(e)[:100]
        try:
            idxs = client.list_indexes(c)
            d["indexes"] = idxs
            for ix in idxs:
                try:
                    d[f"index_{ix}"] = str(client.describe_index(c, ix))[:300]
                except Exception:
                    pass
        except Exception:
            pass
        try:
            st = client.get_collection_stats(c)
            if st:
                d["row_count"] = st.get("row_count", st.get("rowCount", "?"))
        except Exception:
            pass
        try:
            d["load_state"] = str(client.get_load_state(c))
        except Exception:
            pass
        try:
            d["loading_progress"] = str(client.get_loading_progress(c))
        except Exception:
            pass
        details.append(d)
    print(json.dumps({"version": version,
                      "collection_count": len(colls),
                      "collections": details}))
except Exception as e:
    print(json.dumps({"error": f"{type(e).__name__}: {str(e)[:200]}"}))
""").strip()


def generate_milvus_inspect_script(uri: str) -> str:
    """Return a Python script string that inspects Milvus collections.

    The caller is expected to inject this into a pod via ``kubectl exec``.
    """
    return _PYMILVUS_INSPECT_TEMPLATE.replace("%URI%", uri)


def run_milvus_inspect_in_pod(ns: str, pod: str, uri: str,
                              ) -> dict | None:
    """Execute the Milvus inspection script inside *pod* and parse JSON.

    Returns the parsed dict or ``None`` on failure.
    """
    sc = generate_milvus_inspect_script(uri)
    esc = sc.replace("'", "'\\''")
    r = kubectl_exec(ns, pod, f"python3 -c '{esc}'", timeout=60)
    if r.returncode == 0 and (r.stdout or "").strip().startswith("{"):
        try:
            return json.loads(r.stdout.strip())
        except json.JSONDecodeError:
            pass
    return None


def milvus_count_in_pod(milvus_ns: str, pod_ns: str, pod: str,
                        collection: str) -> int | None:
    """Get entity count for *collection* by running pymilvus inside *pod*.

    Returns the row count (``int``) or ``None`` on failure.
    """
    sc = textwrap.dedent(f"""\
import json, sys
try:
    from pymilvus import MilvusClient
    c = MilvusClient(uri="http://milvus.{milvus_ns}.svc.cluster.local:19530",
                     timeout=15)
    if c.has_collection("{collection}"):
        st = c.get_collection_stats("{collection}")
        print(json.dumps({{"count": int(st.get("row_count",
              st.get("rowCount", -1))) if st else -1}}))
    else:
        print(json.dumps({{"count": -1}}))
    c.close()
except Exception as e:
    print(json.dumps({{"count": -1, "error": str(e)[:200]}}))
""")
    esc = sc.replace("'", "'\\''")
    r = kubectl_exec(pod_ns, pod, f"python3 -c '{esc}'", timeout=30)
    if r.returncode == 0 and (r.stdout or "").strip().startswith("{"):
        try:
            cnt = json.loads(r.stdout.strip()).get("count", -1)
            return cnt if cnt >= 0 else None
        except json.JSONDecodeError:
            pass
    return None


def milvus_search_in_pod(milvus_ns: str, pod_ns: str, pod: str,
                         collection: str, ingestion_id: str
                         ) -> tuple[bool, str]:
    """Search for an entity by *ingestion_id* via pymilvus inside *pod*.

    Returns ``(found, error_message)``.
    """
    sc = textwrap.dedent(f"""\
import json, sys
try:
    from pymilvus import MilvusClient
    c = MilvusClient(uri="http://milvus.{milvus_ns}.svc.cluster.local:19530",
                     timeout=15)
    if not c.has_collection("{collection}"):
        print(json.dumps({{"found": False}}))
        sys.exit(0)
    r = c.query(collection_name="{collection}",
                filter='ingestion_id == "{ingestion_id}"',
                output_fields=["ingestion_id"], limit=1)
    print(json.dumps({{"found": bool(r)}}))
    c.close()
except Exception as e:
    print(json.dumps({{"found": False, "error": str(e)[:200]}}))
""")
    esc = sc.replace("'", "'\\''")
    r = kubectl_exec(pod_ns, pod, f"python3 -c '{esc}'", timeout=30)
    if r.returncode == 0 and (r.stdout or "").strip().startswith("{"):
        try:
            d = json.loads(r.stdout.strip())
            return d.get("found", False), d.get("error", "")
        except json.JSONDecodeError:
            pass
    return False, "unreachable"


# ============================================================================
# Text / file helpers
# ============================================================================

def sanitize_filename(name: str) -> str:
    """Convert *name* to a Windows-safe filename."""
    s = name.replace("persistent://", "")
    s = _ILLEGAL_FILENAME_RE.sub("_", s)
    return s.strip("_. ") or "unnamed"


def search_log_lines(text: str, patterns: list[str], *,
                     max_lines: int = 150) -> str:
    """Return matching log lines (masked) for *patterns*.

    Re-used from ``mask_sensitive_data`` in ``utilities/utility.py``.
    """
    # Import lazily to avoid circular dependency at module level
    try:
        from utilities.utility import mask_sensitive_data  # type: ignore[import-untyped]
    except ImportError:
        def mask_sensitive_data(t: str) -> str:  # type: ignore[misc]
            return t

    if not text:
        return ""
    matched: list[str] = []
    seen: set[str] = set()
    for line in text.splitlines():
        ll = line.lower()
        if any(p.lower() in ll for p in patterns):
            m = mask_sensitive_data(line.strip())
            if m and m not in seen:
                seen.add(m)
                matched.append(m)
            if len(matched) >= max_lines:
                matched.append(f"... (truncated at {max_lines})")
                break
    return "\n".join(matched)


def write_artifact(output_dir, filename: str, content: str) -> None:
    """Write *content* to *output_dir*/*filename*, creating parents.

    Content is masked before persistence to avoid clear-text storage of
    potentially sensitive values in generated artifacts.
    """
    from pathlib import Path
    try:
        from utilities.utility import mask_sensitive_data  # type: ignore[import-untyped]
    except ImportError:
        def mask_sensitive_data(t: str) -> str:  # type: ignore[misc]
            return t

    p = Path(output_dir) / filename
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(mask_sensitive_data(content), encoding="utf-8")
