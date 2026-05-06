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

# =============================================================================
# Imports
# =============================================================================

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
# sys.path setup - allow importing shared utilities
# =============================================================================
_SCRIPT_DIR = Path(__file__).resolve().parent
_SCRIPTS_ROOT = _SCRIPT_DIR.parent  # .github/scripts/
sys.path.insert(0, str(_SCRIPTS_ROOT))

try:
    from utilities.utility import mask_sensitive_data
except ImportError:
    # Fallback: minimal masking if utility not importable
    def mask_sensitive_data(text: str) -> str:  # type: ignore[misc]
        """Minimal fallback masking for environments without shared utilities."""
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
TOOL_VERSION: Final[str] = "1.1.0"

# Severity levels
OK: Final[str] = "OK"
WARNING: Final[str] = "WARNING"
CRITICAL: Final[str] = "CRITICAL"

# Default timeouts (seconds)
KUBECTL_TIMEOUT: Final[int] = 30
KUBECTL_EXEC_TIMEOUT: Final[int] = 60
DEFAULT_LOG_TAIL_LINES: Final[int] = 300

# Enterprise Memory log search patterns - aligned with known incident evidence
EM_SEARCH_PATTERNS: Final[list[str]] = [
    # Milvus interaction
    "milvus", "insert", "flush", "collection", "get_flush_state",
    "collection not found", "Failed to store embeddings in Milvus",
    # Kafka consumer
    "kafka", "consumer", "offset", "rebalance", "retry", "dlq",
    "max_poll_interval", "poll timeout", "session timeout",
    "Failed to republish event for retry",
    "'NoneType' object has no attribute 'send'",
    "Not committing offsets",
    # General errors
    "timeout", "failed", "error", "exception",
    # Tracking
    "ingestion_id", "document_id", "completed", "pending",
    "re-polled", "republish",
]

# Milvus log search patterns - aligned with known etcd/flush incident evidence
MILVUS_SEARCH_PATTERNS: Final[list[str]] = [
    # Flush / insert
    "flush", "GetFlushState", "get_flush_state",
    "insert", "collection not found",
    # Segments
    "segment", "seal", "sealed", "growing",
    "compact", "compaction",
    # Timing / sync
    "tSafe", "timestamp lag", "channel",
    # Dependencies
    "pulsar", "etcd", "minio",
    # Errors
    "timeout", "deadline", "unavailable",
    "failed", "error", "panic", "oom", "memory", "killed",
    "connection refused", "no such host",
    "failed to create etcd client",
    "context deadline exceeded",
]

# Informational stderr patterns from kubectl that are NOT errors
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
    """A single diagnostic finding."""
    section: str
    severity: str  # OK, WARNING, CRITICAL
    message: str
    details: str = ""


@dataclass
class DiagnosticReport:
    """Full diagnostic report accumulator."""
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
        """Record a finding and escalate overall status as needed."""
        self.findings.append(Finding(section, severity, message, details))
        if severity == CRITICAL and self.overall_status != CRITICAL:
            self.overall_status = CRITICAL
            self.overall_reason = f"{section}: {message}"
        elif severity == WARNING and self.overall_status == OK:
            self.overall_status = WARNING
            self.overall_reason = f"{section}: {message}"

    def to_dict(self) -> dict:
        """Serialize report to JSON-safe dictionary."""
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
                {
                    "section": f.section,
                    "severity": f.severity,
                    "message": f.message,
                    "details": f.details[:500] if f.details else "",
                }
                for f in self.findings
            ],
            "metrics": self.metrics,
            "raw_files": sorted(self.raw_files.keys()),
        }


# =============================================================================
# Helpers - kubectl interaction
# =============================================================================

def _run_kubectl(
    *args: str,
    timeout: int = KUBECTL_TIMEOUT,
) -> subprocess.CompletedProcess[str]:
    """Run a kubectl command and return the result.

    SAFETY: Never raises on failure - always returns a CompletedProcess.
    All commands here are read-only (get, logs, top, exec with read-only cmds).
    """
    cmd = ["kubectl", *args]
    try:
        return subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(
            cmd, returncode=124, stdout="", stderr=f"TIMEOUT after {timeout}s"
        )
    except FileNotFoundError:
        return subprocess.CompletedProcess(
            cmd, returncode=127, stdout="", stderr="kubectl not found in PATH"
        )
    except OSError as e:
        return subprocess.CompletedProcess(
            cmd, returncode=1, stdout="", stderr=f"OSError: {e}"
        )


def _kubectl_exec_in_pod(
    namespace: str,
    pod: str,
    command: str,
    *,
    container: str | None = None,
    timeout: int = KUBECTL_EXEC_TIMEOUT,
) -> subprocess.CompletedProcess[str]:
    """Execute a read-only command inside a pod via kubectl exec.

    SAFETY: This function only wraps the transport; the caller is responsible
    for ensuring the command itself is read-only.
    """
    kubectl_args = ["exec", "-n", namespace]
    if container:
        kubectl_args.extend(["-c", container])
    kubectl_args.extend([pod, "--", "sh", "-c", command])
    return _run_kubectl(*kubectl_args, timeout=timeout)


# =============================================================================
# Helpers - text analysis
# =============================================================================

def _is_informational_stderr(stderr: str) -> bool:
    """Return True if stderr content is merely informational (not a real error)."""
    if not stderr or not stderr.strip():
        return True
    lines = stderr.strip().splitlines()
    return all(
        any(pat.lower() in line.lower() for pat in KUBECTL_INFORMATIONAL_PATTERNS)
        for line in lines
        if line.strip()
    )


def _search_text(text: str, patterns: list[str], *, max_lines: int = 150) -> str:
    """Search text for lines matching any pattern. Returns deduplicated matched lines."""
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
    """Count case-insensitive occurrences of a pattern in text."""
    if not text:
        return 0
    return len(re.findall(re.escape(pattern), text, re.IGNORECASE))


def _safe_output(text: str | None) -> str:
    """Return masked, safe-to-store output text."""
    if not text:
        return ""
    return mask_sensitive_data(text)


def _print_status(section: str, severity: str, message: str) -> None:
    """Print a formatted status line to terminal."""
    icon = {"OK": "[ok]", "WARNING": "[!!]", "CRITICAL": "[XX]"}.get(severity, "[??]")
    print(f"  {icon} {severity:<8} | {section:<25} | {message}")


def _discover_pods(namespace: str) -> list[str]:
    """Discover all pod names in a namespace."""
    result = _run_kubectl(
        "get", "pods", "-n", namespace,
        "-o", r"jsonpath={range .items[*]}{.metadata.name}{'\n'}{end}",
    )
    return [p.strip() for p in (result.stdout or "").splitlines() if p.strip()]


def _get_pod_containers(namespace: str, pod: str) -> list[str]:
    """Get container names for a specific pod (excludes init containers)."""
    result = _run_kubectl(
        "get", "pod", pod, "-n", namespace,
        "-o", "jsonpath={.spec.containers[*].name}",
    )
    if result.returncode != 0:
        return []
    return (result.stdout or "").strip().split()


def _get_pod_restart_counts(namespace: str) -> dict[str, int]:
    """Get total restart count per pod in a namespace."""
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


def _collect_pod_logs(
    namespace: str,
    pod: str,
    *,
    container: str | None = None,
    previous: bool = False,
    tail: int = DEFAULT_LOG_TAIL_LINES,
    since: str | None = None,
) -> str:
    """Collect logs from a pod/container. Returns empty string on failure."""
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
    if result.returncode == 0:
        return result.stdout or ""
    return ""


# =============================================================================
# Enterprise Memory Checks
# =============================================================================

def check_enterprise_memory(
    report: DiagnosticReport,
    namespace: str,
    output_dir: Path,
    *,
    since: str | None = None,
    tail: int = DEFAULT_LOG_TAIL_LINES,
) -> None:
    """Collect Enterprise Memory diagnostics (read-only)."""
    section = "Enterprise Memory"
    print(f"\n{'='*60}")
    print(f"  Section: {section}")
    print(f"{'='*60}")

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

    # Check for pod issues in wide output
    pod_lines = pods_text.strip().splitlines()
    crash_pods = [l for l in pod_lines if any(s in l for s in ["CrashLoopBackOff", "Error", "OOMKilled", "ImagePullBackOff"])]
    if crash_pods:
        report.add_finding(section, CRITICAL, f"{len(crash_pods)} pod(s) in unhealthy state", "\n".join(crash_pods))
        _print_status(section, CRITICAL, f"{len(crash_pods)} pod(s) unhealthy")
    else:
        report.add_finding(section, OK, "All pods in expected state")
        _print_status(section, OK, "Pods healthy")

    # --- Images ---
    result = _run_kubectl(
        "get", "pods", "-n", namespace,
        "-o", r"jsonpath={range .items[*]}{.metadata.name}{'|'}{range .spec.containers[*]}{.image}{','}{end}{'\n'}{end}",
    )
    images_text = _safe_output(result.stdout)
    report.raw_files["enterprise_memory_images.txt"] = images_text
    (raw_dir / "enterprise_memory_images.txt").write_text(images_text, encoding="utf-8")

    # --- Discover pods and containers ---
    all_pods = _discover_pods(namespace)
    app_pods = [p for p in all_pods if "enterprise-memory" in p and "purge" not in p.lower()]
    if not app_pods:
        app_pods = [p for p in all_pods if "purge" not in p.lower()][:3]

    # --- Collect logs per container ---
    logs_combined: list[str] = []

    for pod in app_pods[:5]:
        containers = _get_pod_containers(namespace, pod)
        # Prioritize: app container, then kafka-consumer-1, skip dynatrace/init/istio
        priority_containers: list[str] = []
        for c in containers:
            if any(skip in c.lower() for skip in ("dynatrace", "istio", "envoy")):
                continue
            priority_containers.append(c)

        if not priority_containers:
            priority_containers = containers[:2]

        for container in priority_containers[:3]:
            # Current logs
            current = _collect_pod_logs(namespace, pod, container=container, since=since, tail=tail)
            if current:
                logs_combined.append(f"=== {pod} / {container} (current) ===\n{current}")

            # Previous logs (silently skip if unavailable - expected for non-restarted pods)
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

    # --- Error pattern search ---
    error_lines = _search_text(all_logs, EM_SEARCH_PATTERNS)
    report.raw_files["enterprise_memory_error_search.txt"] = error_lines
    (raw_dir / "enterprise_memory_error_search.txt").write_text(error_lines, encoding="utf-8")

    # --- Classify findings from known incident patterns ---
    em_error_count = 0
    all_lower = all_logs.lower()

    # CRITICAL: Kafka consumer eviction
    if "max_poll_interval" in all_lower:
        count = _count_pattern(all_logs, "max_poll_interval")
        report.add_finding(section, CRITICAL, f"max_poll_interval exceeded detected ({count} occurrences)")
        _print_status(section, CRITICAL, f"max_poll_interval exceeded ({count}x)")
        em_error_count += count

    # CRITICAL: Milvus storage failure
    if "failed to store embeddings in milvus" in all_lower:
        count = _count_pattern(all_logs, "Failed to store embeddings")
        report.add_finding(section, CRITICAL, f"Failed to store embeddings in Milvus ({count} occurrences)")
        _print_status(section, CRITICAL, f"Milvus embedding failure ({count}x)")
        em_error_count += count

    # WARNING: Kafka producer broken reference
    if "'nonetype' object has no attribute 'send'" in all_lower:
        report.add_finding(section, WARNING, "Retry republish failure: NoneType has no attribute 'send'")
        _print_status(section, WARNING, "Kafka producer NoneType error")
        em_error_count += 1

    # WARNING: Failed to republish
    if "failed to republish event for retry" in all_lower:
        count = _count_pattern(all_logs, "Failed to republish event for retry")
        report.add_finding(section, WARNING, f"Failed to republish event for retry ({count} occurrences)")
        _print_status(section, WARNING, f"Republish failures ({count}x)")
        em_error_count += count

    # WARNING: Offset commit failure
    if "not committing offsets" in all_lower or ("offset" in all_lower and "commit" in all_lower and "fail" in all_lower):
        report.add_finding(section, WARNING, "Offset commit failure / 'Not committing offsets' detected")
        _print_status(section, WARNING, "Offset commit issues")
        em_error_count += 1

    # WARNING: Consumer rebalance
    if "rebalance" in all_lower:
        count = _count_pattern(all_logs, "rebalance")
        if count > 0:
            report.add_finding(section, WARNING, f"Consumer rebalance events ({count} mentions)")
            _print_status(section, WARNING, f"Rebalance events: {count}")

    # INFO: flush/get_flush_state mentions from EM side
    flush_mentions = _count_pattern(all_logs, "flush") + _count_pattern(all_logs, "get_flush_state")
    report.metrics["em_flush_mentions"] = flush_mentions

    report.metrics["em_error_count"] = em_error_count
    report.metrics["em_pods_found"] = len(all_pods)

    if em_error_count == 0 and not crash_pods:
        report.add_finding(section, OK, "No critical EM ingestion errors in recent logs")
        _print_status(section, OK, "No critical errors")


# =============================================================================
# Kafka Checks
# =============================================================================

def check_kafka(
    report: DiagnosticReport,
    namespace: str,
    topic: str,
    dlq_topic: str,
    consumer_group: str,
    output_dir: Path,
) -> None:
    """Collect Kafka diagnostics via exec into broker pod (read-only).

    SAFETY: Only --list, --describe, --consumer-groups --describe,
    and --console-consumer (read) are used. No produce/create/delete/reset.
    """
    section = "Kafka"
    print(f"\n{'='*60}")
    print(f"  Section: {section}")
    print(f"{'='*60}")

    raw_dir = output_dir / "raw"
    raw_dir.mkdir(parents=True, exist_ok=True)

    # --- Discover broker pod ---
    all_pods = _discover_pods(namespace)

    # Prefer well-known Strimzi broker pod names
    broker_pod = ""
    preferred_patterns = [
        "kafka-cluster-kafka-brokers-0",
        "kafka-cluster-kafka-0",
        "-kafka-brokers-0",
        "-kafka-0",
    ]
    for pattern in preferred_patterns:
        matches = [p for p in all_pods if pattern in p]
        if matches:
            broker_pod = matches[0]
            break

    if not broker_pod:
        # Fallback: first pod with 'kafka' and NOT 'operator', 'exporter', 'connect'
        skip_keywords = ["operator", "exporter", "connect", "zookeeper", "entity"]
        broker_candidates = [
            p for p in all_pods
            if "kafka" in p.lower() and not any(s in p.lower() for s in skip_keywords)
        ]
        if broker_candidates:
            broker_pod = broker_candidates[0]

    if not broker_pod:
        report.add_finding(section, CRITICAL, f"No Kafka broker pod found in namespace '{namespace}'")
        _print_status(section, CRITICAL, "No broker pod found")
        for fname in ["kafka_topics.txt", "kafka_consumer_group.txt", "kafka_dlq_sample.txt"]:
            (raw_dir / fname).write_text("ERROR: No broker pod found", encoding="utf-8")
        return

    print(f"  Broker pod: {broker_pod}")

    # --- Determine container (prefer 'kafka' to avoid "Defaulted container" noise) ---
    containers = _get_pod_containers(namespace, broker_pod)
    kafka_container: str | None = "kafka" if "kafka" in containers else (containers[0] if containers else None)

    # --- Detect kafka binary path ---
    kafka_bin = ""
    for candidate in ["/opt/kafka/bin", "/usr/local/bin", "/usr/bin"]:
        test_result = _kubectl_exec_in_pod(
            namespace, broker_pod,
            f"test -f {candidate}/kafka-topics.sh && echo found",
            container=kafka_container,
        )
        if "found" in (test_result.stdout or ""):
            kafka_bin = candidate
            break

    if not kafka_bin:
        # Try 'which'
        test_result = _kubectl_exec_in_pod(
            namespace, broker_pod,
            "which kafka-topics.sh 2>/dev/null || which kafka-topics 2>/dev/null",
            container=kafka_container,
        )
        found_path = (test_result.stdout or "").strip().splitlines()
        if found_path and found_path[0]:
            kafka_bin = str(Path(found_path[0]).parent)

    if not kafka_bin:
        kafka_bin = "/opt/kafka/bin"  # Strimzi default fallback

    print(f"  Kafka bin: {kafka_bin}")

    # --- Bootstrap server (in-pod, use localhost:9092) ---
    bootstrap = "localhost:9092"

    # --- Topics list (filtered to ingestion-related) ---
    topics_cmd = f"{kafka_bin}/kafka-topics.sh --bootstrap-server {bootstrap} --list 2>&1 | grep -i 'document.ingestion' || echo '(no matching topics)'"
    result = _kubectl_exec_in_pod(namespace, broker_pod, topics_cmd, container=kafka_container)
    topics_output = _safe_output(result.stdout)
    stderr_info = (result.stderr or "").strip()
    if stderr_info and not _is_informational_stderr(stderr_info):
        topics_output += f"\n[stderr]: {_safe_output(stderr_info)}"

    # Check ingestion topic existence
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

    dlq_describe_cmd = f"{kafka_bin}/kafka-topics.sh --bootstrap-server {bootstrap} --describe --topic {dlq_topic} 2>&1"
    result = _kubectl_exec_in_pod(namespace, broker_pod, dlq_describe_cmd, container=kafka_container)
    dlq_describe = _safe_output(result.stdout)

    full_topics = f"=== Topic List (filtered) ===\n{topics_output}\n\n=== Describe: {topic} ===\n{describe_output}\n\n=== Describe: {dlq_topic} ===\n{dlq_describe}"
    report.raw_files["kafka_topics.txt"] = full_topics
    (raw_dir / "kafka_topics.txt").write_text(full_topics, encoding="utf-8")

    # DLQ existence check
    if "does not exist" in dlq_describe.lower() or (result.returncode != 0 and not dlq_describe.strip()):
        report.add_finding(section, WARNING, f"DLQ topic '{dlq_topic}' does not exist")
        _print_status(section, WARNING, "DLQ topic missing")
    else:
        report.add_finding(section, OK, f"DLQ topic '{dlq_topic}' exists")
        _print_status(section, OK, "DLQ topic present")

    # --- Consumer group describe ---
    cg_cmd = f"{kafka_bin}/kafka-consumer-groups.sh --bootstrap-server {bootstrap} --describe --group {consumer_group} 2>&1"
    result = _kubectl_exec_in_pod(namespace, broker_pod, cg_cmd, container=kafka_container, timeout=KUBECTL_EXEC_TIMEOUT)
    cg_output = _safe_output(result.stdout)
    stderr_info = (result.stderr or "").strip()
    if stderr_info and not _is_informational_stderr(stderr_info):
        cg_output += f"\n[stderr]: {_safe_output(stderr_info)}"
    report.raw_files["kafka_consumer_group.txt"] = cg_output
    (raw_dir / "kafka_consumer_group.txt").write_text(cg_output, encoding="utf-8")

    # --- Parse consumer group lag ---
    total_lag = 0
    lag_per_partition: dict[str, int] = {}
    consumer_members: list[str] = []
    lag_lines_found = False

    for line in cg_output.splitlines():
        parts = line.split()
        # Format: GROUP TOPIC PARTITION CURRENT-OFFSET LOG-END-OFFSET LAG CONSUMER-ID HOST CLIENT-ID
        if len(parts) >= 6:
            # Skip header lines
            if parts[0].upper() in ("GROUP", "CONSUMER", "TOPIC"):
                continue
            # Match lines for our topic
            if topic in parts[1] or (len(parts) >= 2 and parts[1] == topic):
                try:
                    partition = parts[2]
                    current_offset = parts[3]
                    lag_str = parts[5]

                    # Handle '-' as unknown (consumer not active / hasn't committed)
                    if lag_str == "-" or current_offset == "-":
                        lag_per_partition[f"partition-{partition}"] = -1  # unknown
                        continue

                    lag_value = int(lag_str)
                    lag_per_partition[f"partition-{partition}"] = lag_value
                    total_lag += lag_value
                    lag_lines_found = True

                    # Capture consumer member info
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

    # --- DLQ Sample (read-only consume with short timeout) ---
    # SAFETY: --from-beginning + --max-messages 10 + --timeout-ms 10000 = read-only peek
    dlq_cmd = (
        f"{kafka_bin}/kafka-console-consumer.sh "
        f"--bootstrap-server {bootstrap} "
        f"--topic {dlq_topic} "
        f"--from-beginning "
        f"--max-messages 10 "
        f"--timeout-ms 10000 "
        f"2>&1 || true"
    )
    result = _kubectl_exec_in_pod(namespace, broker_pod, dlq_cmd, container=kafka_container, timeout=30)
    dlq_raw = (result.stdout or "") + "\n" + (result.stderr or "")
    dlq_output = _safe_output(dlq_raw)
    report.raw_files["kafka_dlq_sample.txt"] = dlq_output
    (raw_dir / "kafka_dlq_sample.txt").write_text(dlq_output, encoding="utf-8")

    # Count actual DLQ message lines (exclude metadata/info lines)
    dlq_message_lines = [
        l for l in dlq_output.splitlines()
        if l.strip()
        and "Processed a total of" not in l
        and "Defaulted container" not in l
        and "[stderr]" not in l
        and not l.startswith("[20")  # log timestamps from consumer
        and "timed out" not in l.lower()
    ]
    dlq_count = len(dlq_message_lines)
    report.metrics["kafka_dlq_sample_count"] = dlq_count

    if dlq_count > 0:
        report.add_finding(section, WARNING, f"DLQ contains messages ({dlq_count} sampled)")
        _print_status(section, WARNING, f"DLQ messages: {dlq_count}")
    else:
        # Timeout with 0 messages = empty DLQ = OK
        report.add_finding(section, OK, "DLQ sample returned 0 messages (empty or topic missing)")
        _print_status(section, OK, "DLQ empty")


# =============================================================================
# Milvus Checks
# =============================================================================

# Core Milvus pod name patterns - used for restart severity and log collection
MILVUS_CORE_PODS: Final[list[str]] = [
    "milvus-proxy",
    "milvus-datanode",
    "milvus-querynode",
    "milvus-mixcoord",
    "milvus-streamingnode",
]

MILVUS_LOG_TARGETS: Final[list[str]] = [
    "milvus-proxy",
    "milvus-datanode",
    "milvus-mixcoord",
    "milvus-querynode",
    "milvus-streamingnode",
    "milvus-pulsar-broker",
    "milvus-etcd",
]


def check_milvus(
    report: DiagnosticReport,
    namespace: str,
    collection_name: str | None,
    output_dir: Path,
    *,
    since: str | None = None,
    tail: int = DEFAULT_LOG_TAIL_LINES,
) -> None:
    """Collect Milvus diagnostics (read-only)."""
    section = "Milvus"
    print(f"\n{'='*60}")
    print(f"  Section: {section}")
    print(f"{'='*60}")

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

    # Detect unhealthy pods
    pod_lines = pods_text.strip().splitlines()
    crash_pods = [l for l in pod_lines if any(s in l for s in ["CrashLoopBackOff", "Error", "OOMKilled", "ImagePullBackOff"])]

    # --- Restart counts ---
    pod_restarts = _get_pod_restart_counts(namespace)
    core_restarts: list[str] = []
    total_core_restarts = 0

    for pod_name, restart_count in pod_restarts.items():
        if restart_count > 0:
            is_core = any(pattern in pod_name for pattern in MILVUS_CORE_PODS)
            if is_core:
                core_restarts.append(f"{pod_name}: {restart_count}")
                total_core_restarts += restart_count
            elif restart_count >= 3:
                # Non-core (etcd/pulsar) with significant restarts
                core_restarts.append(f"{pod_name}: {restart_count}")
                total_core_restarts += restart_count

    report.metrics["milvus_core_restart_count"] = total_core_restarts

    if crash_pods:
        report.add_finding(section, CRITICAL, f"{len(crash_pods)} Milvus pod(s) in CrashLoopBackOff/Error/OOMKilled", "\n".join(crash_pods))
        _print_status(section, CRITICAL, f"{len(crash_pods)} pod(s) crashing")
    elif total_core_restarts > 0:
        report.add_finding(section, CRITICAL, f"Milvus core pods have restarted ({total_core_restarts} total)", "\n".join(core_restarts))
        _print_status(section, CRITICAL, f"Core restarts: {total_core_restarts}")
    else:
        report.add_finding(section, OK, "All Milvus pods running, no restarts")
        _print_status(section, OK, "Pods healthy, no restarts")

    # --- Images ---
    result = _run_kubectl(
        "get", "pods", "-n", namespace,
        "-o", r"jsonpath={range .items[*]}{.metadata.name}{'|'}{range .spec.containers[*]}{.image}{','}{end}{'\n'}{end}",
    )
    images_text = _safe_output(result.stdout)
    report.raw_files["milvus_images.txt"] = images_text
    (raw_dir / "milvus_images.txt").write_text(images_text, encoding="utf-8")

    # --- Resource usage (kubectl top) ---
    result = _run_kubectl("top", "pods", "-n", namespace, "--no-headers")
    if result.returncode == 0 and result.stdout:
        top_text = _safe_output(result.stdout)
        report.raw_files["milvus_top.txt"] = top_text
        (raw_dir / "milvus_top.txt").write_text(top_text, encoding="utf-8")
        _print_status(section, OK, "Resource metrics collected")
    else:
        (raw_dir / "milvus_top.txt").write_text("metrics-server unavailable or error", encoding="utf-8")
        report.add_finding(section, WARNING, "Resource usage metrics unavailable (metrics-server)")
        _print_status(section, WARNING, "Metrics unavailable")

    # --- PVCs ---
    result = _run_kubectl("get", "pvc", "-n", namespace, "-o", "wide")
    if result.returncode == 0:
        pvc_text = _safe_output(result.stdout)
        (raw_dir / "milvus_pvcs.txt").write_text(pvc_text, encoding="utf-8")
        report.raw_files["milvus_pvcs.txt"] = pvc_text

    # --- Services ---
    result = _run_kubectl("get", "svc", "-n", namespace, "-o", "wide")
    if result.returncode == 0:
        (raw_dir / "milvus_services.txt").write_text(_safe_output(result.stdout), encoding="utf-8")

    # --- Events (recent warnings in Milvus namespace) ---
    result = _run_kubectl(
        "get", "events", "-n", namespace,
        "--field-selector=type=Warning",
        "--sort-by=.metadata.creationTimestamp",
    )
    if result.returncode == 0 and result.stdout:
        events_text = _safe_output(result.stdout)
        (raw_dir / "milvus_events.txt").write_text(events_text, encoding="utf-8")
        report.raw_files["milvus_events.txt"] = events_text
        # Count warning events
        event_lines = [l for l in events_text.strip().splitlines() if l.strip() and not l.startswith("LAST")]
        if event_lines:
            report.add_finding(section, WARNING, f"{len(event_lines)} warning events in Milvus namespace")
            _print_status(section, WARNING, f"{len(event_lines)} warning events")

    # --- Collect logs from key components ---
    all_milvus_pods = _discover_pods(namespace)
    current_logs: list[str] = []
    previous_logs: list[str] = []

    # Collect logs from pods matching known targets
    for target in MILVUS_LOG_TARGETS:
        matching_pods = [p for p in all_milvus_pods if target in p]
        for pod in matching_pods[:2]:  # max 2 per target type
            current = _collect_pod_logs(namespace, pod, since=since, tail=tail)
            if current:
                current_logs.append(f"=== {pod} (current) ===\n{current}")

            # Previous logs: only for pods that have restarted
            if pod_restarts.get(pod, 0) > 0:
                previous = _collect_pod_logs(namespace, pod, previous=True, tail=tail)
                if previous:
                    previous_logs.append(f"=== {pod} (previous) ===\n{previous}")

    # Save logs
    current_logs_text = _safe_output("\n".join(current_logs))
    report.raw_files["milvus_logs_current.txt"] = current_logs_text
    (raw_dir / "milvus_logs_current.txt").write_text(current_logs_text, encoding="utf-8")

    previous_logs_text = _safe_output("\n".join(previous_logs))
    report.raw_files["milvus_logs_previous.txt"] = previous_logs_text
    (raw_dir / "milvus_logs_previous.txt").write_text(previous_logs_text, encoding="utf-8")

    if previous_logs:
        _print_status(section, WARNING, f"Previous (crash) logs collected from {len(previous_logs)} pod(s)")
    else:
        _print_status(section, OK, "No previous crash logs (no recent restarts)")

    # --- Search logs for issues ---
    # If collection_name supplied, add to search patterns
    search_patterns = list(MILVUS_SEARCH_PATTERNS)
    if collection_name:
        search_patterns.append(collection_name)

    all_milvus_logs = "\n".join(current_logs) + "\n" + "\n".join(previous_logs)
    error_matches = _search_text(all_milvus_logs, search_patterns)
    report.raw_files["milvus_error_search.txt"] = error_matches
    (raw_dir / "milvus_error_search.txt").write_text(error_matches, encoding="utf-8")

    # --- Classify Milvus findings ---
    milvus_etcd_errors = 0
    milvus_flush_errors = 0
    milvus_error_count = 0

    prev_text_lower = "\n".join(previous_logs).lower()
    all_lower = all_milvus_logs.lower()

    # CRITICAL: etcd panic in previous logs (matches demo01 incident)
    if "panic" in prev_text_lower and "failed to create etcd client" in prev_text_lower:
        report.add_finding(section, CRITICAL, "Previous logs contain: panic + 'failed to create etcd client'")
        _print_status(section, CRITICAL, "etcd client panic in prev logs")
        milvus_etcd_errors += 1

    # CRITICAL: etcd connectivity patterns
    etcd_critical_patterns = [
        ("no such host", "etcd"),
        ("connection refused", "etcd"),
        ("context deadline exceeded", "etcd"),
    ]
    for pat, context_word in etcd_critical_patterns:
        count = _count_pattern(all_milvus_logs, pat)
        if count > 0 and context_word in all_lower:
            report.add_finding(section, CRITICAL, f"etcd connectivity: '{pat}' found ({count} occurrences)")
            _print_status(section, CRITICAL, f"etcd: {pat} ({count}x)")
            milvus_etcd_errors += count

    # WARNING: Flush state issues (frequent checks may indicate stalls)
    flush_state_count = _count_pattern(all_milvus_logs, "GetFlushState") + _count_pattern(all_milvus_logs, "get_flush_state")
    if flush_state_count > 10:
        report.add_finding(section, WARNING, f"Frequent flush state checks ({flush_state_count} occurrences) - may indicate flush stalls")
        _print_status(section, WARNING, f"Flush state checks: {flush_state_count}")
        milvus_flush_errors = flush_state_count

    # WARNING: OOM / memory / killed
    oom_count = _count_pattern(all_milvus_logs, "oom") + _count_pattern(all_milvus_logs, "out of memory") + _count_pattern(all_milvus_logs, "killed")
    if oom_count > 0:
        report.add_finding(section, WARNING, f"OOM/memory pressure/killed signals found ({oom_count} mentions)")
        _print_status(section, WARNING, f"OOM/killed signals: {oom_count}")
        milvus_error_count += oom_count

    # WARNING: Collection not found
    if collection_name:
        coll_lower = collection_name.lower()
        if coll_lower in all_lower and "not found" in all_lower:
            report.add_finding(section, WARNING, f"Collection '{collection_name}' not-found references in logs")
            _print_status(section, WARNING, "Collection not found in logs")
            milvus_error_count += 1

    report.metrics["milvus_etcd_errors"] = milvus_etcd_errors
    report.metrics["milvus_flush_errors"] = milvus_flush_errors
    report.metrics["milvus_error_count"] = milvus_error_count

    if milvus_etcd_errors == 0 and milvus_flush_errors == 0 and milvus_error_count == 0 and not crash_pods and total_core_restarts == 0:
        report.add_finding(section, OK, "No critical Milvus errors found in logs")
        _print_status(section, OK, "Logs clean")

    # --- Optional collection check (pymilvus - read-only operations only) ---
    if collection_name:
        _check_milvus_collection(report, namespace, collection_name)


def _check_milvus_collection(
    report: DiagnosticReport,
    namespace: str,
    collection_name: str,
) -> None:
    """Optional: check collection state via pymilvus (READ-ONLY ONLY).

    SAFETY: Only has_collection, list_collections, describe_collection, list_indexes
    are called. No insert/search/flush/load/release/drop/create.
    """
    section = "Milvus Collection"

    try:
        from pymilvus import MilvusClient  # type: ignore[import]
    except ImportError:
        report.add_finding(section, WARNING, "pymilvus not installed - collection check skipped")
        _print_status(section, WARNING, "pymilvus unavailable, skipping")
        return

    # Discover endpoint: env var > localhost (port-forward expected)
    milvus_endpoint = os.getenv("MILVUS_ENDPOINT", "http://127.0.0.1:19530")

    print(f"  Collection check: {collection_name}")
    print(f"  Endpoint: {milvus_endpoint}")

    client = None
    try:
        client = MilvusClient(uri=milvus_endpoint, timeout=10)

        has_coll = client.has_collection(collection_name)
        if not has_coll:
            report.add_finding(section, WARNING, f"Collection '{collection_name}' does not exist")
            _print_status(section, WARNING, "Collection not found")
            return

        collections = client.list_collections()
        report.add_finding(section, OK, f"Collection '{collection_name}' exists ({len(collections)} total collections)")
        _print_status(section, OK, f"Collection exists ({len(collections)} total)")

        # Read-only metadata
        try:
            desc = client.describe_collection(collection_name)
            if desc:
                report.metrics["milvus_collection_description"] = str(desc)[:500]
        except Exception:
            pass

        try:
            indexes = client.list_indexes(collection_name)
            report.metrics["milvus_collection_indexes"] = str(indexes)[:200]
        except Exception:
            pass

    except Exception as e:
        error_msg = str(e)
        if "connection refused" in error_msg.lower() or "connect" in error_msg.lower():
            report.add_finding(section, WARNING, f"Cannot connect to Milvus at {milvus_endpoint} (port-forward needed?)")
            _print_status(section, WARNING, "Cannot connect (port-forward?)")
        else:
            report.add_finding(section, WARNING, f"Collection check failed: {type(e).__name__}: {error_msg[:100]}")
            _print_status(section, WARNING, f"Check failed: {type(e).__name__}")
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
    """Generate the human-readable Markdown summary report."""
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
    lines.append(f"| **Overall Status** | **{report.overall_status}** |")
    lines.append("")

    # --- Safety statement ---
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

    # --- Key Metrics ---
    lines.append("## Key Metrics")
    lines.append("")
    lines.append("| Metric | Value |")
    lines.append("|--------|-------|")
    metric_order = [
        "em_error_count", "em_pods_found", "em_flush_mentions",
        "kafka_lag_total", "kafka_lag_per_partition", "kafka_active_consumers", "kafka_dlq_sample_count",
        "milvus_core_restart_count", "milvus_etcd_errors", "milvus_flush_errors", "milvus_error_count",
    ]
    for key in metric_order:
        if key in report.metrics:
            value = report.metrics[key]
            if isinstance(value, dict):
                lines.append(f"| {key} | `{json.dumps(value)}` |")
            else:
                lines.append(f"| {key} | {value} |")
    # Any remaining metrics
    for key, value in report.metrics.items():
        if key not in metric_order:
            lines.append(f"| {key} | {str(value)[:100]} |")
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
                detail_lines = f.details.splitlines()
                for dl in detail_lines[:15]:
                    lines.append(f"  {dl}")
                if len(detail_lines) > 15:
                    lines.append(f"  ... ({len(detail_lines) - 15} more lines)")
                lines.append("  ```")
        lines.append("")

    # --- Interpretation ---
    lines.append("## Likely Interpretation")
    lines.append("")
    if report.overall_status == OK:
        lines.append("No issues detected in the EM -> Kafka -> Milvus pipeline at the time of collection.")
        lines.append("The pipeline appears healthy.")
    elif report.overall_status == WARNING:
        lines.append("Minor or historical issues detected. These may indicate transient problems that resolved or known non-critical conditions.")
    else:
        lines.append("**Critical issues detected** in the ingestion pipeline.")
        lines.append("")
        if report.metrics.get("milvus_etcd_errors", 0) > 0:
            lines.append("- **Milvus/etcd connectivity**: etcd connection failures cause all Milvus operations to stall "
                         "(including flush). This matches the pattern: insert succeeds -> flush hangs -> consumer times out.")
        if report.metrics.get("em_error_count", 0) > 0:
            lines.append("- **Enterprise Memory consumer**: max_poll_interval exceeded / Kafka producer failures indicate "
                         "the consumer was evicted after spending too long on Milvus operations.")
        if report.metrics.get("kafka_lag_total", 0) > 0:
            lines.append(f"- **Kafka backlog**: {report.metrics['kafka_lag_total']} messages pending processing.")
        if report.metrics.get("milvus_core_restart_count", 0) > 0:
            lines.append(f"- **Milvus restarts**: {report.metrics['milvus_core_restart_count']} core pod restarts "
                         "indicate instability (check previous logs for root cause).")
    lines.append("")

    # --- Confirmed facts vs hypotheses ---
    lines.append("## Evidence Assessment")
    lines.append("")
    lines.append("### Confirmed (from this diagnostic run)")
    lines.append("")
    confirmed = []
    if report.kubectl_context:
        confirmed.append(f"- kubectl context: `{report.kubectl_context}`")
    confirmed.append(f"- EM pods found: {report.metrics.get('em_pods_found', 'unknown')}")
    confirmed.append(f"- Kafka total lag: {report.metrics.get('kafka_lag_total', 'unknown')}")
    confirmed.append(f"- DLQ messages sampled: {report.metrics.get('kafka_dlq_sample_count', 'unknown')}")
    confirmed.append(f"- Milvus core restarts: {report.metrics.get('milvus_core_restart_count', 'unknown')}")
    confirmed.append(f"- Milvus etcd errors in logs: {report.metrics.get('milvus_etcd_errors', 'unknown')}")
    lines.extend(confirmed)
    lines.append("")
    lines.append("### Requires further investigation")
    lines.append("")
    lines.append("- Whether flush stalls are still occurring (need real-time monitoring)")
    lines.append("- Whether etcd connectivity is now stable (may have self-healed)")
    lines.append("- Root cause of etcd DNS failure (node scaling? PVC issues?)")
    lines.append("- Whether affected documents were eventually processed or need re-ingestion")
    lines.append("")

    # --- Recommendations ---
    lines.append("## Recommended Next Steps")
    lines.append("")
    if report.overall_status == OK:
        lines.append("1. No immediate action required.")
        lines.append("2. Continue monitoring. Consider scheduling periodic runs of this diagnostic.")
    else:
        lines.append("1. Review `raw/` files for full log context.")
        if report.metrics.get("milvus_etcd_errors", 0) > 0:
            lines.append("2. Verify etcd pod health: `kubectl get pods -n milvus | grep etcd`")
            lines.append("3. Check etcd PVC status: `kubectl get pvc -n milvus | grep etcd`")
            lines.append("4. Test etcd DNS from Milvus pods: `kubectl exec <milvus-pod> -n milvus -- nslookup milvus-etcd-0.milvus-etcd-headless.milvus.svc.cluster.local`")
        if report.metrics.get("milvus_core_restart_count", 0) > 0:
            lines.append("5. Check restart reasons: `kubectl describe pod <name> -n milvus`")
        if report.metrics.get("kafka_lag_total", 0) > 0:
            lines.append("6. Monitor lag trend: re-run this diagnostic in 5-10 minutes.")
        if report.metrics.get("em_error_count", 0) > 0:
            lines.append("7. Check EM consumer config (max_poll_interval_ms, session_timeout_ms).")
        lines.append("8. Run `milvus_sanity.py` for full Milvus component health check.")
        lines.append("9. If Milvus was recently recovered, verify collections are loaded.")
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
    """Parse command-line arguments."""
    parser = argparse.ArgumentParser(
        description="EM/Kafka/Milvus Pipeline Diagnostics (read-only)",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=textwrap.dedent("""\
            Examples:
              # Basic run with defaults (demo01)
              python em_kafka_milvus_pipeline_diagnostics.py --env demo01

              # With collection check and time filter
              python em_kafka_milvus_pipeline_diagnostics.py \\
                  --env demo01 --region us-east-1 \\
                  --collection _emtenant1_sop_en_embeddings \\
                  --since 2026-05-04T16:00:00Z

            Safety:
              This script is STRICTLY READ-ONLY. It does not modify any
              Kubernetes resources, Kafka topics, or Milvus collections.
        """),
    )

    parser.add_argument("--env", default="demo01", help="Environment name (default: demo01)")
    parser.add_argument("--region", default="us-east-1", help="AWS region (default: us-east-1)")
    parser.add_argument("--output-dir", default="reports/em_kafka_milvus_pipeline", help="Base output directory")

    # Namespace overrides
    parser.add_argument("--em-namespace", default="enterprise-memory", help="Enterprise Memory K8s namespace")
    parser.add_argument("--kafka-namespace", default="kafka", help="Kafka K8s namespace")
    parser.add_argument("--milvus-namespace", default="milvus", help="Milvus K8s namespace")

    # Kafka settings
    parser.add_argument("--kafka-topic", default="document.ingestion.events", help="Kafka ingestion topic")
    parser.add_argument("--kafka-dlq-topic", default="document.ingestion.dlq", help="Kafka DLQ topic")
    parser.add_argument("--kafka-consumer-group", default="enterprise-memory-ingestion-group", help="Kafka consumer group")

    # Milvus collection (optional)
    parser.add_argument("--collection", default=None, help="Milvus collection name to check (optional)")

    # Time filtering
    parser.add_argument("--since", default=None, help="Collect logs since this RFC3339 timestamp (e.g. 2026-05-04T16:00:00Z)")
    parser.add_argument("--tail", type=int, default=DEFAULT_LOG_TAIL_LINES, help=f"Number of log lines to tail (default: {DEFAULT_LOG_TAIL_LINES})")

    # Context (documentation only, not used in commands)
    parser.add_argument("--tenant", default="emtenant1", help="Tenant identifier (for report context)")
    parser.add_argument("--classification-context", default="sop", help="Classification context (for report context)")
    parser.add_argument("--language", default="en", help="Language code (for report context)")

    return parser.parse_args()


def main() -> int:
    """Main entry point."""
    args = parse_args()

    log_tail = args.tail

    # --- Timestamp and output directory ---
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    output_dir = Path(args.output_dir) / args.env / timestamp
    output_dir.mkdir(parents=True, exist_ok=True)
    raw_dir = output_dir / "raw"
    raw_dir.mkdir(parents=True, exist_ok=True)

    # --- Header ---
    print(f"\n{'='*60}")
    print(f"  {TOOL_NAME} v{TOOL_VERSION}")
    print(f"{'='*60}")
    print(f"  Environment:    {args.env}")
    print(f"  Region:         {args.region}")
    print(f"  Timestamp:      {timestamp}")
    print(f"  Output:         {output_dir}")
    print(f"  Mode:           READ-ONLY (no mutations)")
    print(f"  Kafka topic:    {args.kafka_topic}")
    print(f"  Kafka DLQ:      {args.kafka_dlq_topic}")
    print(f"  Consumer group: {args.kafka_consumer_group}")
    print(f"  Collection:     {args.collection or '(not specified)'}")
    print(f"  Since:          {args.since or '(tail last ' + str(log_tail) + ' lines)'}")
    print(f"{'='*60}")

    # --- Initialize report ---
    report = DiagnosticReport(
        environment=args.env,
        region=args.region,
        timestamp=timestamp,
        namespaces={
            "enterprise_memory": args.em_namespace,
            "kafka": args.kafka_namespace,
            "milvus": args.milvus_namespace,
        },
    )

    # --- kubectl context ---
    ctx_result = _run_kubectl("config", "current-context")
    kubectl_context = (ctx_result.stdout or "").strip()
    report.kubectl_context = kubectl_context
    (raw_dir / "kubectl_context.txt").write_text(
        f"Context: {kubectl_context}\nReturn code: {ctx_result.returncode}\n",
        encoding="utf-8",
    )
    report.raw_files["kubectl_context.txt"] = kubectl_context

    if ctx_result.returncode != 0:
        report.add_finding("Cluster Access", CRITICAL, "kubectl context not configured or unreachable")
        _print_status("Cluster Access", CRITICAL, "No kubectl context")
    else:
        report.add_finding("Cluster Access", OK, f"Context: {kubectl_context}")
        _print_status("Cluster Access", OK, f"Context: {kubectl_context}")

    # --- Run section checks (each section is independent; failure in one does not stop others) ---
    check_enterprise_memory(report, args.em_namespace, output_dir, since=args.since, tail=log_tail)
    check_kafka(report, args.kafka_namespace, args.kafka_topic, args.kafka_dlq_topic, args.kafka_consumer_group, output_dir)
    check_milvus(report, args.milvus_namespace, args.collection, output_dir, since=args.since, tail=log_tail)

    # --- Generate reports ---
    md_content = generate_summary_md(report, args)
    (output_dir / "summary.md").write_text(md_content, encoding="utf-8")

    json_content = json.dumps(report.to_dict(), indent=2, default=str)
    (output_dir / "summary.json").write_text(json_content, encoding="utf-8")

    # --- Final terminal output ---
    print(f"\n{'='*60}")
    print(f"  OVERALL STATUS: {report.overall_status}")
    if report.overall_reason:
        print(f"  Reason: {report.overall_reason}")
    print(f"{'='*60}")
    print(f"  Reports: {output_dir}")
    print(f"    summary.md    - human-readable report")
    print(f"    summary.json  - machine-readable data")
    print(f"    raw/          - {len(report.raw_files)} raw output files")
    print(f"{'='*60}\n")

    # --- Exit code ---
    exit_codes = {OK: 0, WARNING: 1, CRITICAL: 2}
    return exit_codes.get(report.overall_status, 2)


if __name__ == "__main__":
    sys.exit(main())
