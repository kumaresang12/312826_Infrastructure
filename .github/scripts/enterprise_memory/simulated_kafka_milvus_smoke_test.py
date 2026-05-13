#!/usr/bin/env python3
"""Simulated Kafka + Milvus Infrastructure Smoke Test

Validates that Kafka and Milvus infrastructure is operational in an
environment where Enterprise Memory is NOT deployed.

IMPORTANT:
    This script does NOT validate the real Enterprise Memory flow.
    It only validates Kafka and Milvus infrastructure readiness using
    a simulated technical smoke test with temporary test resources.

What it tests:
    - Kafka broker reachability
    - Kafka topic create / produce / consume / delete
    - Milvus connection
    - Milvus collection create / insert / search / drop
    - Combined flow: Kafka message -> dummy vector -> Milvus insert/search

What it does NOT test:
    - Real EM API (POST /v1/ingestions)
    - Real EM ingestion contract, tenant routing, Keycloak auth
    - Real EM Kafka topics (document.ingestion.events, document.ingestion.dlq)
    - Real EM consumer group (enterprise-memory-ingestion-group)
    - Real embedding generation by EM
    - Real EM → MinIO → Kafka → Milvus pipeline
    - Real application-level retrieval / memory flow

Safety:
    - Requires explicit --run-simulated-flow flag.
    - Requires --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA".
    - Environment must be in the allowlist (default: devops18,sandbox).
    - Creates only temporary Kafka topic and Milvus collection with unique names.
    - Never touches existing topics, collections, pods, services, or secrets.
    - Cleanup runs in a finally block even on failure.
    - No kubectl apply/delete/patch/edit/scale/rollout restart.
    - Only kubectl exec into broker pod and kubectl port-forward to Milvus service.
    - No secrets printed.

Exit codes:
    0 = PASS   — all checks passed, cleanup succeeded
    1 = WARNING — checks passed but cleanup had issues
    2 = FAIL   — one or more checks failed

Usage (dry-run — prints plan, does nothing):
    python simulated_kafka_milvus_smoke_test.py \\
        --env devops18 --region us-east-1

Usage (actual run):
    python simulated_kafka_milvus_smoke_test.py \\
        --env devops18 --region us-east-1 \\
        --run-simulated-flow \\
        --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
"""

from __future__ import annotations

import argparse
import json
import os
import signal
import subprocess
import sys
import time
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Final

# ---------------------------------------------------------------------------
# sys.path — allow imports from sibling packages (utilities/)
# ---------------------------------------------------------------------------
_SCRIPT_DIR = Path(__file__).resolve().parent
_SCRIPTS_ROOT = _SCRIPT_DIR.parent          # .github/scripts
sys.path.insert(0, str(_SCRIPTS_ROOT))

from utilities.validation_helpers import (              # noqa: E402
    run_kubectl,
    kubectl_exec,
    discover_kafka_broker,
    discover_kafka_bin,
    list_kafka_topics,
    write_artifact,
)

# ---------------------------------------------------------------------------
# Optional: mask_sensitive_data
# ---------------------------------------------------------------------------
try:
    from utilities.utility import mask_sensitive_data   # noqa: E402
except ImportError:
    def mask_sensitive_data(text: str) -> str:           # type: ignore[misc]
        return text

# ============================================================================
# Constants
# ============================================================================
TOOL_NAME: Final[str] = "Simulated Kafka + Milvus Smoke Test"
TOOL_VERSION: Final[str] = "1.2.0"

CONFIRM_PHRASE: Final[str] = "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
DEFAULT_ALLOWED_ENVS: Final[str] = "devops18,sandbox,devops01,devops03,devops11,devops14,devops15,devops16,devops17"

KAFKA_BOOTSTRAP: Final[str] = "localhost:9092"
KAFKA_TOPIC_RETENTION_MS: Final[int] = 600_000    # 10 minutes
MILVUS_DIM: Final[int] = 128
MILVUS_PORT: Final[int] = 19530
MILVUS_LOCAL_PORT: Final[int] = 19530

CONSUMER_TIMEOUT_MS: Final[int] = 30_000
CONSUMER_EXEC_TIMEOUT: Final[int] = 45
PORTFORWARD_STARTUP_WAIT: Final[float] = 5.0

# Kafka readiness / retry settings
KAFKA_READY_MAX_RETRIES: Final[int] = 10
KAFKA_READY_RETRY_DELAY: Final[float] = 2.0
KAFKA_OFFSET_MAX_RETRIES: Final[int] = 8
KAFKA_OFFSET_RETRY_DELAY: Final[float] = 2.0
KAFKA_CONSUME_MAX_RETRIES: Final[int] = 5
KAFKA_CONSUME_RETRY_DELAY: Final[float] = 5.0
KAFKA_CONSUME_MAX_MESSAGES: Final[int] = 10

# Milvus search retry settings
MILVUS_SEARCH_MAX_RETRIES: Final[int] = 10
MILVUS_SEARCH_RETRY_DELAY: Final[float] = 2.0
MILVUS_FLUSH_TIMEOUT: Final[int] = 30
MILVUS_ENTITY_WAIT_MAX_RETRIES: Final[int] = 10
MILVUS_ENTITY_WAIT_RETRY_DELAY: Final[float] = 2.0

# Status constants
PASS: Final[str] = "PASS"
FAIL: Final[str] = "FAIL"
SKIP: Final[str] = "SKIP"
CLEANUP_OK: Final[str] = "CLEANUP_OK"
CLEANUP_FAIL: Final[str] = "CLEANUP_FAIL"

DISCLAIMER: Final[str] = (
    "This is a simulated Kafka + Milvus infrastructure smoke test. "
    "It does NOT validate the real Enterprise Memory ingestion flow."
)


# ============================================================================
# Data classes
# ============================================================================
@dataclass
class StepResult:
    name: str
    status: str = SKIP
    message: str = ""
    details: str = ""


@dataclass
class SmokeTestReport:
    environment: str
    region: str
    timestamp: str
    kubectl_context: str = ""
    kafka_namespace: str = ""
    milvus_namespace: str = ""
    milvus_service: str = ""
    test_topic: str = ""
    test_collection: str = ""
    steps: list[StepResult] = field(default_factory=list)
    cleanup_status: str = ""
    overall_status: str = PASS
    overall_reason: str = ""

    def add_step(self, step: StepResult) -> None:
        self.steps.append(step)
        if step.status == FAIL and self.overall_status != FAIL:
            self.overall_status = FAIL
            self.overall_reason = f"{step.name}: {step.message}"

    def to_dict(self) -> dict:
        return {
            "tool": TOOL_NAME,
            "version": TOOL_VERSION,
            "disclaimer": DISCLAIMER,
            "environment": self.environment,
            "region": self.region,
            "timestamp": self.timestamp,
            "kubectl_context": self.kubectl_context,
            "kafka_namespace": self.kafka_namespace,
            "milvus_namespace": self.milvus_namespace,
            "milvus_service": self.milvus_service,
            "test_topic": self.test_topic,
            "test_collection": self.test_collection,
            "overall_status": self.overall_status,
            "overall_reason": self.overall_reason,
            "cleanup_status": self.cleanup_status,
            "steps": [
                {"name": s.name, "status": s.status,
                 "message": s.message,
                 "details": s.details[:500] if s.details else ""}
                for s in self.steps
            ],
            "limitations": [
                "Does not validate real Enterprise Memory API",
                "Does not validate real EM ingestion contract",
                "Does not validate real EM Kafka topics",
                "Does not validate real EM consumer groups or lag",
                "Does not validate real embedding generation",
                "Does not validate real EM write to Milvus",
                "Does not validate MinIO upload/download path",
                "Does not validate application-level retrieval/memory flow",
            ],
        }


# ============================================================================
# Printing helpers
# ============================================================================

def _icon(status: str) -> str:
    return {"PASS": "[OK]", "FAIL": "[XX]", "SKIP": "[--]",
            "CLEANUP_OK": "[OK]", "CLEANUP_FAIL": "[!!]"}.get(status, "[??]")


def _step(step: StepResult) -> None:
    print(f"  {_icon(step.status)} {step.status:<6} | {step.name:<45} | {step.message}")


def _banner(text: str) -> None:
    print(f"\n{'=' * 70}")
    print(f"  {text}")
    print(f"{'=' * 70}")


# ============================================================================
# Argument parsing
# ============================================================================

def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description=TOOL_NAME,
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=DISCLAIMER,
    )
    p.add_argument("--env", required=True,
                   help="Target environment (e.g. devops18)")
    p.add_argument("--region", required=True,
                   help="AWS region (e.g. us-east-1)")
    p.add_argument("--kafka-namespace", default="kafka",
                   help="Kafka namespace (default: kafka)")
    p.add_argument("--milvus-namespace", default="milvus",
                   help="Milvus namespace (default: milvus)")
    p.add_argument("--milvus-service", default="milvus",
                   help="Milvus service name (default: milvus)")
    p.add_argument("--output-dir", default="",
                   help="Output directory (auto-generated if empty)")
    p.add_argument("--run-simulated-flow", action="store_true",
                   help="Actually run the simulated flow (required)")
    p.add_argument("--confirm", default="",
                   help=f'Confirmation phrase: "{CONFIRM_PHRASE}"')
    p.add_argument("--allowed-envs", default=DEFAULT_ALLOWED_ENVS,
                   help="Comma-separated allowlist of environments")
    p.add_argument("--cluster-name", default="",
                   help="EKS cluster name (informational)")
    return p.parse_args(argv)


# ============================================================================
# Safety gates
# ============================================================================

def check_safety_gates(args: argparse.Namespace) -> tuple[bool, str]:
    """Return (ok, reason). If ok is False, the test must not proceed."""

    if not args.run_simulated_flow:
        return False, (
            "Dry-run mode: --run-simulated-flow not set. "
            "Pass --run-simulated-flow to execute the smoke test."
        )

    if args.confirm != CONFIRM_PHRASE:
        return False, (
            f'Confirmation mismatch. '
            f'Pass --confirm "{CONFIRM_PHRASE}" to proceed.'
        )

    allowed = [e.strip().lower() for e in args.allowed_envs.split(",") if e.strip()]
    if args.env.lower() not in allowed:
        return False, (
            f"Environment '{args.env}' is not in the allowed list: {allowed}. "
            f"Override with --allowed-envs if intentional."
        )

    return True, ""


# ============================================================================
# Unique resource names
# ============================================================================

def _make_ts_tag() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")


def make_topic_name(ts: str) -> str:
    return f"em-simulated-smoke-test-{ts}"


def make_collection_name(ts: str) -> str:
    return f"em_simulated_smoke_test_{ts}"


# ============================================================================
# KAFKA STEPS
# ============================================================================

def step_verify_cluster(report: SmokeTestReport) -> bool:
    """Verify kubectl connectivity."""
    name = "Verify cluster connectivity"
    ctx = run_kubectl("config", "current-context")
    report.kubectl_context = (ctx.stdout or "").strip()
    if ctx.returncode != 0:
        s = StepResult(name, FAIL, "kubectl context not configured")
        report.add_step(s); _step(s)
        return False

    ci = run_kubectl("cluster-info")
    if ci.returncode != 0:
        s = StepResult(name, FAIL, f"cluster-info failed: {(ci.stderr or '')[:100]}")
        report.add_step(s); _step(s)
        return False

    s = StepResult(name, PASS, f"context={report.kubectl_context}")
    report.add_step(s); _step(s)
    return True


def step_discover_kafka(report: SmokeTestReport, kafka_ns: str
                        ) -> tuple[str, str | None, str]:
    """Discover Kafka broker pod and bin path."""
    name = "Discover Kafka broker"
    broker, container = discover_kafka_broker(kafka_ns)
    if not broker:
        s = StepResult(name, FAIL, f"No Kafka broker pod found in namespace '{kafka_ns}'")
        report.add_step(s); _step(s)
        return "", None, ""

    kafka_bin = discover_kafka_bin(kafka_ns, broker, container)
    s = StepResult(name, PASS, f"broker={broker}  bin={kafka_bin}")
    report.add_step(s); _step(s)
    return broker, container, kafka_bin


def step_kafka_create_topic(report: SmokeTestReport, kafka_ns: str,
                            broker: str, container: str | None,
                            kafka_bin: str, topic: str) -> bool:
    """Create temporary Kafka topic."""
    name = "Create temp Kafka topic"
    cmd = (
        f"{kafka_bin}/kafka-topics.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
        f"--create --topic {topic} "
        f"--partitions 1 --replication-factor 1 "
        f"--config retention.ms={KAFKA_TOPIC_RETENTION_MS} 2>&1"
    )
    r = kubectl_exec(kafka_ns, broker, cmd, container=container, timeout=30)
    if r.returncode != 0 and "already exists" not in (r.stdout or ""):
        s = StepResult(name, FAIL,
                       f"Failed to create topic '{topic}'",
                       (r.stdout or "") + (r.stderr or ""))
        report.add_step(s); _step(s)
        return False

    s = StepResult(name, PASS, f"topic={topic}  retention={KAFKA_TOPIC_RETENTION_MS}ms")
    report.add_step(s); _step(s)
    return True


def step_kafka_wait_topic_ready(report: SmokeTestReport, kafka_ns: str,
                                broker: str, container: str | None,
                                kafka_bin: str, topic: str,
                                ) -> tuple[bool, str]:
    """Wait until topic has partition and leader assigned."""
    name = "Wait for Kafka topic readiness"
    describe_cmd = (
        f"{kafka_bin}/kafka-topics.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
        f"--describe --topic {topic}"
    )
    last_out = ""

    for attempt in range(1, KAFKA_READY_MAX_RETRIES + 1):
        r = kubectl_exec(kafka_ns, broker, describe_cmd, container=container, timeout=30)
        out = (r.stdout or "") + ("\n" + r.stderr if r.stderr else "")
        last_out = out.strip()
        if r.returncode == 0:
            has_partition = "Partition: 0" in out or "PartitionCount:1" in out
            leader_ready = "Leader: -1" not in out and "Leader:" in out
            if has_partition and leader_ready:
                s = StepResult(name, PASS, f"topic={topic} ready on attempt {attempt}")
                report.add_step(s); _step(s)
                return True, last_out

        if attempt < KAFKA_READY_MAX_RETRIES:
            time.sleep(KAFKA_READY_RETRY_DELAY)

    s = StepResult(name, FAIL,
                   f"Topic '{topic}' not ready after {KAFKA_READY_MAX_RETRIES} attempts",
                   last_out[:1000])
    report.add_step(s); _step(s)
    return False, last_out


def _kafka_end_offset(kafka_ns: str, broker: str,
                      container: str | None,
                      kafka_bin: str, topic: str
                      ) -> tuple[int | None, str]:
    """Return topic end offset and raw output using available Kafka CLI."""
    commands = [
        (
            f"{kafka_bin}/kafka-get-offsets.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
            f"--topic {topic}"
        ),
        (
            f"{kafka_bin}/kafka-run-class.sh kafka.tools.GetOffsetShell "
            f"--broker-list {KAFKA_BOOTSTRAP} --topic {topic} --time -1"
        ),
    ]

    for cmd in commands:
        r = kubectl_exec(kafka_ns, broker, cmd, container=container, timeout=30)
        raw = ((r.stdout or "") + ("\n" + r.stderr if r.stderr else "")).strip()
        if r.returncode != 0 or not raw:
            continue
        total = 0
        parsed = False
        for line in raw.splitlines():
            parts = line.strip().split(":")
            if len(parts) >= 3:
                try:
                    total += int(parts[-1])
                    parsed = True
                except ValueError:
                    pass
        if parsed:
            return total, raw

    return None, "offset command unavailable or parse failed"


def step_kafka_wait_offsets(report: SmokeTestReport, kafka_ns: str,
                            broker: str, container: str | None,
                            kafka_bin: str, topic: str,
                            baseline_offset: int | None
                            ) -> tuple[bool, int | None, str]:
    """Wait until topic end offset increases after produce."""
    name = "Wait for Kafka topic data"
    last_raw = ""
    for attempt in range(1, KAFKA_OFFSET_MAX_RETRIES + 1):
        end_offset, raw = _kafka_end_offset(kafka_ns, broker, container, kafka_bin, topic)
        last_raw = raw
        if end_offset is not None:
            if baseline_offset is None and end_offset > 0:
                s = StepResult(name, PASS,
                               f"end_offset={end_offset} on attempt {attempt}")
                report.add_step(s); _step(s)
                return True, end_offset, raw
            if baseline_offset is not None and end_offset > baseline_offset:
                s = StepResult(name, PASS,
                               f"offset advanced {baseline_offset}->{end_offset} on attempt {attempt}")
                report.add_step(s); _step(s)
                return True, end_offset, raw

        if attempt < KAFKA_OFFSET_MAX_RETRIES:
            time.sleep(KAFKA_OFFSET_RETRY_DELAY)

    s = StepResult(name, FAIL,
                   f"Topic '{topic}' has no observable new offsets after produce",
                   f"baseline={baseline_offset}; raw={last_raw[:1000]}")
    report.add_step(s); _step(s)
    return False, None, last_raw


def step_kafka_produce(report: SmokeTestReport, kafka_ns: str,
                       broker: str, container: str | None,
                       kafka_bin: str, topic: str,
                       message: dict) -> tuple[bool, str, str, str]:
    """Produce one JSON message to Kafka topic."""
    name = "Produce message to Kafka"
    msg_str = json.dumps(message, separators=(",", ":"))
    # Escape single quotes for shell
    msg_escaped = msg_str.replace("'", "'\\''")
    cmd = (
        f"printf '%s\\n' '{msg_escaped}' | "
        f"{kafka_bin}/kafka-console-producer.sh "
        f"--bootstrap-server {KAFKA_BOOTSTRAP} --topic {topic} "
        f"--producer-property acks=all"
    )
    r = kubectl_exec(kafka_ns, broker, cmd, container=container, timeout=30)
    stdout = (r.stdout or "").strip()
    stderr = (r.stderr or "").strip()
    if r.returncode != 0:
        s = StepResult(name, FAIL,
                       "Produce failed",
                       f"cmd={cmd}; stdout={stdout[:700]}; stderr={stderr[:700]}")
        report.add_step(s); _step(s)
        return False, cmd, stdout, stderr

    s = StepResult(name, PASS, f"Produced 1 message to {topic}")
    report.add_step(s); _step(s)
    return True, cmd, stdout, stderr


def step_kafka_consume(report: SmokeTestReport, kafka_ns: str,
                       broker: str, container: str | None,
                       kafka_bin: str, topic: str,
                       expected_id: str,
                       diagnostics: dict[str, str],
                       start_offset: int = 0) -> tuple[bool, str]:
    """Consume message from Kafka topic and verify content."""
    name = "Consume message from Kafka"
    cmd_targeted = (
        f"{kafka_bin}/kafka-console-consumer.sh "
        f"--bootstrap-server {KAFKA_BOOTSTRAP} --topic {topic} "
        f"--partition 0 --offset {start_offset} "
        f"--max-messages {KAFKA_CONSUME_MAX_MESSAGES} "
        f"--timeout-ms {CONSUMER_TIMEOUT_MS}"
    )
    cmd_fallback = (
        f"{kafka_bin}/kafka-console-consumer.sh "
        f"--bootstrap-server {KAFKA_BOOTSTRAP} --topic {topic} "
        f"--from-beginning --max-messages {KAFKA_CONSUME_MAX_MESSAGES} "
        f"--timeout-ms {CONSUMER_TIMEOUT_MS}"
    )

    last_stdout = ""
    last_stderr = ""
    for attempt in range(1, KAFKA_CONSUME_MAX_RETRIES + 1):
        r = kubectl_exec(kafka_ns, broker, cmd_targeted, container=container,
                         timeout=CONSUMER_EXEC_TIMEOUT)
        # Fallback for Kafka versions/clients where targeted options may behave unexpectedly.
        if r.returncode != 0:
            r = kubectl_exec(kafka_ns, broker, cmd_fallback, container=container,
                             timeout=CONSUMER_EXEC_TIMEOUT)
        stdout = r.stdout or ""
        stderr = r.stderr or ""
        last_stdout = stdout
        last_stderr = stderr

        for line in stdout.splitlines():
            if expected_id in line:
                consumed_msg = line.strip()
                s = StepResult(
                    name, PASS,
                    f"Consumed message containing test_id={expected_id} on attempt {attempt}")
                report.add_step(s); _step(s)
                return True, consumed_msg

        if attempt < KAFKA_CONSUME_MAX_RETRIES:
            print(f"    [consume] attempt {attempt}/{KAFKA_CONSUME_MAX_RETRIES}: "
                  f"message not found yet, retrying in {KAFKA_CONSUME_RETRY_DELAY}s...")
            time.sleep(KAFKA_CONSUME_RETRY_DELAY)

    details = (
        f"topic={topic}; test_id={expected_id}; broker={broker}; start_offset={start_offset}; "
        f"cmd_targeted={cmd_targeted}; cmd_fallback={cmd_fallback}; "
        f"topic_describe={diagnostics.get('topic_describe', '')[:500]}; "
        f"offset_before={diagnostics.get('offset_before', '')[:200]}; "
        f"offset_after={diagnostics.get('offset_after', '')[:200]}; "
        f"producer_stdout={diagnostics.get('producer_stdout', '')[:300]}; "
        f"producer_stderr={diagnostics.get('producer_stderr', '')[:300]}; "
        f"consumer_stdout={last_stdout[:700]}; consumer_stderr={last_stderr[:300]}"
    )
    s = StepResult(name, FAIL,
                   f"Test message with id '{expected_id}' not found after {KAFKA_CONSUME_MAX_RETRIES} attempts",
                   details)
    report.add_step(s); _step(s)
    return False, ""


def step_kafka_delete_topic(kafka_ns: str, broker: str,
                            container: str | None,
                            kafka_bin: str, topic: str) -> bool:
    """Delete temporary Kafka topic (cleanup)."""
    cmd = (
        f"{kafka_bin}/kafka-topics.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
        f"--delete --topic {topic} 2>&1"
    )
    r = kubectl_exec(kafka_ns, broker, cmd, container=container, timeout=30)
    return r.returncode == 0 or "does not exist" in (r.stdout or "").lower()


# ============================================================================
# MILVUS STEPS
# ============================================================================

def _check_pymilvus() -> bool:
    """Check if pymilvus is importable."""
    try:
        import pymilvus  # noqa: F401
        return True
    except ImportError:
        return False


def step_milvus_portforward_start(milvus_ns: str, milvus_svc: str
                                  ) -> subprocess.Popen | None:
    """Start kubectl port-forward to Milvus. Returns Popen handle."""
    cmd = [
        "kubectl", "-n", milvus_ns, "port-forward",
        f"svc/{milvus_svc}", f"{MILVUS_LOCAL_PORT}:{MILVUS_PORT}",
    ]
    try:
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        # Wait briefly for port-forward to establish
        time.sleep(PORTFORWARD_STARTUP_WAIT)
        if proc.poll() is not None:
            return None
        return proc
    except (OSError, FileNotFoundError):
        return None


def step_milvus_portforward_stop(proc: subprocess.Popen | None) -> None:
    """Stop the port-forward process."""
    if proc is None:
        return
    try:
        proc.terminate()
        proc.wait(timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        try:
            proc.kill()
        except OSError:
            pass


def step_milvus_connect(report: SmokeTestReport) -> "MilvusClient | None":
    """Connect to Milvus via local port-forward."""
    name = "Connect to Milvus"

    if not _check_pymilvus():
        s = StepResult(name, FAIL,
                       "pymilvus is required for Milvus smoke test. "
                       "Install with: pip install pymilvus")
        report.add_step(s); _step(s)
        return None

    from pymilvus import MilvusClient     # noqa: E402, F811

    uri = f"http://127.0.0.1:{MILVUS_LOCAL_PORT}"
    try:
        client = MilvusClient(uri=uri, timeout=15)
        dbs = client.list_databases()
        s = StepResult(name, PASS, f"Connected. databases={dbs}")
        report.add_step(s); _step(s)
        return client
    except Exception as exc:
        s = StepResult(name, FAIL,
                       f"Connection failed: {type(exc).__name__}: {str(exc)[:150]}")
        report.add_step(s); _step(s)
        return None


def step_milvus_create_collection(report: SmokeTestReport,
                                  client: "MilvusClient",
                                  collection: str) -> bool:
    """Create temporary Milvus collection."""
    name = "Create temp Milvus collection"
    try:
        client.create_collection(
            collection_name=collection,
            dimension=MILVUS_DIM,
            auto_id=True,
        )
        s = StepResult(name, PASS, f"collection={collection}  dim={MILVUS_DIM}")
        report.add_step(s); _step(s)
        return True
    except Exception as exc:
        s = StepResult(name, FAIL,
                       f"Create failed: {type(exc).__name__}: {str(exc)[:150]}")
        report.add_step(s); _step(s)
        return False


def _milvus_row_count(client: "MilvusClient", collection: str) -> int | None:
    """Return collection row count from stats, or None if unavailable."""
    try:
        stats = client.get_collection_stats(collection)
        if isinstance(stats, dict):
            raw = stats.get("row_count", stats.get("rowCount"))
            if raw is not None:
                return int(raw)
    except Exception:
        return None
    return None


def _milvus_index_metric_type(client: "MilvusClient", collection: str
                              ) -> str | None:
    """Infer metric_type from collection indexes, if available."""
    try:
        index_names = client.list_indexes(collection)
        if not index_names:
            return None
        first_index = index_names[0]
        try:
            desc = client.describe_index(collection, first_index)
        except TypeError:
            desc = client.describe_index(
                collection_name=collection,
                index_name=first_index,
            )
        if isinstance(desc, dict):
            params = desc.get("params", desc.get("index_param", {}))
            if isinstance(params, dict):
                metric = params.get("metric_type")
                if metric:
                    return str(metric)
            for key in ("metric_type", "metricType"):
                if key in desc and desc[key]:
                    return str(desc[key])
    except Exception:
        return None
    return None


def step_milvus_insert(report: SmokeTestReport,
                       client: "MilvusClient",
                       collection: str,
                       text_payload: str) -> tuple[bool, list, dict[str, str]]:
    """Insert one dummy vector and enforce visibility preconditions.

    Returns (success, inserted_ids, diagnostics).
    """
    name = "Insert dummy vector into Milvus"
    vector = [0.01] * MILVUS_DIM
    data = [{"vector": vector, "text": text_payload}]
    diag: dict[str, str] = {}

    try:
        before_count = _milvus_row_count(client, collection)
        diag["num_entities_before_flush"] = str(before_count)

        res = client.insert(collection_name=collection, data=data)
        ids = res.get("ids", []) if isinstance(res, dict) else []
        diag["insert_ids"] = str(ids)

        if not ids:
            s = StepResult(name, FAIL,
                           "Insert returned no primary key ids",
                           f"insert_result={str(res)[:600]}")
            report.add_step(s); _step(s)
            return False, [], diag

        client.flush(collection_name=collection)

        # Explicitly load before search/query
        try:
            client.load_collection(collection_name=collection)
        except TypeError:
            client.load_collection(collection)

        load_state = "unknown"
        try:
            load_state = str(client.get_load_state(collection))
        except Exception:
            pass
        diag["load_state"] = load_state

        # Wait until entity count is visible
        after_count: int | None = None
        for _attempt in range(1, MILVUS_ENTITY_WAIT_MAX_RETRIES + 1):
            after_count = _milvus_row_count(client, collection)
            if after_count is not None and after_count > 0:
                break
            time.sleep(MILVUS_ENTITY_WAIT_RETRY_DELAY)
        diag["num_entities_after_flush"] = str(after_count)

        if after_count is None or after_count <= 0:
            s = StepResult(
                name, FAIL,
                "Inserted row not visible after flush/load wait",
                f"inserted_primary_key={ids[0]}; before={before_count}; after={after_count}; "
                f"load_state={load_state}; wait_retries={MILVUS_ENTITY_WAIT_MAX_RETRIES}")
            report.add_step(s); _step(s)
            return False, ids, diag

        s = StepResult(
            name,
            PASS,
            f"Inserted 1 record. primary_key={ids[0]} entities_before={before_count} "
            f"entities_after={after_count} load_state={load_state}")
        report.add_step(s); _step(s)
        return True, ids, diag
    except Exception as exc:
        s = StepResult(name, FAIL,
                       f"Insert failed: {type(exc).__name__}: {str(exc)[:150]}")
        report.add_step(s); _step(s)
        return False, [], diag


def _collect_milvus_diagnostics(client: "MilvusClient",
                                collection: str) -> str:
    """Gather diagnostics for a failed search — never raises."""
    diag: list[str] = []
    try:
        diag.append(f"collection={collection}")
        desc = client.describe_collection(collection)
        if isinstance(desc, dict):
            fields = desc.get("fields", [])
            field_names = [f.get("name", "?") for f in fields]
            diag.append(f"fields={field_names}")
        stats = client.get_collection_stats(collection)
        if stats:
            row_count = stats.get("row_count", stats.get("rowCount", "?"))
            diag.append(f"row_count={row_count}")
        load_state = client.get_load_state(collection)
        diag.append(f"load_state={load_state}")
        indexes = client.list_indexes(collection)
        diag.append(f"indexes={indexes}")
    except Exception as exc:
        diag.append(f"diag_error={type(exc).__name__}: {str(exc)[:80]}")
    return "; ".join(diag)


def _infer_milvus_fields(client: "MilvusClient", collection: str
                         ) -> tuple[str | None, str | None]:
    """Infer vector field and primary key field names from collection schema."""
    vector_field: str | None = None
    pk_field: str | None = None
    try:
        desc = client.describe_collection(collection)
        if isinstance(desc, dict):
            fields = desc.get("fields", [])
            for field in fields:
                fname = field.get("name")
                ftype = str(field.get("type", "")).lower()
                if field.get("is_primary"):
                    pk_field = fname
                if "vector" in ftype and vector_field is None:
                    vector_field = fname
            if vector_field is None:
                for fallback_name in ("vector", "embedding", "dense_vector"):
                    if any(f.get("name") == fallback_name for f in fields):
                        vector_field = fallback_name
                        break
            if pk_field is None:
                for fallback_pk in ("id", "pk", "primary_id"):
                    if any(f.get("name") == fallback_pk for f in fields):
                        pk_field = fallback_pk
                        break
    except Exception:
        pass
    return vector_field, pk_field


def step_milvus_search(report: SmokeTestReport,
                       client: "MilvusClient",
                       collection: str,
                       inserted_ids: list | None = None,
                       insert_diag: dict[str, str] | None = None) -> bool:
    """Search for the dummy vector in Milvus with retry loop.

    After insert + flush, data may not be immediately searchable.
    Retries up to MILVUS_SEARCH_MAX_RETRIES times with a short delay.
    """
    name = "Search dummy vector in Milvus"
    query_vector = [0.01] * MILVUS_DIM

    vector_field, pk_field = _infer_milvus_fields(client, collection)
    query_filter = ""
    if inserted_ids and pk_field:
        first_id = inserted_ids[0]
        if isinstance(first_id, str):
            query_filter = f'{pk_field} == "{first_id}"'
        else:
            query_filter = f"{pk_field} == {first_id}"

    query_by_id_found = False
    query_by_id_count = 0

    # Query-by-id check before vector search
    if query_filter:
        try:
            query_rows = client.query(
                collection_name=collection,
                filter=query_filter,
                output_fields=["*"],
                limit=1,
            )
            query_by_id_count = len(query_rows)
            query_by_id_found = query_by_id_count > 0
            print(f"    [search] pre-check query rows={query_by_id_count} filter={query_filter}")
        except Exception as query_exc:
            print(f"    [search] pre-check query warning: {type(query_exc).__name__}: {str(query_exc)[:120]}")

    metric_type = _milvus_index_metric_type(client, collection)

    last_error: str = ""
    last_result_count = 0
    used_search_params: dict[str, object] = {}
    for attempt in range(1, MILVUS_SEARCH_MAX_RETRIES + 1):
        try:
            search_kwargs: dict = {
                "collection_name": collection,
                "data": [query_vector],
                "limit": 1,
                "output_fields": ["text"],
                "consistency_level": "Strong",
            }
            if vector_field:
                search_kwargs["anns_field"] = vector_field
            if metric_type:
                search_kwargs["search_params"] = {"metric_type": metric_type}
            used_search_params = dict(search_kwargs)

            try:
                results = client.search(**search_kwargs)
            except TypeError:
                # Backward compatibility for pymilvus clients without some kwargs.
                search_kwargs.pop("consistency_level", None)
                results = client.search(**search_kwargs)
                used_search_params = dict(search_kwargs)

            last_result_count = len(results[0]) if results and len(results) > 0 else 0
            if results and len(results) > 0 and len(results[0]) > 0:
                top_hit = results[0][0]
                s = StepResult(
                    name, PASS,
                    f"Found {len(results[0])} result(s) on attempt {attempt}. "
                    f"Top score={top_hit.get('distance', '?')} "
                    f"query_by_id={query_by_id_count} "
                    f"vector_field={vector_field or 'auto'} "
                    f"metric_type={metric_type or 'default'}")
                report.add_step(s); _step(s)
                return True
            else:
                last_error = f"0 results on attempt {attempt}/{MILVUS_SEARCH_MAX_RETRIES}"
        except Exception as exc:
            last_error = f"{type(exc).__name__}: {str(exc)[:120]}"

        if attempt < MILVUS_SEARCH_MAX_RETRIES:
            print(f"    [search] attempt {attempt}/{MILVUS_SEARCH_MAX_RETRIES}: "
                  f"{last_error} — retrying in {MILVUS_SEARCH_RETRY_DELAY}s…")
            time.sleep(MILVUS_SEARCH_RETRY_DELAY)

    # All retries exhausted — collect diagnostics
    diag = _collect_milvus_diagnostics(client, collection)
    detail_parts = [
        f"last_error={last_error}",
        f"retries={MILVUS_SEARCH_MAX_RETRIES}",
        f"vector_field={vector_field}",
        f"metric_type={metric_type}",
        f"search_params={str(used_search_params)[:350]}",
        f"pk_field={pk_field}",
        f"query_filter={query_filter}",
        f"query_by_id_result_count={query_by_id_count}",
        f"vector_search_result_count={last_result_count}",
    ]
    if inserted_ids:
        detail_parts.append(f"inserted_primary_key={inserted_ids[0]}")
    if insert_diag:
        detail_parts.append(
            f"entities_before={insert_diag.get('num_entities_before_flush')}; "
            f"entities_after={insert_diag.get('num_entities_after_flush')}; "
            f"load_state={insert_diag.get('load_state')}"
        )

    if query_by_id_found:
        failure_msg = "Query-by-id succeeded but vector search returned 0 results (Milvus search/index/load issue)"
    else:
        failure_msg = "Query-by-id failed and vector search returned 0 results (insert visibility/flush/load issue)"

    detail_parts.append(diag)

    s = StepResult(
        name, FAIL,
        failure_msg,
        "; ".join(detail_parts))
    report.add_step(s); _step(s)
    return False


def step_milvus_drop_collection(client: "MilvusClient",
                                collection: str) -> bool:
    """Drop temporary Milvus collection (cleanup)."""
    try:
        if client.has_collection(collection):
            client.drop_collection(collection)
        return True
    except Exception:
        return False


# ============================================================================
# Report generation
# ============================================================================

def generate_summary_md(report: SmokeTestReport) -> str:
    """Generate a human-readable Markdown summary."""
    lines: list[str] = []
    lines.append(f"# {TOOL_NAME} — Report")
    lines.append("")
    lines.append(f"> **{DISCLAIMER}**")
    lines.append("")
    lines.append("## Environment")
    lines.append("")
    lines.append(f"| Field | Value |")
    lines.append(f"|-------|-------|")
    lines.append(f"| Environment | `{report.environment}` |")
    lines.append(f"| Region | `{report.region}` |")
    lines.append(f"| Timestamp | `{report.timestamp}` |")
    lines.append(f"| kubectl context | `{report.kubectl_context}` |")
    lines.append(f"| Kafka namespace | `{report.kafka_namespace}` |")
    lines.append(f"| Milvus namespace | `{report.milvus_namespace}` |")
    lines.append(f"| Milvus service | `{report.milvus_service}` |")
    lines.append(f"| Test Kafka topic | `{report.test_topic}` |")
    lines.append(f"| Test Milvus collection | `{report.test_collection}` |")
    lines.append(f"| Overall status | **{report.overall_status}** |")
    if report.overall_reason:
        lines.append(f"| Failure reason | {report.overall_reason} |")
    lines.append(f"| Cleanup | {report.cleanup_status} |")
    lines.append("")
    lines.append("## Steps")
    lines.append("")
    lines.append("| # | Step | Status | Message |")
    lines.append("|---|------|--------|---------|")
    for i, s in enumerate(report.steps, 1):
        lines.append(f"| {i} | {s.name} | **{s.status}** | {s.message} |")
    lines.append("")
    lines.append("## Limitations")
    lines.append("")
    lines.append("This test validates **infrastructure readiness only**:")
    lines.append("")
    lines.append("- Does NOT validate real Enterprise Memory API")
    lines.append("- Does NOT validate real EM ingestion contract")
    lines.append("- Does NOT validate real EM Kafka topics")
    lines.append("- Does NOT validate real EM consumer groups or lag")
    lines.append("- Does NOT validate real embedding generation")
    lines.append("- Does NOT validate real EM write to Milvus")
    lines.append("- Does NOT validate MinIO upload/download path")
    lines.append("- Does NOT validate application-level retrieval/memory flow")
    lines.append("")
    lines.append(f"---\n\n*Generated by {TOOL_NAME} v{TOOL_VERSION}*")
    return "\n".join(lines)


# ============================================================================
# Main orchestrator
# ============================================================================

def run_smoke_test(args: argparse.Namespace) -> int:
    """Execute the simulated smoke test. Returns exit code."""

    ts = _make_ts_tag()
    report = SmokeTestReport(
        environment=args.env,
        region=args.region,
        timestamp=ts,
        kafka_namespace=args.kafka_namespace,
        milvus_namespace=args.milvus_namespace,
        milvus_service=args.milvus_service,
        test_topic=make_topic_name(ts),
        test_collection=make_collection_name(ts),
    )

    output_dir = Path(args.output_dir) if args.output_dir else Path(
        f"reports/em_kafka_milvus_validation/{args.env}/{ts}/simulated-kafka-milvus"
    )

    _banner(TOOL_NAME)
    print(f"  Version:    {TOOL_VERSION}")
    print(f"  Disclaimer: {DISCLAIMER}")
    print(f"  Environment: {args.env}")
    print(f"  Region:      {args.region}")
    print(f"  Kafka NS:    {args.kafka_namespace}")
    print(f"  Milvus NS:   {args.milvus_namespace}")
    print(f"  Test topic:  {report.test_topic}")
    print(f"  Test coll:   {report.test_collection}")
    print(f"  Output:      {output_dir}")
    print()

    # --- Safety gates ---
    ok, reason = check_safety_gates(args)
    if not ok:
        print(f"\n  [GATE] {reason}")
        s = StepResult("Safety gates", FAIL, reason)
        report.add_step(s); _step(s)
        report.overall_status = FAIL
        report.overall_reason = reason
        report.cleanup_status = "N/A (dry-run)"
        _write_reports(report, output_dir)
        return 2

    s = StepResult("Safety gates", PASS,
                   f"env={args.env} confirmed, flow enabled")
    report.add_step(s); _step(s)

    # Simulated-mode note:
    # This flow validates Kafka + Milvus infrastructure only.
    # It does NOT call Enterprise Memory API and does NOT validate real EM ingestion.

    # Track temporary resources created by this simulated flow.
    # They are always cleaned up in the finally block below.
    topic_created = False
    collection_created = False
    milvus_client: "MilvusClient | None" = None     # type: ignore[name-defined]
    pf_proc: subprocess.Popen | None = None

    kafka_broker = ""
    kafka_container: str | None = None
    kafka_bin = ""
    kafka_diag: dict[str, str] = {}
    test_id = f"smoke-{ts}-{uuid.uuid4().hex[:8]}"
    test_message = {
        "test_id": test_id,
        "tool": TOOL_NAME,
        "environment": args.env,
        "timestamp": ts,
        "purpose": "infrastructure-smoke-test",
        "disclaimer": "NOT a real EM ingestion event",
    }

    try:
        # ==============================================
        # Phase 1: Cluster verification
        # ==============================================
        _banner("Phase 1: Cluster Verification")
        if not step_verify_cluster(report):
            return 2

        # ==============================================
        # Phase 2: Kafka smoke test (temporary topic only)
        # ==============================================
        _banner("Phase 2: Kafka Smoke Test")

        kafka_broker, kafka_container, kafka_bin = step_discover_kafka(
            report, args.kafka_namespace)
        if not kafka_broker:
            return 2

        if not step_kafka_create_topic(
                report, args.kafka_namespace, kafka_broker,
                kafka_container, kafka_bin, report.test_topic):
            return 2
        topic_created = True

        topic_ready_ok, topic_describe = step_kafka_wait_topic_ready(
            report, args.kafka_namespace, kafka_broker,
            kafka_container, kafka_bin, report.test_topic)
        kafka_diag["topic_describe"] = topic_describe
        if not topic_ready_ok:
            return 2

        offset_before, offset_before_raw = _kafka_end_offset(
            args.kafka_namespace, kafka_broker, kafka_container,
            kafka_bin, report.test_topic)
        kafka_diag["offset_before"] = offset_before_raw

        produce_ok, producer_cmd, producer_stdout, producer_stderr = step_kafka_produce(
                report, args.kafka_namespace, kafka_broker,
                kafka_container, kafka_bin, report.test_topic,
            test_message)
        kafka_diag["producer_cmd"] = producer_cmd
        kafka_diag["producer_stdout"] = producer_stdout
        kafka_diag["producer_stderr"] = producer_stderr
        if not produce_ok:
            return 2

        offset_ok, _offset_after, offset_after_raw = step_kafka_wait_offsets(
            report, args.kafka_namespace, kafka_broker,
            kafka_container, kafka_bin, report.test_topic,
            offset_before)
        kafka_diag["offset_after"] = offset_after_raw
        if not offset_ok:
            return 2

        consume_ok, consumed_raw = step_kafka_consume(
            report, args.kafka_namespace, kafka_broker,
            kafka_container, kafka_bin, report.test_topic,
            test_id, kafka_diag, start_offset=offset_before or 0)
        if not consume_ok:
            return 2

        # ==============================================
        # Phase 3: Milvus smoke test (temporary collection only)
        # ==============================================
        _banner("Phase 3: Milvus Smoke Test")

        # Start port-forward
        pf_step_name = "Start Milvus port-forward"
        pf_proc = step_milvus_portforward_start(
            args.milvus_namespace, args.milvus_service)
        if pf_proc is None:
            s = StepResult(pf_step_name, FAIL,
                           f"port-forward to svc/{args.milvus_service} failed")
            report.add_step(s); _step(s)
            return 2
        s = StepResult(pf_step_name, PASS,
                       f"port-forward svc/{args.milvus_service} "
                       f"{MILVUS_LOCAL_PORT}:{MILVUS_PORT}")
        report.add_step(s); _step(s)

        # Connect
        milvus_client = step_milvus_connect(report)
        if milvus_client is None:
            return 2

        # Create collection
        if not step_milvus_create_collection(
                report, milvus_client, report.test_collection):
            return 2
        collection_created = True

        # Insert — use consumed Kafka message as the payload text
        text_payload = consumed_raw if consumed_raw else json.dumps(test_message)
        insert_ok, inserted_ids, insert_diag = step_milvus_insert(
                report, milvus_client, report.test_collection,
                text_payload)
        if not insert_ok:
            return 2

        # Search
        if not step_milvus_search(report, milvus_client,
                      report.test_collection, inserted_ids,
                      insert_diag):
            return 2

        # ==============================================
        # Phase 4: Combined flow summary
        # ==============================================
        _banner("Phase 4: Combined Flow Result")
        combo = StepResult(
            "Simulated Kafka -> Milvus flow",
            PASS,
            f"Kafka produce+consume OK, Milvus insert+search OK. "
            f"test_id={test_id}",
        )
        report.add_step(combo); _step(combo)

    finally:
        # ==============================================
        # Phase 5: Cleanup
        # ==============================================
        # Cleanup is always attempted for simulated resources, even if a step fails.
        # This avoids leaving test-only topic/collection behind.
        _banner("Phase 5: Cleanup")
        cleanup_ok = True

        # Cleanup Milvus collection
        if collection_created and milvus_client is not None:
            if step_milvus_drop_collection(milvus_client, report.test_collection):
                print(f"  [OK] Dropped Milvus collection: {report.test_collection}")
            else:
                print(f"  [!!] Failed to drop Milvus collection: {report.test_collection}")
                cleanup_ok = False

        # Close Milvus client
        if milvus_client is not None:
            try:
                milvus_client.close()
            except Exception:
                pass

        # Stop port-forward
        step_milvus_portforward_stop(pf_proc)
        if pf_proc is not None:
            print("  [OK] Stopped Milvus port-forward")

        # Cleanup Kafka topic
        if topic_created and kafka_broker:
            if step_kafka_delete_topic(
                    args.kafka_namespace, kafka_broker,
                    kafka_container, kafka_bin, report.test_topic):
                print(f"  [OK] Deleted Kafka topic: {report.test_topic}")
            else:
                print(f"  [!!] Failed to delete Kafka topic: {report.test_topic}")
                cleanup_ok = False

        report.cleanup_status = CLEANUP_OK if cleanup_ok else CLEANUP_FAIL
        _write_reports(report, output_dir)

    # ==============================================
    # Final status
    # ==============================================
    _banner("Final Result")
    print(f"  Status:  {report.overall_status}")
    print(f"  Cleanup: {report.cleanup_status}")
    print(f"  Report:  {output_dir}")
    print(f"\n  {DISCLAIMER}")

    if report.overall_status == FAIL:
        return 2
    if report.cleanup_status == CLEANUP_FAIL:
        return 1
    return 0


def _write_reports(report: SmokeTestReport, output_dir: Path) -> None:
    """Write summary.md and summary.json to output_dir."""
    try:
        write_artifact(output_dir, "summary.md", generate_summary_md(report))
        write_artifact(output_dir, "summary.json",
                       json.dumps(report.to_dict(), indent=2))
        print(f"\n  Reports written to: {output_dir}")
    except Exception as exc:
        print(f"\n  [!!] Failed to write reports: {exc}")


# ============================================================================
# Entry point
# ============================================================================

def main() -> None:
    args = parse_args()
    exit_code = run_smoke_test(args)
    sys.exit(exit_code)


if __name__ == "__main__":
    main()
