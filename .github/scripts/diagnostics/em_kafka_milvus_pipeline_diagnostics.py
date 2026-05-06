"""Enterprise Memory -> Kafka -> Milvus Pipeline Diagnostics (Read-Only)

Cross-component diagnostic tool for the EM ingestion pipeline.
Collects runtime evidence from Kubernetes for troubleshooting issues like:
- Kafka consumer timeout (max_poll_interval exceeded)
- Milvus flush failures / etcd connection problems
- DLQ accumulation
- Pod restarts and CrashLoopBackOff

STRICTLY READ-ONLY:
- No kubectl apply/delete/patch/edit/scale/rollout restart
- No Kafka topic create/delete, offset reset, produce
- No Milvus collection create/drop/insert/search/flush/load/release
- No secret values printed

Usage:
    python .github/scripts/diagnostics/em_kafka_milvus_pipeline_diagnostics.py \\
        --env demo01 \\
        --region us-east-1

Output:
    reports/em_kafka_milvus_pipeline/<env>/<timestamp>/
        summary.md
        summary.json
        raw/*.txt
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import textwrap
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Final

# =============================================================================
# sys.path setup
# =============================================================================
_SCRIPT_DIR = Path(__file__).resolve().parent
_SCRIPTS_ROOT = _SCRIPT_DIR.parent
sys.path.insert(0, str(_SCRIPTS_ROOT))

try:
    from utilities.utility import mask_sensitive_data
except ImportError:
    def mask_sensitive_data(text: str) -> str:  # type: ignore[misc]
        if not text:
            return text
        return re.sub(
            r'(?i)(token|password|secret|key|auth|bearer)[=:\s]+["\']?([A-Za-z0-9\-_.]+)',
            r'\1=***MASKED***',
            text,
        )


# =============================================================================
# Constants
# =============================================================================

TOOL_NAME: Final[str] = "EM/Kafka/Milvus Pipeline Diagnostics"
TOOL_VERSION: Final[str] = "2.0.0"

OK: Final[str] = "OK"
WARNING: Final[str] = "WARNING"
CRITICAL: Final[str] = "CRITICAL"

KUBECTL_TIMEOUT: Final[int] = 30
KUBECTL_EXEC_TIMEOUT: Final[int] = 60
DEFAULT_LOG_TAIL_LINES: Final[int] = 300
DEFAULT_RECENT_WINDOW_MINUTES: Final[int] = 180

EM_SEARCH_PATTERNS: Final[list[str]] = [
    "milvus", "insert", "flush", "collection", "get_flush_state",
    "collection not found", "Failed to store embeddings in Milvus",
    "kafka", "consumer", "offset", "rebalance", "retry", "dlq",
    "max_poll_interval", "poll timeout", "session timeout",
    "Failed to republish event for retry",
    "'NoneType' object has no attribute 'send'",
    "Not committing offsets",
    "timeout", "failed", "error", "exception",
    "ingestion_id", "document_id", "completed", "pending",
    "re-polled", "republish",
    "BM25", "bm25_function", "missing BM25 function mapping",
    "chunks created", "embeddings generated",
]

MILVUS_SEARCH_PATTERNS: Final[list[str]] = [
    "flush", "GetFlushState", "get_flush_state",
    "insert", "collection not found",
    "segment", "seal", "sealed", "growing",
    "compact", "compaction",
    "tSafe", "timestamp lag", "channel",
    "pulsar", "etcd", "minio",
    "timeout", "deadline", "unavailable",
    "failed", "error", "panic", "oom", "memory", "killed",
    "connection refused", "no such host",
    "failed to create etcd client",
    "context deadline exceeded",
]

KUBECTL_INFORMATIONAL_PATTERNS: Final[list[str]] = [
    "Defaulted container",
    "Unable to use a TTY",
    "If you don't see a command prompt",
]


# =============================================================================
# Data classes
# =============================================================================

@dataclass
class Finding:
    section: str
    severity: str
    message: str
    details: str = ""


@dataclass
class DiagnosticReport:
    environment: str
    region: str
    timestamp: str
    namespaces: dict[str, str] = field(default_factory=dict)
    kubectl_context: str = ""
    overall_status: str = OK
    overall_reason: str = ""
    findings: list[Finding] = field(default_factory=list)
    raw_files: dict[str, str] = field(default_factory=dict)
    metrics: dict[str, object] = field(default_factory=dict)

    def add_finding(self, section: str, severity: str, message: str, details: str = "") -> None:
        self.findings.append(Finding(section, severity, message, details))
        if severity == CRITICAL and self.overall_status != CRITICAL:
            self.overall_status = CRITICAL
            self.overall_reason = f"{section}: {message}"
        elif severity == WARNING and self.overall_status == OK:
            self.overall_status = WARNING
            self.overall_reason = f"{section}: {message}"

    def to_dict(self) -> dict:
        return {
            "tool": TOOL_NAME,
            "version": TOOL_VERSION,
            "environment": self.environment,
            "region": self.region,
            "timestamp": self.timestamp,
            "namespaces": self.namespaces,
            "kubectl_context": self.kubectl_context,
            "overall_status": self.overall_status,
            "overall_reason": self.overall_reason,
            "findings": [
                {"section": f.section, "severity": f.severity, "message": f.message,
                 "details": f.details[:500] if f.details else ""}
                for f in self.findings
            ],
            "metrics": self.metrics,
            "raw_files": sorted(self.raw_files.keys()),
        }


# =============================================================================
# Helpers - kubectl
# =============================================================================

def _run_kubectl(*args: str, timeout: int = KUBECTL_TIMEOUT) -> subprocess.CompletedProcess[str]:
    cmd = ["kubectl", *args]
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(cmd, 124, "", f"TIMEOUT after {timeout}s")
    except FileNotFoundError:
        return subprocess.CompletedProcess(cmd, 127, "", "kubectl not found in PATH")
    except OSError as e:
        return subprocess.CompletedProcess(cmd, 1, "", f"OSError: {e}")


def _kubectl_exec_in_pod(namespace: str, pod: str, command: str, *,
                         container: str | None = None,
                         timeout: int = KUBECTL_EXEC_TIMEOUT) -> subprocess.CompletedProcess[str]:
    kubectl_args = ["exec", "-n", namespace]
    if container:
        kubectl_args.extend(["-c", container])
    kubectl_args.extend([pod, "--", "sh", "-c", command])
    return _run_kubectl(*kubectl_args, timeout=timeout)


# =============================================================================
# Helpers - text/pod utilities
# =============================================================================

def _is_informational_stderr(stderr: str) -> bool:
    if not stderr or not stderr.strip():
        return True
    lines = stderr.strip().splitlines()
    return all(
        any(pat.lower() in line.lower() for pat in KUBECTL_INFORMATIONAL_PATTERNS)
        for line in lines if line.strip()
    )


def _search_text(text: str, patterns: list[str], *, max_lines: int = 150) -> str:
    if not text:
        return ""
    matched: list[str] = []
    seen: set[str] = set()
    for line in text.splitlines():
        line_lower = line.lower()
        if any(p.lower() in line_lower for p in patterns):
            masked_line = mask_sensitive_data(line.strip())
            if masked_line and masked_line not in seen:
                seen.add(masked_line)
                matched.append(masked_line)
            if len(matched) >= max_lines:
                matched.append(f"... (truncated at {max_lines} matched lines)")
                break
    return "\n".join(matched)


def _count_pattern(text: str, pattern: str) -> int:
    if not text:
        return 0
    return len(re.findall(re.escape(pattern), text, re.IGNORECASE))


def _safe_output(text: str | None) -> str:
    if not text:
        return ""
    return mask_sensitive_data(text)


def _print_status(section: str, severity: str, message: str) -> None:
    icon = {"OK": "[ok]", "WARNING": "[!!]", "CRITICAL": "[XX]"}.get(severity, "[??]")
    print(f"  {icon} {severity:<8} | {section:<25} | {message}")


def _discover_pods(namespace: str) -> list[str]:
    result = _run_kubectl(
        "get", "pods", "-n", namespace,
        "-o", r"jsonpath={range .items[*]}{.metadata.name}{'\n'}{end}",
    )
    return [p.strip() for p in (result.stdout or "").splitlines() if p.strip()]


def _get_pod_containers(namespace: str, pod: str) -> list[str]:
    result = _run_kubectl("get", "pod", pod, "-n", namespace,
                          "-o", "jsonpath={.spec.containers[*].name}")
    if result.returncode != 0:
        return []
    return (result.stdout or "").strip().split()


def _get_pod_restart_counts(namespace: str) -> dict[str, int]:
    result = _run_kubectl(
        "get", "pods", "-n", namespace,
        "-o", r"jsonpath={range .items[*]}{.metadata.name}{'|'}{range .status.containerStatuses[*]}{.restartCount}{','}{end}{'\n'}{end}",
    )
    restarts: dict[str, int] = {}
    for line in (result.stdout or "").splitlines():
        if "|" not in line:
            continue
        pod_name, counts_str = line.split("|", 1)
        pod_name = pod_name.strip()
        counts = [int(c) for c in counts_str.replace(",", " ").split() if c.isdigit()]
        restarts[pod_name] = sum(counts)
    return restarts


def _get_pod_last_restart_times(namespace: str) -> dict[str, str]:
    """Get last state finishedAt for containers that have restarted."""
    result = _run_kubectl(
        "get", "pods", "-n", namespace, "-o", "json",
    )
    last_restart: dict[str, str] = {}
    if result.returncode != 0:
        return last_restart
    try:
        data = json.loads(result.stdout or "{}")
        for item in data.get("items", []):
            pod_name = item.get("metadata", {}).get("name", "")
            statuses = item.get("status", {}).get("containerStatuses", [])
            latest_finished = ""
            for cs in statuses:
                last_state = cs.get("lastState", {})
                terminated = last_state.get("terminated", {})
                finished_at = terminated.get("finishedAt", "")
                if finished_at and finished_at > latest_finished:
                    latest_finished = finished_at
            if latest_finished:
                last_restart[pod_name] = latest_finished
    except (json.JSONDecodeError, KeyError):
        pass
    return last_restart


def _is_recent_restart(finished_at: str, recent_window_minutes: int) -> bool:
    """Check if a finishedAt timestamp is within the recent window."""
    if not finished_at:
        return False
    try:
        # Parse ISO 8601 timestamp
        ts = datetime.fromisoformat(finished_at.replace("Z", "+00:00"))
        now = datetime.now(timezone.utc)
        delta = now - ts
        return delta.total_seconds() < (recent_window_minutes * 60)
    except (ValueError, TypeError):
        return False


def _collect_pod_logs(namespace: str, pod: str, *, container: str | None = None,
                      previous: bool = False, tail: int = DEFAULT_LOG_TAIL_LINES,
                      since: str | None = None) -> str:
    args = ["logs", pod, "-n", namespace, "--tail", str(tail)]
    if container:
        args.extend(["-c", container])
    else:
        args.append("--all-containers=true")
    if previous:
        args.append("--previous")
    if since:
        args.extend(["--since-time", since])
    result = _run_kubectl(*args, timeout=KUBECTL_TIMEOUT)
    return result.stdout or "" if result.returncode == 0 else ""


# =============================================================================
# Enterprise Memory Checks
# =============================================================================

@dataclass
class EMLogStats:
    """Counters extracted from Enterprise Memory logs."""
    ingestion_completed: int = 0
    ingestion_failed: int = 0
    milvus_insert_success: int = 0
    milvus_flush_success: int = 0
    kafka_offset_commits: int = 0
    retry_republish_attempts: int = 0
    failed_republish: int = 0
    not_committing_offsets: int = 0
    max_poll_interval_exceeded: int = 0
    milvus_connection_failures: int = 0
    collection_not_found: int = 0
    bm25_mapping_warnings: int = 0
    chunks_created: int = 0
    embeddings_generated: int = 0


def _analyze_em_logs(text: str) -> EMLogStats:
    """Parse EM logs for success/failure counters."""
    stats = EMLogStats()
    if not text:
        return stats
    text_lower = text.lower()

    stats.ingestion_completed = _count_pattern(text, "COMPLETED") + _count_pattern(text, "ingestion completed")
    stats.ingestion_failed = _count_pattern(text, "ingestion failed") + _count_pattern(text, "FAILED")
    stats.milvus_insert_success = _count_pattern(text, "inserted") + _count_pattern(text, "insert success")
    stats.milvus_flush_success = _count_pattern(text, "flush completed") + _count_pattern(text, "flush success")
    stats.kafka_offset_commits = _count_pattern(text, "offset committed") + _count_pattern(text, "committed offset")
    stats.retry_republish_attempts = _count_pattern(text, "republish") + _count_pattern(text, "re-polled")
    stats.failed_republish = _count_pattern(text, "Failed to republish event for retry")
    stats.not_committing_offsets = _count_pattern(text, "Not committing offsets")
    stats.max_poll_interval_exceeded = _count_pattern(text, "max_poll_interval")
    stats.milvus_connection_failures = _count_pattern(text, "Failed to store embeddings in Milvus")
    stats.collection_not_found = _count_pattern(text, "collection not found")
    stats.bm25_mapping_warnings = _count_pattern(text, "missing BM25 function mapping")
    stats.chunks_created = _count_pattern(text, "chunks created") + _count_pattern(text, "chunk")
    stats.embeddings_generated = _count_pattern(text, "embeddings generated") + _count_pattern(text, "embedding")

    return stats


def _extract_error_examples(text: str, patterns: list[str], *, max_examples: int = 20) -> str:
    """Extract timestamped error examples matching patterns."""
    if not text:
        return ""
    examples: list[str] = []
    for line in text.splitlines():
        line_lower = line.lower()
        if any(p.lower() in line_lower for p in patterns):
            masked = mask_sensitive_data(line.strip())
            if masked:
                examples.append(masked)
            if len(examples) >= max_examples:
                break
    return "\n".join(examples)


def check_enterprise_memory(
    report: DiagnosticReport, namespace: str, output_dir: Path, *,
    since: str | None = None, tail: int = DEFAULT_LOG_TAIL_LINES,
) -> None:
    section = "Enterprise Memory"
    print(f"\n{'='*60}\n  Section: {section}\n{'='*60}")

    raw_dir = output_dir / "raw"
    raw_dir.mkdir(parents=True, exist_ok=True)

    # --- Pods ---
    result = _run_kubectl("get", "pods", "-n", namespace, "-o", "wide")
    pods_text = _safe_output(result.stdout)
    report.raw_files["enterprise_memory_pods.txt"] = pods_text
    (raw_dir / "enterprise_memory_pods.txt").write_text(pods_text, encoding="utf-8")

    if result.returncode != 0:
        report.add_finding(section, CRITICAL, f"Cannot list pods in namespace '{namespace}'", result.stderr or "")
        _print_status(section, CRITICAL, f"Cannot list pods in '{namespace}'")
        return

    pod_lines = pods_text.strip().splitlines()
    crash_pods = [l for l in pod_lines if any(s in l for s in ["CrashLoopBackOff", "Error", "OOMKilled", "ImagePullBackOff"])]
    if crash_pods:
        report.add_finding(section, CRITICAL, f"{len(crash_pods)} pod(s) in unhealthy state", "\n".join(crash_pods))
        _print_status(section, CRITICAL, f"{len(crash_pods)} pod(s) unhealthy")
    else:
        report.add_finding(section, OK, "All pods in expected state")
        _print_status(section, OK, "Pods healthy")

    # --- Images ---
    result = _run_kubectl("get", "pods", "-n", namespace,
        "-o", r"jsonpath={range .items[*]}{.metadata.name}{'|'}{range .spec.containers[*]}{.image}{','}{end}{'\n'}{end}")
    images_text = _safe_output(result.stdout)
    report.raw_files["enterprise_memory_images.txt"] = images_text
    (raw_dir / "enterprise_memory_images.txt").write_text(images_text, encoding="utf-8")

    # --- Collect logs per container ---
    all_pods = _discover_pods(namespace)
    app_pods = [p for p in all_pods if "enterprise-memory" in p and "purge" not in p.lower()]
    if not app_pods:
        app_pods = [p for p in all_pods if "purge" not in p.lower()][:3]

    logs_combined: list[str] = []
    for pod in app_pods[:5]:
        containers = _get_pod_containers(namespace, pod)
        priority_containers = [c for c in containers if not any(s in c.lower() for s in ("dynatrace", "istio", "envoy"))]
        if not priority_containers:
            priority_containers = containers[:2]
        for container in priority_containers[:3]:
            current = _collect_pod_logs(namespace, pod, container=container, since=since, tail=tail)
            if current:
                logs_combined.append(f"=== {pod} / {container} (current) ===\n{current}")
            previous = _collect_pod_logs(namespace, pod, container=container, previous=True, since=since, tail=tail)
            if previous:
                logs_combined.append(f"=== {pod} / {container} (previous) ===\n{previous}")

    all_logs = "\n".join(logs_combined)
    safe_logs = _safe_output(all_logs)
    report.raw_files["enterprise_memory_logs.txt"] = safe_logs
    (raw_dir / "enterprise_memory_logs.txt").write_text(safe_logs, encoding="utf-8")

    if not all_logs.strip():
        report.add_finding(section, WARNING, "No logs collected from Enterprise Memory pods")
        _print_status(section, WARNING, "No logs collected")

    # --- Analyze log statistics ---
    stats = _analyze_em_logs(all_logs)
    report.metrics["em_ingestion_completed"] = stats.ingestion_completed
    report.metrics["em_ingestion_failed"] = stats.ingestion_failed
    report.metrics["em_milvus_insert_success"] = stats.milvus_insert_success
    report.metrics["em_milvus_flush_success"] = stats.milvus_flush_success
    report.metrics["em_kafka_offset_commits"] = stats.kafka_offset_commits
    report.metrics["em_retry_republish"] = stats.retry_republish_attempts
    report.metrics["em_failed_republish"] = stats.failed_republish
    report.metrics["em_not_committing_offsets"] = stats.not_committing_offsets
    report.metrics["em_max_poll_interval_exceeded"] = stats.max_poll_interval_exceeded
    report.metrics["em_milvus_connection_failures"] = stats.milvus_connection_failures
    report.metrics["em_collection_not_found"] = stats.collection_not_found
    report.metrics["em_bm25_mapping_warnings"] = stats.bm25_mapping_warnings
    report.metrics["em_chunks_created"] = stats.chunks_created
    report.metrics["em_embeddings_generated"] = stats.embeddings_generated
    report.metrics["em_pods_found"] = len(all_pods)

    # --- Extract error examples with timestamps ---
    error_patterns = [
        "max_poll_interval", "Failed to store embeddings", "Failed to republish",
        "Not committing offsets", "'NoneType' object has no attribute 'send'",
        "collection not found", "missing BM25 function mapping",
        "timeout", "exception", "error", "rebalance",
    ]
    error_examples = _extract_error_examples(all_logs, error_patterns)
    (raw_dir / "enterprise_memory_error_patterns.txt").write_text(error_examples, encoding="utf-8")
    report.raw_files["enterprise_memory_error_patterns.txt"] = error_examples

    # --- Error pattern search (full) ---
    error_lines = _search_text(all_logs, EM_SEARCH_PATTERNS)
    report.raw_files["enterprise_memory_error_search.txt"] = error_lines
    (raw_dir / "enterprise_memory_error_search.txt").write_text(error_lines, encoding="utf-8")

    # --- Classify findings ---
    em_error_count = 0
    all_lower = all_logs.lower()

    if stats.max_poll_interval_exceeded > 0:
        report.add_finding(section, CRITICAL, f"max_poll_interval exceeded ({stats.max_poll_interval_exceeded} occurrences)")
        _print_status(section, CRITICAL, f"max_poll_interval exceeded ({stats.max_poll_interval_exceeded}x)")
        em_error_count += stats.max_poll_interval_exceeded

    if stats.milvus_connection_failures > 0:
        report.add_finding(section, CRITICAL, f"Failed to store embeddings in Milvus ({stats.milvus_connection_failures} occurrences)")
        _print_status(section, CRITICAL, f"Milvus embedding failure ({stats.milvus_connection_failures}x)")
        em_error_count += stats.milvus_connection_failures

    if "'nonetype' object has no attribute 'send'" in all_lower:
        report.add_finding(section, WARNING, "Retry republish failure: NoneType has no attribute 'send'")
        _print_status(section, WARNING, "Kafka producer NoneType error")
        em_error_count += 1

    if stats.failed_republish > 0:
        report.add_finding(section, WARNING, f"Failed to republish event for retry ({stats.failed_republish} occurrences)")
        _print_status(section, WARNING, f"Republish failures ({stats.failed_republish}x)")
        em_error_count += stats.failed_republish

    if stats.not_committing_offsets > 0:
        report.add_finding(section, WARNING, f"'Not committing offsets' detected ({stats.not_committing_offsets} occurrences)")
        _print_status(section, WARNING, "Offset commit issues")
        em_error_count += stats.not_committing_offsets

    if "rebalance" in all_lower:
        count = _count_pattern(all_logs, "rebalance")
        if count > 0:
            report.add_finding(section, WARNING, f"Consumer rebalance events ({count} mentions)")
            _print_status(section, WARNING, f"Rebalance events: {count}")

    if stats.bm25_mapping_warnings > 0:
        report.add_finding(section, WARNING,
            f"BM25 function mapping missing ({stats.bm25_mapping_warnings} warnings). "
            "Dense vector insert may still work, but BM25/hybrid search may be degraded.")
        _print_status(section, WARNING, f"BM25 mapping warnings: {stats.bm25_mapping_warnings}")

    # --- Success evidence ---
    if stats.ingestion_completed > 0:
        report.add_finding(section, OK, f"Successful ingestions detected in logs ({stats.ingestion_completed} COMPLETED)")
        _print_status(section, OK, f"Ingestions completed: {stats.ingestion_completed}")

    report.metrics["em_error_count"] = em_error_count

    if em_error_count == 0 and not crash_pods:
        report.add_finding(section, OK, "No critical EM ingestion errors in recent logs")
        _print_status(section, OK, "No critical errors")


# =============================================================================
# Kafka Checks
# =============================================================================

def _get_topic_offsets(namespace: str, broker_pod: str, kafka_bin: str,
                       bootstrap: str, topic: str, *,
                       container: str | None = None) -> dict[str, dict[str, int]]:
    """Get earliest and latest offsets for a topic using kafka-get-offsets or GetOffsetShell.

    Returns: {"partition-N": {"earliest": X, "latest": Y}} or empty on failure.
    """
    offsets: dict[str, dict[str, int]] = {}

    # Try kafka-get-offsets.sh first (newer Kafka versions)
    for time_flag, offset_type in [("--time -2", "earliest"), ("--time -1", "latest")]:
        cmd = f"{kafka_bin}/kafka-get-offsets.sh --bootstrap-server {bootstrap} --topic {topic} {time_flag} 2>/dev/null"
        result = _kubectl_exec_in_pod(namespace, broker_pod, cmd, container=container)
        if result.returncode == 0 and result.stdout and ":" in result.stdout:
            for line in result.stdout.strip().splitlines():
                # Format: topic:partition:offset
                parts = line.strip().split(":")
                if len(parts) >= 3:
                    try:
                        partition_key = f"partition-{parts[1]}"
                        offset_val = int(parts[2])
                        if partition_key not in offsets:
                            offsets[partition_key] = {}
                        offsets[partition_key][offset_type] = offset_val
                    except (ValueError, IndexError):
                        continue
            continue

        # Fallback: kafka-run-class.sh kafka.tools.GetOffsetShell
        time_val = "-2" if offset_type == "earliest" else "-1"
        cmd_fallback = (
            f"{kafka_bin}/kafka-run-class.sh kafka.tools.GetOffsetShell "
            f"--broker-list {bootstrap} --topic {topic} --time {time_val} 2>/dev/null"
        )
        result = _kubectl_exec_in_pod(namespace, broker_pod, cmd_fallback, container=container)
        if result.returncode == 0 and result.stdout:
            for line in result.stdout.strip().splitlines():
                parts = line.strip().split(":")
                if len(parts) >= 3:
                    try:
                        partition_key = f"partition-{parts[1]}"
                        offset_val = int(parts[2])
                        if partition_key not in offsets:
                            offsets[partition_key] = {}
                        offsets[partition_key][offset_type] = offset_val
                    except (ValueError, IndexError):
                        continue

    return offsets


def _parse_topic_describe(describe_output: str) -> dict[str, object]:
    """Parse kafka-topics --describe output for partition count, RF, ISR."""
    info: dict[str, object] = {"partitions": 0, "replication_factor": 0, "isr_short": []}
    lines = describe_output.strip().splitlines()
    partition_count = 0
    isr_short: list[str] = []

    for line in lines:
        if "PartitionCount:" in line:
            match = re.search(r'PartitionCount:\s*(\d+)', line)
            if match:
                info["partitions"] = int(match.group(1))
            match = re.search(r'ReplicationFactor:\s*(\d+)', line)
            if match:
                info["replication_factor"] = int(match.group(1))
        elif "Partition:" in line and "Isr:" in line:
            partition_count += 1
            replicas_match = re.search(r'Replicas:\s*([\d,]+)', line)
            isr_match = re.search(r'Isr:\s*([\d,]+)', line)
            if replicas_match and isr_match:
                replicas = set(replicas_match.group(1).split(","))
                isr = set(isr_match.group(1).split(","))
                if isr < replicas:
                    partition_m = re.search(r'Partition:\s*(\d+)', line)
                    p_id = partition_m.group(1) if partition_m else "?"
                    isr_short.append(f"partition-{p_id}")

    if partition_count > 0 and info["partitions"] == 0:
        info["partitions"] = partition_count
    info["isr_short"] = isr_short
    return info


def check_kafka(
    report: DiagnosticReport, namespace: str, topic: str, dlq_topic: str,
    consumer_group: str, output_dir: Path,
) -> None:
    """Collect Kafka diagnostics via exec into broker pod (read-only)."""
    section = "Kafka"
    print(f"\n{'='*60}\n  Section: {section}\n{'='*60}")

    raw_dir = output_dir / "raw"
    raw_dir.mkdir(parents=True, exist_ok=True)

    # --- Discover broker pod ---
    all_pods = _discover_pods(namespace)
    broker_pod = ""
    preferred_patterns = ["kafka-cluster-kafka-brokers-0", "kafka-cluster-kafka-0", "-kafka-brokers-0", "-kafka-0"]
    for pattern in preferred_patterns:
        matches = [p for p in all_pods if pattern in p]
        if matches:
            broker_pod = matches[0]
            break

    if not broker_pod:
        skip_keywords = ["operator", "exporter", "connect", "zookeeper", "entity"]
        broker_candidates = [p for p in all_pods if "kafka" in p.lower() and not any(s in p.lower() for s in skip_keywords)]
        if broker_candidates:
            broker_pod = broker_candidates[0]

    if not broker_pod:
        report.add_finding(section, CRITICAL, f"No Kafka broker pod found in namespace '{namespace}'")
        _print_status(section, CRITICAL, "No broker pod found")
        return

    print(f"  Broker pod: {broker_pod}")

    # --- Container + kafka bin ---
    containers = _get_pod_containers(namespace, broker_pod)
    kafka_container: str | None = "kafka" if "kafka" in containers else (containers[0] if containers else None)

    kafka_bin = ""
    for candidate in ["/opt/kafka/bin", "/usr/local/bin", "/usr/bin"]:
        test_result = _kubectl_exec_in_pod(namespace, broker_pod,
            f"test -f {candidate}/kafka-topics.sh && echo found", container=kafka_container)
        if "found" in (test_result.stdout or ""):
            kafka_bin = candidate
            break
    if not kafka_bin:
        test_result = _kubectl_exec_in_pod(namespace, broker_pod,
            "which kafka-topics.sh 2>/dev/null || which kafka-topics 2>/dev/null", container=kafka_container)
        found_path = (test_result.stdout or "").strip().splitlines()
        if found_path and found_path[0]:
            kafka_bin = str(Path(found_path[0]).parent)
    if not kafka_bin:
        kafka_bin = "/opt/kafka/bin"

    print(f"  Kafka bin: {kafka_bin}")
    bootstrap = "localhost:9092"

    # --- Topics list ---
    topics_cmd = f"{kafka_bin}/kafka-topics.sh --bootstrap-server {bootstrap} --list 2>&1 | grep -i 'document.ingestion' || echo '(no matching topics)'"
    result = _kubectl_exec_in_pod(namespace, broker_pod, topics_cmd, container=kafka_container)
    topics_output = _safe_output(result.stdout)

    if topic.lower() in topics_output.lower():
        report.add_finding(section, OK, f"Ingestion topic '{topic}' exists")
        _print_status(section, OK, f"Topic '{topic}' present")
    elif "(no matching topics)" in topics_output:
        report.add_finding(section, CRITICAL, f"Ingestion topic '{topic}' not found")
        _print_status(section, CRITICAL, f"Topic '{topic}' missing")
    else:
        report.add_finding(section, WARNING, f"Could not confirm topic '{topic}' existence")
        _print_status(section, WARNING, "Topic status uncertain")

    # --- Describe topics ---
    describe_cmd = f"{kafka_bin}/kafka-topics.sh --bootstrap-server {bootstrap} --describe --topic {topic} 2>&1"
    result = _kubectl_exec_in_pod(namespace, broker_pod, describe_cmd, container=kafka_container)
    describe_output = _safe_output(result.stdout)
    topic_info = _parse_topic_describe(describe_output)

    dlq_describe_cmd = f"{kafka_bin}/kafka-topics.sh --bootstrap-server {bootstrap} --describe --topic {dlq_topic} 2>&1"
    result = _kubectl_exec_in_pod(namespace, broker_pod, dlq_describe_cmd, container=kafka_container)
    dlq_describe = _safe_output(result.stdout)
    dlq_topic_info = _parse_topic_describe(dlq_describe)

    full_topics = f"=== Topic List (filtered) ===\n{topics_output}\n\n=== Describe: {topic} ===\n{describe_output}\n\n=== Describe: {dlq_topic} ===\n{dlq_describe}"
    report.raw_files["kafka_topics.txt"] = full_topics
    (raw_dir / "kafka_topics.txt").write_text(full_topics, encoding="utf-8")

    # Topic health warnings
    report.metrics["kafka_topic_partitions"] = topic_info["partitions"]
    report.metrics["kafka_topic_replication_factor"] = topic_info["replication_factor"]
    report.metrics["kafka_topic_isr_short"] = topic_info["isr_short"]

    if topic_info["replication_factor"] == 1:
        report.add_finding(section, WARNING, f"Topic '{topic}' has replication factor 1 (no redundancy)")
        _print_status(section, WARNING, "RF=1 for ingestion topic")

    if topic_info["isr_short"]:
        report.add_finding(section, WARNING, f"Topic '{topic}' has under-replicated partitions: {topic_info['isr_short']}")
        _print_status(section, WARNING, "Under-replicated partitions")

    # DLQ existence
    if "does not exist" in dlq_describe.lower() or (result.returncode != 0 and not dlq_describe.strip()):
        report.add_finding(section, WARNING, f"DLQ topic '{dlq_topic}' does not exist")
        _print_status(section, WARNING, "DLQ topic missing")
    else:
        report.add_finding(section, OK, f"DLQ topic '{dlq_topic}' exists")
        _print_status(section, OK, "DLQ topic present")

    # --- Offset-based topic depth (non-consuming, read-only) ---
    event_offsets = _get_topic_offsets(namespace, broker_pod, kafka_bin, bootstrap, topic, container=kafka_container)
    dlq_offsets = _get_topic_offsets(namespace, broker_pod, kafka_bin, bootstrap, dlq_topic, container=kafka_container)

    event_depth = 0
    for p_data in event_offsets.values():
        earliest = p_data.get("earliest", 0)
        latest = p_data.get("latest", 0)
        event_depth += max(0, latest - earliest)
    report.metrics["kafka_event_topic_depth"] = event_depth

    dlq_depth = 0
    for p_data in dlq_offsets.values():
        earliest = p_data.get("earliest", 0)
        latest = p_data.get("latest", 0)
        dlq_depth += max(0, latest - earliest)
    report.metrics["kafka_dlq_depth"] = dlq_depth
    report.metrics["kafka_dlq_offsets"] = dlq_offsets

    if dlq_depth > 0:
        report.add_finding(section, WARNING, f"DLQ contains {dlq_depth} message(s) (offset-based count)")
        _print_status(section, WARNING, f"DLQ depth: {dlq_depth}")
    elif dlq_offsets:
        report.add_finding(section, OK, "DLQ is empty (offset-based: earliest == latest)")
        _print_status(section, OK, "DLQ empty (offset check)")
    else:
        _print_status(section, WARNING, "Could not determine DLQ depth via offsets")

    # --- Consumer group describe ---
    cg_cmd = f"{kafka_bin}/kafka-consumer-groups.sh --bootstrap-server {bootstrap} --describe --group {consumer_group} 2>&1"
    result = _kubectl_exec_in_pod(namespace, broker_pod, cg_cmd, container=kafka_container, timeout=KUBECTL_EXEC_TIMEOUT)
    cg_output = _safe_output(result.stdout)
    stderr_info = (result.stderr or "").strip()
    if stderr_info and not _is_informational_stderr(stderr_info):
        cg_output += f"\n[stderr]: {_safe_output(stderr_info)}"
    report.raw_files["kafka_consumer_group.txt"] = cg_output
    (raw_dir / "kafka_consumer_group.txt").write_text(cg_output, encoding="utf-8")

    # --- Parse lag ---
    total_lag = 0
    lag_per_partition: dict[str, int] = {}
    consumer_members: list[str] = []
    lag_lines_found = False

    for line in cg_output.splitlines():
        parts = line.split()
        if len(parts) >= 6:
            if parts[0].upper() in ("GROUP", "CONSUMER", "TOPIC"):
                continue
            if topic in parts[1] or parts[1] == topic:
                try:
                    partition = parts[2]
                    current_offset = parts[3]
                    lag_str = parts[5]
                    if lag_str == "-" or current_offset == "-":
                        lag_per_partition[f"partition-{partition}"] = -1
                        continue
                    lag_value = int(lag_str)
                    lag_per_partition[f"partition-{partition}"] = lag_value
                    total_lag += lag_value
                    lag_lines_found = True
                    if len(parts) >= 7 and parts[6] != "-":
                        consumer_members.append(parts[6])
                except (ValueError, IndexError):
                    continue

    report.metrics["kafka_lag_total"] = total_lag
    report.metrics["kafka_lag_per_partition"] = lag_per_partition
    report.metrics["kafka_active_consumers"] = len(set(consumer_members))

    if not lag_lines_found:
        cg_lower = cg_output.lower()
        if "does not exist" in cg_lower:
            report.add_finding(section, WARNING, f"Consumer group '{consumer_group}' does not exist")
            _print_status(section, WARNING, "Consumer group not found")
        elif "has no active members" in cg_lower or "is empty" in cg_lower:
            report.add_finding(section, WARNING, f"Consumer group '{consumer_group}' has no active members")
            _print_status(section, WARNING, "No active consumers")
        elif any(v == -1 for v in lag_per_partition.values()):
            report.add_finding(section, WARNING, "Consumer group shows '-' offsets (consumer may be inactive)")
            _print_status(section, WARNING, "Offsets show '-' (inactive?)")
        else:
            report.add_finding(section, WARNING, "Could not parse lag from consumer group output")
            _print_status(section, WARNING, "Lag not parseable")
    elif total_lag == 0:
        report.add_finding(section, OK, "Consumer group lag is 0 (fully caught up)")
        _print_status(section, OK, "Lag = 0, caught up")
    elif total_lag <= 10:
        report.add_finding(section, WARNING, f"Consumer group lag is {total_lag} (minor backlog)")
        _print_status(section, WARNING, f"Lag = {total_lag}")
    elif total_lag <= 100:
        report.add_finding(section, WARNING, f"Consumer group lag is {total_lag} (moderate backlog)")
        _print_status(section, WARNING, f"Lag = {total_lag}")
    else:
        report.add_finding(section, CRITICAL, f"Consumer group lag is {total_lag} (significant backlog)")
        _print_status(section, CRITICAL, f"Lag = {total_lag}")

    # --- DLQ Sample (best-effort, read-only) ---
    dlq_cmd = (
        f"{kafka_bin}/kafka-console-consumer.sh "
        f"--bootstrap-server {bootstrap} "
        f"--topic {dlq_topic} "
        f"--from-beginning "
        f"--max-messages 5 "
        f"--timeout-ms 8000 "
        f"2>&1 || true"
    )
    result = _kubectl_exec_in_pod(namespace, broker_pod, dlq_cmd, container=kafka_container, timeout=30)
    dlq_raw = (result.stdout or "") + "\n" + (result.stderr or "")
    dlq_output = _safe_output(dlq_raw)
    report.raw_files["kafka_dlq_sample.txt"] = dlq_output
    (raw_dir / "kafka_dlq_sample.txt").write_text(dlq_output, encoding="utf-8")

    # Offsets summary file
    offsets_summary = f"=== Event Topic Offsets ===\n{json.dumps(event_offsets, indent=2)}\n\n=== DLQ Offsets ===\n{json.dumps(dlq_offsets, indent=2)}\n"
    (raw_dir / "kafka_offsets.txt").write_text(offsets_summary, encoding="utf-8")
    report.raw_files["kafka_offsets.txt"] = offsets_summary


# =============================================================================
# Milvus Checks
# =============================================================================

MILVUS_CORE_PODS: Final[list[str]] = [
    "milvus-proxy", "milvus-datanode", "milvus-querynode",
    "milvus-mixcoord", "milvus-streamingnode",
]

MILVUS_LOG_TARGETS: Final[list[str]] = [
    "milvus-proxy", "milvus-datanode", "milvus-mixcoord",
    "milvus-querynode", "milvus-streamingnode",
    "milvus-pulsar-broker", "milvus-etcd",
]


def check_milvus(
    report: DiagnosticReport, namespace: str, collection_name: str | None,
    output_dir: Path, *, since: str | None = None, tail: int = DEFAULT_LOG_TAIL_LINES,
    recent_window_minutes: int = DEFAULT_RECENT_WINDOW_MINUTES,
) -> None:
    """Collect Milvus diagnostics (read-only)."""
    section = "Milvus"
    print(f"\n{'='*60}\n  Section: {section}\n{'='*60}")

    raw_dir = output_dir / "raw"
    raw_dir.mkdir(parents=True, exist_ok=True)

    # --- Pods ---
    result = _run_kubectl("get", "pods", "-n", namespace, "-o", "wide")
    pods_text = _safe_output(result.stdout)
    report.raw_files["milvus_pods.txt"] = pods_text
    (raw_dir / "milvus_pods.txt").write_text(pods_text, encoding="utf-8")

    if result.returncode != 0:
        report.add_finding(section, CRITICAL, f"Cannot list pods in namespace '{namespace}'")
        _print_status(section, CRITICAL, f"Cannot list pods in '{namespace}'")
        return

    # Detect unhealthy pods (currently in bad state)
    pod_lines = pods_text.strip().splitlines()
    crash_pods = [l for l in pod_lines if any(s in l for s in ["CrashLoopBackOff", "Error", "OOMKilled", "ImagePullBackOff"])]

    # --- Restart counts + last restart times ---
    pod_restarts = _get_pod_restart_counts(namespace)
    last_restart_times = _get_pod_last_restart_times(namespace)

    core_restarts: list[str] = []
    recent_core_restarts: list[str] = []
    total_core_restarts = 0

    for pod_name, restart_count in pod_restarts.items():
        if restart_count > 0:
            is_core = any(pattern in pod_name for pattern in MILVUS_CORE_PODS)
            if is_core or restart_count >= 3:
                core_restarts.append(f"{pod_name}: {restart_count}")
                total_core_restarts += restart_count
                # Check if restart is recent
                last_time = last_restart_times.get(pod_name, "")
                if _is_recent_restart(last_time, recent_window_minutes):
                    recent_core_restarts.append(f"{pod_name}: {restart_count} (last: {last_time})")

    report.metrics["milvus_core_restart_count"] = total_core_restarts
    report.metrics["milvus_recent_restart_count"] = len(recent_core_restarts)

    # --- Severity decision: separate current state from historical ---
    if crash_pods:
        # Active crash = always CRITICAL
        report.add_finding(section, CRITICAL,
            f"{len(crash_pods)} Milvus pod(s) currently in CrashLoopBackOff/Error/OOMKilled",
            "\n".join(crash_pods))
        _print_status(section, CRITICAL, f"{len(crash_pods)} pod(s) crashing NOW")
    elif recent_core_restarts:
        # Recent restarts within window = CRITICAL
        report.add_finding(section, CRITICAL,
            f"Milvus core pods restarted recently (within {recent_window_minutes}min)",
            "\n".join(recent_core_restarts))
        _print_status(section, CRITICAL, f"Recent restarts: {len(recent_core_restarts)} pod(s)")
    elif total_core_restarts > 0:
        # Historical restarts only, pods currently healthy = WARNING
        report.add_finding(section, WARNING,
            f"Milvus core pods have historical restarts ({total_core_restarts} total) but are currently Running",
            "\n".join(core_restarts))
        _print_status(section, WARNING, f"Historical restarts: {total_core_restarts} (pods healthy now)")
    else:
        report.add_finding(section, OK, "All Milvus pods running, no restarts")
        _print_status(section, OK, "Pods healthy, no restarts")

    # --- Images ---
    result = _run_kubectl("get", "pods", "-n", namespace,
        "-o", r"jsonpath={range .items[*]}{.metadata.name}{'|'}{range .spec.containers[*]}{.image}{','}{end}{'\n'}{end}")
    images_text = _safe_output(result.stdout)
    report.raw_files["milvus_images.txt"] = images_text
    (raw_dir / "milvus_images.txt").write_text(images_text, encoding="utf-8")

    # --- Resource usage ---
    result = _run_kubectl("top", "pods", "-n", namespace, "--no-headers")
    if result.returncode == 0 and result.stdout:
        top_text = _safe_output(result.stdout)
        report.raw_files["milvus_top.txt"] = top_text
        (raw_dir / "milvus_top.txt").write_text(top_text, encoding="utf-8")
    else:
        (raw_dir / "milvus_top.txt").write_text("metrics-server unavailable", encoding="utf-8")

    # --- PVCs ---
    result = _run_kubectl("get", "pvc", "-n", namespace, "-o", "wide")
    if result.returncode == 0:
        pvc_text = _safe_output(result.stdout)
        (raw_dir / "milvus_pvcs.txt").write_text(pvc_text, encoding="utf-8")
        report.raw_files["milvus_pvcs.txt"] = pvc_text

    # --- Events ---
    result = _run_kubectl("get", "events", "-n", namespace,
        "--field-selector=type=Warning", "--sort-by=.metadata.creationTimestamp")
    if result.returncode == 0 and result.stdout:
        events_text = _safe_output(result.stdout)
        (raw_dir / "milvus_events.txt").write_text(events_text, encoding="utf-8")
        report.raw_files["milvus_events.txt"] = events_text

    # --- Logs ---
    all_milvus_pods = _discover_pods(namespace)
    current_logs: list[str] = []
    previous_logs: list[str] = []

    for target in MILVUS_LOG_TARGETS:
        matching_pods = [p for p in all_milvus_pods if target in p]
        for pod in matching_pods[:2]:
            current = _collect_pod_logs(namespace, pod, since=since, tail=tail)
            if current:
                current_logs.append(f"=== {pod} (current) ===\n{current}")
            if pod_restarts.get(pod, 0) > 0:
                previous = _collect_pod_logs(namespace, pod, previous=True, tail=tail)
                if previous:
                    previous_logs.append(f"=== {pod} (previous) ===\n{previous}")

    current_logs_text = _safe_output("\n".join(current_logs))
    report.raw_files["milvus_logs_current.txt"] = current_logs_text
    (raw_dir / "milvus_logs_current.txt").write_text(current_logs_text, encoding="utf-8")

    previous_logs_text = _safe_output("\n".join(previous_logs))
    report.raw_files["milvus_logs_previous.txt"] = previous_logs_text
    (raw_dir / "milvus_logs_previous.txt").write_text(previous_logs_text, encoding="utf-8")

    # --- Search logs ---
    search_patterns = list(MILVUS_SEARCH_PATTERNS)
    if collection_name:
        search_patterns.append(collection_name)

    all_milvus_logs = "\n".join(current_logs) + "\n" + "\n".join(previous_logs)
    error_matches = _search_text(all_milvus_logs, search_patterns)
    report.raw_files["milvus_error_search.txt"] = error_matches
    (raw_dir / "milvus_error_search.txt").write_text(error_matches, encoding="utf-8")

    # --- Classify findings ---
    milvus_etcd_errors = 0
    milvus_flush_errors = 0
    milvus_error_count = 0

    prev_text_lower = "\n".join(previous_logs).lower()
    all_lower = all_milvus_logs.lower()

    if "panic" in prev_text_lower and "failed to create etcd client" in prev_text_lower:
        report.add_finding(section, CRITICAL, "Previous logs: panic + 'failed to create etcd client'")
        _print_status(section, CRITICAL, "etcd client panic in prev logs")
        milvus_etcd_errors += 1

    etcd_critical_patterns = [("no such host", "etcd"), ("connection refused", "etcd"), ("context deadline exceeded", "etcd")]
    for pat, ctx in etcd_critical_patterns:
        count = _count_pattern(all_milvus_logs, pat)
        if count > 0 and ctx in all_lower:
            report.add_finding(section, CRITICAL, f"etcd connectivity: '{pat}' ({count} occurrences)")
            _print_status(section, CRITICAL, f"etcd: {pat} ({count}x)")
            milvus_etcd_errors += count

    flush_state_count = _count_pattern(all_milvus_logs, "GetFlushState") + _count_pattern(all_milvus_logs, "get_flush_state")
    if flush_state_count > 10:
        report.add_finding(section, WARNING, f"Frequent flush state checks ({flush_state_count}) - may indicate stalls")
        _print_status(section, WARNING, f"Flush state checks: {flush_state_count}")
        milvus_flush_errors = flush_state_count

    oom_count = _count_pattern(all_milvus_logs, "oom") + _count_pattern(all_milvus_logs, "out of memory") + _count_pattern(all_milvus_logs, "killed")
    if oom_count > 0:
        report.add_finding(section, WARNING, f"OOM/killed signals ({oom_count} mentions)")
        _print_status(section, WARNING, f"OOM/killed: {oom_count}")
        milvus_error_count += oom_count

    if collection_name:
        coll_lower = collection_name.lower()
        if coll_lower in all_lower and "not found" in all_lower:
            report.add_finding(section, WARNING, f"Collection '{collection_name}' not-found in logs")
            _print_status(section, WARNING, "Collection not found in logs")
            milvus_error_count += 1

    report.metrics["milvus_etcd_errors"] = milvus_etcd_errors
    report.metrics["milvus_flush_errors"] = milvus_flush_errors
    report.metrics["milvus_error_count"] = milvus_error_count

    if (milvus_etcd_errors == 0 and milvus_flush_errors == 0 and milvus_error_count == 0
            and not crash_pods and not recent_core_restarts):
        report.add_finding(section, OK, "No critical Milvus errors in logs")
        _print_status(section, OK, "Logs clean")

    # --- Collection check ---
    if collection_name:
        _check_milvus_collection(report, namespace, collection_name)


# =============================================================================
# Milvus Collection Check (pymilvus, read-only)
# =============================================================================

# Expected collection schema fields
EXPECTED_FIELDS: Final[dict[str, str | None]] = {
    "dense_vector": "FloatVector",
    "sparse_vector": "SparseFloatVector",
    "text": "VarChar",
    "ingestion_id": None,
    "document_id": None,
    "tenant_id": None,
    "metadata": None,
    "created_at": None,
}

EXPECTED_DENSE_DIM: Final[int] = 1024


def _check_milvus_collection(report: DiagnosticReport, namespace: str, collection_name: str) -> None:
    """Enhanced collection check via pymilvus (READ-ONLY ONLY).

    Checks: existence, schema fields, dense_vector dim, BM25 function mapping,
    indexes, entity count, load state.

    SAFETY: No insert/search/flush/load/release/drop/create.
    """
    section = "Milvus Collection"

    try:
        from pymilvus import MilvusClient  # type: ignore[import]
    except ImportError:
        report.add_finding(section, WARNING,
            "pymilvus not installed - collection check skipped. "
            "Install with: pip install pymilvus==2.6.12")
        _print_status(section, WARNING, "pymilvus unavailable")
        return

    milvus_endpoint = os.getenv("MILVUS_ENDPOINT", "http://127.0.0.1:19530")
    print(f"  Collection: {collection_name}")
    print(f"  Endpoint: {milvus_endpoint}")

    client = None
    try:
        client = MilvusClient(uri=milvus_endpoint, timeout=15)

        # --- Existence ---
        if not client.has_collection(collection_name):
            report.add_finding(section, WARNING, f"Collection '{collection_name}' does not exist")
            _print_status(section, WARNING, "Collection not found")
            return

        collections = client.list_collections()
        report.add_finding(section, OK, f"Collection '{collection_name}' exists ({len(collections)} total)")
        _print_status(section, OK, f"Collection exists ({len(collections)} total)")

        # --- Schema validation ---
        try:
            desc = client.describe_collection(collection_name)
            report.metrics["milvus_collection_schema"] = str(desc)[:1000]

            if desc:
                # Extract field names from description
                fields_info = desc.get("fields", []) if isinstance(desc, dict) else []
                field_names = [f.get("name", "") for f in fields_info] if fields_info else []
                field_map = {f.get("name", ""): f for f in fields_info} if fields_info else {}

                report.metrics["milvus_collection_fields"] = field_names

                # Check expected fields
                missing_fields: list[str] = []
                for expected_field in EXPECTED_FIELDS:
                    if expected_field not in field_names:
                        missing_fields.append(expected_field)

                if missing_fields:
                    report.add_finding(section, WARNING,
                        f"Collection missing expected fields: {missing_fields}")
                    _print_status(section, WARNING, f"Missing fields: {missing_fields}")
                else:
                    report.add_finding(section, OK, "All expected schema fields present")
                    _print_status(section, OK, "Schema fields complete")

                # Check dense_vector dimension
                if "dense_vector" in field_map:
                    dv_field = field_map["dense_vector"]
                    params = dv_field.get("params", {}) or {}
                    dim = params.get("dim") or dv_field.get("dim")
                    if dim and int(dim) != EXPECTED_DENSE_DIM:
                        report.add_finding(section, WARNING,
                            f"dense_vector dim={dim}, expected {EXPECTED_DENSE_DIM}")
                        _print_status(section, WARNING, f"dim={dim} (expected {EXPECTED_DENSE_DIM})")
                    elif dim:
                        report.metrics["milvus_dense_vector_dim"] = int(dim)

                # Check BM25 function mapping
                functions = desc.get("functions", []) if isinstance(desc, dict) else []
                has_bm25 = False
                if functions:
                    for func in functions:
                        func_type = str(func.get("type", "")).lower()
                        input_fields = func.get("input_field_names", [])
                        output_fields = func.get("output_field_names", [])
                        if "bm25" in func_type:
                            if "text" in input_fields and "sparse_vector" in output_fields:
                                has_bm25 = True

                if has_bm25:
                    report.add_finding(section, OK, "BM25 function mapping present (text -> sparse_vector)")
                    _print_status(section, OK, "BM25 mapping: OK")
                else:
                    report.add_finding(section, WARNING,
                        f"Collection '{collection_name}' is missing BM25 function mapping "
                        "(text -> sparse_vector). Dense vector insert may still work, but "
                        "BM25/hybrid search may be degraded or unavailable. "
                        "Confirm whether this is an old collection created before BM25 support. "
                        "If yes, plan a migration/recreate strategy with backup.")
                    _print_status(section, WARNING, "BM25 mapping MISSING")
                    report.metrics["milvus_bm25_mapping_missing"] = True

        except Exception as e:
            report.add_finding(section, WARNING, f"describe_collection failed: {type(e).__name__}: {str(e)[:100]}")

        # --- Indexes ---
        try:
            indexes = client.list_indexes(collection_name)
            report.metrics["milvus_collection_indexes"] = str(indexes)[:500]
            if indexes:
                report.add_finding(section, OK, f"Indexes present: {indexes}")
                _print_status(section, OK, f"Indexes: {indexes}")
        except Exception:
            pass

        # --- Entity count (read-only) ---
        try:
            stats = client.get_collection_stats(collection_name)
            if stats:
                row_count = stats.get("row_count", stats.get("rowCount", "unknown"))
                report.metrics["milvus_collection_entity_count"] = row_count
                report.add_finding(section, OK, f"Collection entity count: {row_count}")
                _print_status(section, OK, f"Entities: {row_count}")
        except Exception:
            pass

        # --- Load state (read-only query) ---
        try:
            load_state = client.get_load_state(collection_name)
            report.metrics["milvus_collection_load_state"] = str(load_state)
            _print_status(section, OK, f"Load state: {load_state}")
        except Exception:
            pass

    except Exception as e:
        error_msg = str(e)
        if "connection refused" in error_msg.lower() or "connect" in error_msg.lower():
            report.add_finding(section, WARNING,
                f"Cannot connect to Milvus at {milvus_endpoint}. "
                "Ensure port-forward is active: kubectl port-forward svc/milvus 19530:19530 -n milvus")
            _print_status(section, WARNING, "Cannot connect (port-forward needed?)")
        elif "auth" in error_msg.lower() or "token" in error_msg.lower():
            report.add_finding(section, WARNING, f"Milvus auth/token issue: {error_msg[:100]}")
            _print_status(section, WARNING, "Auth/token issue")
        else:
            report.add_finding(section, WARNING, f"Collection check failed: {type(e).__name__}: {error_msg[:100]}")
            _print_status(section, WARNING, f"Failed: {type(e).__name__}")
    finally:
        if client:
            try:
                client.close()
            except Exception:
                pass


# =============================================================================
# Report Generation
# =============================================================================

def generate_summary_md(report: DiagnosticReport, args: argparse.Namespace) -> str:
    lines: list[str] = []

    lines.append("# EM/Kafka/Milvus Pipeline Diagnostics Report")
    lines.append("")
    lines.append("## Environment & Context")
    lines.append("")
    lines.append("| Field | Value |")
    lines.append("|-------|-------|")
    lines.append(f"| Environment | {report.environment} |")
    lines.append(f"| Region | {report.region} |")
    lines.append(f"| Timestamp (UTC) | {report.timestamp} |")
    lines.append(f"| kubectl context | {report.kubectl_context} |")
    lines.append(f"| Kafka topic | {args.kafka_topic} |")
    lines.append(f"| Kafka DLQ | {args.kafka_dlq_topic} |")
    lines.append(f"| Consumer group | {args.kafka_consumer_group} |")
    lines.append(f"| Collection | {args.collection or '(not specified)'} |")
    lines.append(f"| Recent window | {args.recent_window_minutes} min |")
    lines.append(f"| **Overall Status** | **{report.overall_status}** |")
    lines.append("")
    lines.append("> **Safety:** This report was generated by a READ-ONLY diagnostic tool.")
    lines.append("> No Kubernetes resources, Kafka topics, or Milvus collections were modified.")
    lines.append("")

    # --- Executive Summary ---
    lines.append("## Executive Summary")
    lines.append("")
    lines.append("| Section | Severity | Finding |")
    lines.append("|---------|----------|---------|")
    for f in report.findings:
        lines.append(f"| {f.section} | {f.severity} | {f.message} |")
    lines.append("")

    # --- Current Success Evidence ---
    lines.append("## Current Success Evidence")
    lines.append("")
    lines.append("| Metric | Value |")
    lines.append("|--------|-------|")
    success_metrics = [
        "em_ingestion_completed", "em_milvus_insert_success", "em_milvus_flush_success",
        "em_kafka_offset_commits", "em_chunks_created", "em_embeddings_generated",
    ]
    for key in success_metrics:
        if key in report.metrics and report.metrics[key]:
            lines.append(f"| {key} | {report.metrics[key]} |")
    lines.append("")

    # --- Current Failure/Warning Evidence ---
    lines.append("## Failure & Warning Evidence")
    lines.append("")
    lines.append("| Metric | Value |")
    lines.append("|--------|-------|")
    failure_metrics = [
        "em_error_count", "em_max_poll_interval_exceeded", "em_milvus_connection_failures",
        "em_failed_republish", "em_not_committing_offsets", "em_collection_not_found",
        "em_bm25_mapping_warnings",
        "kafka_lag_total", "kafka_dlq_depth", "kafka_event_topic_depth",
        "kafka_active_consumers", "kafka_topic_replication_factor",
        "milvus_core_restart_count", "milvus_recent_restart_count",
        "milvus_etcd_errors", "milvus_flush_errors",
    ]
    for key in failure_metrics:
        if key in report.metrics:
            val = report.metrics[key]
            if isinstance(val, dict):
                lines.append(f"| {key} | `{json.dumps(val)}` |")
            else:
                lines.append(f"| {key} | {val} |")
    lines.append("")

    # --- Detailed Findings ---
    sections_seen: list[str] = []
    for f in report.findings:
        if f.section not in sections_seen:
            sections_seen.append(f.section)

    for sec in sections_seen:
        lines.append(f"## {sec}")
        lines.append("")
        sec_findings = [f for f in report.findings if f.section == sec]
        for f in sec_findings:
            icon = {"OK": "ok", "WARNING": "!!", "CRITICAL": "XX"}.get(f.severity, "??")
            lines.append(f"- [{icon}] **{f.severity}**: {f.message}")
            if f.details:
                lines.append("  ```")
                for dl in f.details.splitlines()[:15]:
                    lines.append(f"  {dl}")
                lines.append("  ```")
        lines.append("")

    # --- Interpretation ---
    lines.append("## Interpretation")
    lines.append("")
    if report.overall_status == OK:
        lines.append("Pipeline appears healthy. No active issues detected.")
    elif report.overall_status == WARNING:
        lines.append("Minor or historical issues detected. Pipeline is likely functional.")
        lines.append("")
        if report.metrics.get("milvus_core_restart_count", 0) > 0 and report.metrics.get("milvus_recent_restart_count", 0) == 0:
            lines.append("- **Milvus restarts are historical** - pods are currently healthy.")
        if report.metrics.get("em_bm25_mapping_warnings", 0) > 0:
            lines.append("- **BM25 mapping missing** - dense vector operations work but hybrid search may be degraded.")
    else:
        lines.append("**Critical issues detected.**")
        lines.append("")
        if report.metrics.get("milvus_etcd_errors", 0) > 0:
            lines.append("- **Milvus/etcd**: Connection failures cause flush to hang, consumer times out.")
        if report.metrics.get("milvus_recent_restart_count", 0) > 0:
            lines.append("- **Milvus instability**: Recent restarts indicate active problems.")
        if report.metrics.get("em_max_poll_interval_exceeded", 0) > 0:
            lines.append("- **Consumer eviction**: max_poll_interval exceeded (Milvus took too long).")
        if report.metrics.get("kafka_lag_total", 0) > 100:
            lines.append(f"- **Kafka backlog**: {report.metrics['kafka_lag_total']} messages pending.")
    lines.append("")

    # --- Evidence Assessment ---
    lines.append("## Evidence Assessment")
    lines.append("")
    lines.append("### Confirmed")
    lines.append("")
    lines.append(f"- Kafka lag: {report.metrics.get('kafka_lag_total', 'unknown')}")
    lines.append(f"- DLQ depth (offset-based): {report.metrics.get('kafka_dlq_depth', 'unknown')}")
    lines.append(f"- Milvus restarts (total/recent): {report.metrics.get('milvus_core_restart_count', 0)}/{report.metrics.get('milvus_recent_restart_count', 0)}")
    lines.append(f"- EM successful ingestions in logs: {report.metrics.get('em_ingestion_completed', 0)}")
    lines.append("")
    lines.append("### Requires Investigation")
    lines.append("")
    lines.append("- Whether issues are ongoing or resolved")
    lines.append("- Root cause of any restarts (check previous logs)")
    lines.append("- Whether affected documents need re-ingestion")
    lines.append("")

    # --- Raw files ---
    lines.append("## Raw Output Files")
    lines.append("")
    for filename in sorted(report.raw_files.keys()):
        lines.append(f"- `raw/{filename}`")
    lines.append("")

    return "\n".join(lines)


# =============================================================================
# Main
# =============================================================================

def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="EM/Kafka/Milvus Pipeline Diagnostics (read-only)",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=textwrap.dedent("""\
            Examples:
              python em_kafka_milvus_pipeline_diagnostics.py --env demo01
              python em_kafka_milvus_pipeline_diagnostics.py \\
                  --env demo01 --collection _emtenant1_sop_en_embeddings \\
                  --since 2026-05-04T16:00:00Z --recent-window-minutes 60

            Safety:
              STRICTLY READ-ONLY. No Kubernetes/Kafka/Milvus mutations.
        """),
    )

    parser.add_argument("--env", default="demo01", help="Environment name")
    parser.add_argument("--region", default="us-east-1", help="AWS region")
    parser.add_argument("--output-dir", default="reports/em_kafka_milvus_pipeline", help="Base output directory")

    parser.add_argument("--em-namespace", default="enterprise-memory", help="EM K8s namespace")
    parser.add_argument("--kafka-namespace", default="kafka", help="Kafka K8s namespace")
    parser.add_argument("--milvus-namespace", default="milvus", help="Milvus K8s namespace")

    parser.add_argument("--kafka-topic", default="document.ingestion.events", help="Kafka ingestion topic")
    parser.add_argument("--kafka-dlq-topic", default="document.ingestion.dlq", help="Kafka DLQ topic")
    parser.add_argument("--kafka-consumer-group", default="enterprise-memory-ingestion-group", help="Consumer group")

    parser.add_argument("--collection", default=None, help="Milvus collection to check")
    parser.add_argument("--since", default=None, help="RFC3339 timestamp for log filtering")
    parser.add_argument("--tail", type=int, default=DEFAULT_LOG_TAIL_LINES, help="Log lines to tail")
    parser.add_argument("--recent-window-minutes", type=int, default=DEFAULT_RECENT_WINDOW_MINUTES,
                        help=f"Minutes to consider restart 'recent' (default: {DEFAULT_RECENT_WINDOW_MINUTES})")

    parser.add_argument("--tenant", default="emtenant1", help="Tenant identifier (context only)")
    parser.add_argument("--classification-context", default="sop", help="Classification context")
    parser.add_argument("--language", default="en", help="Language code")

    return parser.parse_args()


def main() -> int:
    args = parse_args()
    log_tail = args.tail

    timestamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    output_dir = Path(args.output_dir) / args.env / timestamp
    output_dir.mkdir(parents=True, exist_ok=True)
    raw_dir = output_dir / "raw"
    raw_dir.mkdir(parents=True, exist_ok=True)

    print(f"\n{'='*60}")
    print(f"  {TOOL_NAME} v{TOOL_VERSION}")
    print(f"{'='*60}")
    print(f"  Environment:      {args.env}")
    print(f"  Region:           {args.region}")
    print(f"  Timestamp:        {timestamp}")
    print(f"  Output:           {output_dir}")
    print(f"  Mode:             READ-ONLY")
    print(f"  Kafka topic:      {args.kafka_topic}")
    print(f"  Kafka DLQ:        {args.kafka_dlq_topic}")
    print(f"  Consumer group:   {args.kafka_consumer_group}")
    print(f"  Collection:       {args.collection or '(not specified)'}")
    print(f"  Recent window:    {args.recent_window_minutes} min")
    print(f"  Since:            {args.since or '(tail last ' + str(log_tail) + ' lines)'}")
    print(f"{'='*60}")

    report = DiagnosticReport(
        environment=args.env, region=args.region, timestamp=timestamp,
        namespaces={"enterprise_memory": args.em_namespace, "kafka": args.kafka_namespace, "milvus": args.milvus_namespace},
    )

    # kubectl context
    ctx_result = _run_kubectl("config", "current-context")
    kubectl_context = (ctx_result.stdout or "").strip()
    report.kubectl_context = kubectl_context
    (raw_dir / "kubectl_context.txt").write_text(f"Context: {kubectl_context}\nRC: {ctx_result.returncode}\n", encoding="utf-8")
    report.raw_files["kubectl_context.txt"] = kubectl_context

    if ctx_result.returncode != 0:
        report.add_finding("Cluster Access", CRITICAL, "kubectl context not configured")
        _print_status("Cluster Access", CRITICAL, "No kubectl context")
    else:
        report.add_finding("Cluster Access", OK, f"Context: {kubectl_context}")
        _print_status("Cluster Access", OK, f"Context: {kubectl_context}")

    # Run checks
    check_enterprise_memory(report, args.em_namespace, output_dir, since=args.since, tail=log_tail)
    check_kafka(report, args.kafka_namespace, args.kafka_topic, args.kafka_dlq_topic, args.kafka_consumer_group, output_dir)
    check_milvus(report, args.milvus_namespace, args.collection, output_dir,
                 since=args.since, tail=log_tail, recent_window_minutes=args.recent_window_minutes)

    # Generate reports
    md_content = generate_summary_md(report, args)
    (output_dir / "summary.md").write_text(md_content, encoding="utf-8")
    json_content = json.dumps(report.to_dict(), indent=2, default=str)
    (output_dir / "summary.json").write_text(json_content, encoding="utf-8")

    print(f"\n{'='*60}")
    print(f"  OVERALL STATUS: {report.overall_status}")
    if report.overall_reason:
        print(f"  Reason: {report.overall_reason}")
    print(f"{'='*60}")
    print(f"  Reports: {output_dir}")
    print(f"    summary.md / summary.json / raw/ ({len(report.raw_files)} files)")
    print(f"{'='*60}\n")

    return {OK: 0, WARNING: 1, CRITICAL: 2}.get(report.overall_status, 2)


if __name__ == "__main__":
    sys.exit(main())
