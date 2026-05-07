"""Kafka Consumer → Milvus Partial Pipeline Smoke Test (Write Operations)

╔══════════════════════════════════════════════════════════════════════════════╗
║  ⚠️  DO NOT USE THIS SCRIPT FOR DEMO01 OR PRODUCTION VALIDATION  ⚠️         ║
║                                                                              ║
║  THIS IS NOT A FULL E2E SMOKE TEST.                                          ║
║                                                                              ║
║  Investigation (2026-05-07) confirmed this script WILL FAIL because the     ║
║  real EM consumer requires:                                                  ║
║    1. A real file in MinIO (consumer downloads from minio_path)              ║
║    2. Valid LiteLLM credentials (litellm_proxy_url, team_id, team_key)       ║
║    3. A tenant_config row in PostgreSQL (tenant_id + classification_context) ║
║    4. An ingestion DB record for status tracking                             ║
║                                                                              ║
║  A fake direct-Kafka message will FAIL at the MinIO download step and       ║
║  NEVER reach the embedding/Milvus stage.                                     ║
║                                                                              ║
║  Additionally, it creates UNNECESSARY failed/retry/DLQ events that           ║
║  pollute monitoring and alerting.                                            ║
║                                                                              ║
║  CORRECT APPROACH: Use the Enterprise Memory API (POST /v1/ingestions)       ║
║  which handles MinIO upload, tenant config lookup, and Kafka event           ║
║  production internally. See the runbook for the API-based E2E design.       ║
║                                                                              ║
║  This script is kept ONLY for local experimental/development purposes.       ║
║  It has been REMOVED from the GitHub Actions workflow.                        ║
╚══════════════════════════════════════════════════════════════════════════════╝

Historical context:
  This script produces a message DIRECTLY to the Kafka ingestion topic.
  This BYPASSES the full Enterprise Memory API path:
    - Enterprise Memory API validation
    - MinIO document upload
    - Ingestion DB record creation
    - Normal producer code path

  It was intended to validate: Kafka consumer → chunking → embeddings → Milvus insert
  But since the consumer's first step is to download from MinIO using minio_path,
  a fabricated message cannot be processed successfully.

Safety features (retained for experimental use):
  - DISABLED by default (dry-run only)
  - Write mode requires: --allow-write-test --confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA"
  - Cleanup/deletion is DISABLED by default (requires separate --allow-cleanup flag)
  - Uses unique identifiers prefixed with 'PIPELINE_DIAGNOSTICS_SMOKE_TEST'
  - Max 1 test document per run (hard cap)
  - If cleanup is not enabled, reports what was created and how to clean manually

Usage (LOCAL EXPERIMENTAL ONLY — NOT for CI/CD):
    # Dry-run (default): shows what would happen, NO writes
    python em_kafka_consumer_milvus_smoke_test.py \\
        --env demo01 --collection _emtenant1_sop_en_embeddings

    # Actual write test (produces to Kafka, verifies Milvus):
    python em_kafka_consumer_milvus_smoke_test.py \\
        --env demo01 --collection _emtenant1_sop_en_embeddings \\
        --allow-write-test --confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA"

    # With cleanup (deletes test vector after verification):
    python em_kafka_consumer_milvus_smoke_test.py \\
        --env demo01 --collection _emtenant1_sop_en_embeddings \\
        --allow-write-test --confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA" \\
        --allow-cleanup

KNOWN LIMITATION:
    This test WILL FAIL because the consumer downloads the file from MinIO
    using minio_path from the Kafka event. A fabricated message without a real
    MinIO object will cause the consumer to fail at the download step.

    For proper E2E testing, use POST /v1/ingestions with:
      - Bearer token (Keycloak backend client)
      - Headers: tenant-id, classification-context, language
      - Body: multipart/form-data with files field
    See: docs/runbooks/enterprise-memory-kafka-milvus-diagnostics.md
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import textwrap
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Final

# =============================================================================
# Constants
# =============================================================================

TOOL_NAME: Final[str] = "Kafka Consumer → Milvus Partial Smoke Test"
TOOL_VERSION: Final[str] = "2.0.0"
TEST_PREFIX: Final[str] = "PIPELINE_DIAGNOSTICS_SMOKE_TEST"
CONFIRM_PHRASE: Final[str] = "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA"
MAX_WAIT_SECONDS: Final[int] = 120
POLL_INTERVAL_SECONDS: Final[int] = 5
HARD_CAP_DOCUMENTS: Final[int] = 1

KUBECTL_TIMEOUT: Final[int] = 30
KUBECTL_EXEC_TIMEOUT: Final[int] = 60


# =============================================================================
# Helpers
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


# =============================================================================
# Smoke Test Steps
# =============================================================================

def _discover_broker_pod(kafka_namespace: str) -> tuple[str, str | None, str]:
    """Discover Kafka broker pod and find kafka bin path."""
    all_pods = _discover_pods(kafka_namespace)
    broker_pod = ""
    preferred = ["kafka-cluster-kafka-brokers-0", "kafka-cluster-kafka-0", "-kafka-brokers-0", "-kafka-0"]
    for pattern in preferred:
        matches = [p for p in all_pods if pattern in p]
        if matches:
            broker_pod = matches[0]
            break
    if not broker_pod:
        skip = ["operator", "exporter", "connect", "zookeeper", "entity"]
        candidates = [p for p in all_pods if "kafka" in p.lower() and not any(s in p.lower() for s in skip)]
        if candidates:
            broker_pod = candidates[0]
    if not broker_pod:
        return "", None, ""

    containers = _get_pod_containers(kafka_namespace, broker_pod)
    kafka_container: str | None = "kafka" if "kafka" in containers else (containers[0] if containers else None)

    kafka_bin = "/opt/kafka/bin"
    for candidate in ["/opt/kafka/bin", "/usr/local/bin", "/usr/bin"]:
        test_result = _kubectl_exec_in_pod(kafka_namespace, broker_pod,
            f"test -f {candidate}/kafka-console-producer.sh && echo found", container=kafka_container)
        if "found" in (test_result.stdout or ""):
            kafka_bin = candidate
            break

    return broker_pod, kafka_container, kafka_bin


def _produce_test_message(
    kafka_namespace: str, broker_pod: str, kafka_container: str | None,
    kafka_bin: str, topic: str, test_payload: dict,
) -> bool:
    """Produce a single test message to Kafka topic via console-producer."""
    message_json = json.dumps(test_payload)
    # Escape single quotes for shell
    escaped = message_json.replace("'", "'\\''")
    cmd = (
        f"echo '{escaped}' | "
        f"{kafka_bin}/kafka-console-producer.sh "
        f"--bootstrap-server localhost:9092 "
        f"--topic {topic} 2>&1"
    )
    result = _kubectl_exec_in_pod(kafka_namespace, broker_pod, cmd, container=kafka_container, timeout=30)
    return result.returncode == 0


def _wait_for_milvus_vector(
    collection_name: str, test_id: str, max_wait: int = MAX_WAIT_SECONDS,
) -> tuple[bool, str]:
    """Poll Milvus for the test vector (read-only query)."""
    try:
        from pymilvus import MilvusClient  # type: ignore[import]
    except ImportError:
        return False, "pymilvus not installed"

    milvus_endpoint = os.getenv("MILVUS_ENDPOINT", "http://127.0.0.1:19530")
    client = None
    try:
        client = MilvusClient(uri=milvus_endpoint, timeout=15)
        if not client.has_collection(collection_name):
            return False, f"Collection '{collection_name}' not found"

        elapsed = 0
        while elapsed < max_wait:
            try:
                results = client.query(
                    collection_name=collection_name,
                    filter=f'ingestion_id == "{test_id}"',
                    output_fields=["ingestion_id"],
                    limit=1,
                )
                if results:
                    return True, f"Found after {elapsed}s"
            except Exception:
                pass  # Collection might not be loaded yet

            time.sleep(POLL_INTERVAL_SECONDS)
            elapsed += POLL_INTERVAL_SECONDS

        return False, f"Not found after {max_wait}s"
    except Exception as e:
        return False, f"Connection error: {type(e).__name__}: {str(e)[:100]}"
    finally:
        if client:
            try:
                client.close()
            except Exception:
                pass


def _cleanup_test_vector(collection_name: str, test_id: str) -> tuple[bool, str]:
    """Delete the test vector from Milvus (cleanup).

    SAFETY: Only deletes records matching the strict PIPELINE_DIAGNOSTICS_SMOKE_TEST prefix.
    """
    if not test_id.startswith(TEST_PREFIX):
        return False, f"REFUSED: test_id '{test_id}' does not start with '{TEST_PREFIX}'"

    try:
        from pymilvus import MilvusClient  # type: ignore[import]
    except ImportError:
        return False, "pymilvus not installed"

    milvus_endpoint = os.getenv("MILVUS_ENDPOINT", "http://127.0.0.1:19530")
    client = None
    try:
        client = MilvusClient(uri=milvus_endpoint, timeout=15)
        client.delete(
            collection_name=collection_name,
            filter=f'ingestion_id == "{test_id}"',
        )
        return True, "Cleanup successful"
    except Exception as e:
        return False, f"Cleanup failed: {type(e).__name__}: {str(e)[:100]}"
    finally:
        if client:
            try:
                client.close()
            except Exception:
                pass


# =============================================================================
# Main execution
# =============================================================================

def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Kafka Consumer → Milvus PARTIAL Pipeline Smoke Test (WRITE operations)",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=textwrap.dedent("""\
            ╔══════════════════════════════════════════════════════════════╗
            ║  THIS IS A PARTIAL PIPELINE TEST                            ║
            ║  It produces directly to Kafka, BYPASSING:                  ║
            ║    - Enterprise Memory API validation                       ║
            ║    - MinIO document upload                                  ║
            ║    - Ingestion DB record creation                           ║
            ║    - Normal EM producer code path                           ║
            ║                                                              ║
            ║  It only validates:                                          ║
            ║    Kafka consumer → chunking → embeddings → Milvus insert  ║
            ║                                                              ║
            ║  Full E2E via EM API upload is NOT IMPLEMENTED.             ║
            ╚══════════════════════════════════════════════════════════════╝

            SAFETY:
              Write mode requires BOTH:
                --allow-write-test
                --confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA"

              Cleanup/deletion requires additionally:
                --allow-cleanup

            Examples:
              # Dry-run only (no writes):
              python em_kafka_consumer_milvus_smoke_test.py \\
                  --env demo01 --collection _emtenant1_sop_en_embeddings

              # Write test (produces to Kafka, verifies Milvus):
              python em_kafka_consumer_milvus_smoke_test.py \\
                  --env demo01 --collection _emtenant1_sop_en_embeddings \\
                  --allow-write-test \\
                  --confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA"

              # Write test + cleanup:
              python em_kafka_consumer_milvus_smoke_test.py \\
                  --env demo01 --collection _emtenant1_sop_en_embeddings \\
                  --allow-write-test \\
                  --confirm "I_UNDERSTAND_THIS_CREATES_TEST_INGESTION_DATA" \\
                  --allow-cleanup
        """),
    )

    parser.add_argument("--env", default="demo01", help="Environment name")
    parser.add_argument("--region", default="us-east-1", help="AWS region")

    parser.add_argument("--kafka-namespace", default="kafka", help="Kafka K8s namespace")
    parser.add_argument("--kafka-topic", default="document.ingestion.events", help="Kafka ingestion topic")

    parser.add_argument("--milvus-namespace", default="milvus", help="Milvus K8s namespace")
    parser.add_argument("--collection", required=True, help="Milvus collection to verify against")

    parser.add_argument("--tenant", default="emtenant1", help="Tenant identifier for test payload")
    parser.add_argument("--classification-context", default="sop", help="Classification context")
    parser.add_argument("--language", default="en", help="Language code")

    parser.add_argument("--max-wait", type=int, default=MAX_WAIT_SECONDS,
                        help=f"Max seconds to wait for vector in Milvus (default: {MAX_WAIT_SECONDS})")

    parser.add_argument("--allow-write-test", action="store_true", default=False,
                        help="Enable write operations (required for actual test)")
    parser.add_argument("--confirm", type=str, default="",
                        help=f'Confirmation phrase (must be exactly: "{CONFIRM_PHRASE}")')
    parser.add_argument("--allow-cleanup", action="store_true", default=False,
                        help="Enable cleanup/deletion of test vector after verification (destructive, disabled by default)")

    return parser.parse_args()


def main() -> int:
    args = parse_args()

    test_id = f"{TEST_PREFIX}_{uuid.uuid4().hex[:12]}"
    doc_id = f"{TEST_PREFIX}_doc_{uuid.uuid4().hex[:8]}"
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")

    print(f"\n{'='*70}")
    print(f"  {TOOL_NAME} v{TOOL_VERSION}")
    print(f"{'='*70}")
    print(f"  Environment:      {args.env}")
    print(f"  Kafka topic:      {args.kafka_topic}")
    print(f"  Collection:       {args.collection}")
    print(f"  Test ID:          {test_id}")
    print(f"  Max wait:         {args.max_wait}s")
    print(f"{'='*70}")
    print()
    print("  ┌─────────────────────────────────────────────────────────────┐")
    print("  │ PARTIAL TEST: Kafka consumer → Milvus ONLY                  │")
    print("  │ This BYPASSES: EM API → MinIO → ingestion DB → producer     │")
    print("  │ Full E2E via Enterprise Memory API is NOT IMPLEMENTED.      │")
    print("  └─────────────────────────────────────────────────────────────┘")
    print()

    # --- Safety gate: determine mode ---
    write_enabled = args.allow_write_test and args.confirm == CONFIRM_PHRASE
    cleanup_enabled = write_enabled and args.allow_cleanup

    if args.allow_write_test and args.confirm and args.confirm != CONFIRM_PHRASE:
        print(f"  ERROR: --confirm value does not match required phrase.")
        print(f"         Expected: --confirm \"{CONFIRM_PHRASE}\"")
        print(f"         Got:      --confirm \"{args.confirm}\"")
        return 1

    print(f"  Write mode:       {'ENABLED' if write_enabled else 'DISABLED (dry-run)'}")
    print(f"  Cleanup mode:     {'ENABLED' if cleanup_enabled else 'DISABLED (no deletion)'}")
    print()

    # --- DRY-RUN ---
    if not write_enabled:
        print("  ╔══════════════════════════════════════════════════════════════╗")
        print("  ║  DRY-RUN MODE — No changes will be made                     ║")
        print("  ╚══════════════════════════════════════════════════════════════╝")
        print()
        print("  The following actions would be taken (but are NOT performed):")
        print()
        print("  [1] Kafka message produce:")
        print(f"      - NO Kafka message produced")
        print(f"      - Would produce to topic: {args.kafka_topic}")
        print(f"      - Would use test_id: {test_id}")
        print(f"      - Would use doc_id: {doc_id}")
        print()
        print("  [2] Enterprise Memory API upload:")
        print(f"      - NO API upload performed (NOT IMPLEMENTED in this script)")
        print()
        print("  [3] Milvus vector verification:")
        print(f"      - NO Milvus write performed")
        print(f"      - Would query collection: {args.collection}")
        print(f"      - Would filter by: ingestion_id == \"{test_id}\"")
        print()
        print("  [4] Cleanup/deletion:")
        print(f"      - NO cleanup/delete performed")
        if not args.allow_cleanup:
            print(f"      - Cleanup is disabled (requires --allow-cleanup)")
        print()
        print("  To enable write operations, run with:")
        print(f'    --allow-write-test --confirm "{CONFIRM_PHRASE}"')
        print()
        print("  To also enable cleanup, additionally pass:")
        print(f"    --allow-cleanup")
        print()
        print("  DRY-RUN complete. No infrastructure changes made.")
        return 0

    # --- WRITE MODE ---
    print("  ╔══════════════════════════════════════════════════════════════╗")
    print("  ║  WRITE MODE ACTIVE — Producing to Kafka                     ║")
    print("  ║  This is a PARTIAL test (bypasses EM API/MinIO)             ║")
    print("  ╚══════════════════════════════════════════════════════════════╝")
    print()

    # --- Build test payload ---
    test_payload = {
        "ingestion_id": test_id,
        "document_id": doc_id,
        "tenant_id": args.tenant,
        "classification_context": args.classification_context,
        "language": args.language,
        "content": f"Diagnostic smoke test document created at {timestamp}. "
                   "This should be processed by EM consumer and can be deleted after verification.",
        "metadata": {
            "source": "pipeline_diagnostics_partial_smoke_test",
            "created_at": timestamp,
            "test_id": test_id,
            "is_test_data": True,
        },
    }

    # Step 1: Discover Kafka broker
    print("  [1/4] Discovering Kafka broker...")
    broker_pod, kafka_container, kafka_bin = _discover_broker_pod(args.kafka_namespace)
    if not broker_pod:
        print("  FAILED: Could not find Kafka broker pod")
        return 2
    print(f"        Broker: {broker_pod}")
    print(f"        Bin: {kafka_bin}")

    # Step 2: Produce test message (direct to Kafka, bypasses API)
    print(f"  [2/4] Producing test message DIRECTLY to Kafka topic '{args.kafka_topic}'...")
    print(f"        (Bypasses: EM API validation, MinIO upload, ingestion DB)")
    success = _produce_test_message(
        args.kafka_namespace, broker_pod, kafka_container, kafka_bin,
        args.kafka_topic, test_payload,
    )
    if not success:
        print("  FAILED: Could not produce message to Kafka")
        return 2
    print("        Message produced successfully")
    print(f"        test_id: {test_id}")
    print(f"        doc_id:  {doc_id}")

    # Step 3: Wait for vector in Milvus
    print(f"  [3/4] Waiting for vector in Milvus (max {args.max_wait}s)...")
    found, detail = _wait_for_milvus_vector(args.collection, test_id, args.max_wait)
    if found:
        print(f"        FOUND: Vector exists! ({detail})")
    else:
        print(f"        NOT FOUND: Vector not in Milvus ({detail})")

    # Step 4: Cleanup (only if explicitly enabled)
    if cleanup_enabled:
        print("  [4/4] Cleaning up test vector (--allow-cleanup is set)...")
        if test_id.startswith(TEST_PREFIX):
            cleanup_ok, cleanup_detail = _cleanup_test_vector(args.collection, test_id)
            if cleanup_ok:
                print(f"        {cleanup_detail}")
            else:
                print(f"        WARNING: {cleanup_detail}")
                print(f"        Manual cleanup may be needed (see below)")
        else:
            print(f"        REFUSED: test_id does not have expected prefix")
    else:
        print("  [4/4] Cleanup SKIPPED (--allow-cleanup not set)")
        print()
        print("  ┌─────────────────────────────────────────────────────────────┐")
        print("  │ TEST DATA CREATED (not cleaned up):                          │")
        print(f"  │   Collection: {args.collection:<43} │")
        print(f"  │   ingestion_id: {test_id:<40} │")
        print(f"  │   document_id:  {doc_id:<40} │")
        print("  │                                                              │")
        print("  │ To clean up manually via pymilvus:                           │")
        print(f'  │   client.delete(collection_name="{args.collection}",        │')
        print(f'  │     filter=\'ingestion_id == "{test_id}"\')                   │')
        print("  │                                                              │")
        print("  │ Or re-run this script with --allow-cleanup to auto-delete.  │")
        print("  └─────────────────────────────────────────────────────────────┘")

    # --- Result ---
    print(f"\n{'='*70}")
    if found:
        print("  PARTIAL SMOKE TEST: PASSED")
        print("  Kafka consumer → chunking → embeddings → Milvus insert is functional.")
        print()
        print("  NOTE: This does NOT confirm the full E2E path:")
        print("    EM API → MinIO → Kafka producer → consumer → Milvus")
        print("  Full E2E validation via EM API upload is NOT IMPLEMENTED.")
    else:
        print("  PARTIAL SMOKE TEST: FAILED")
        print("  Consumer did not produce expected vector within timeout.")
        print("  Check Enterprise Memory consumer logs for processing errors.")
    print(f"{'='*70}\n")

    return 0 if found else 2


if __name__ == "__main__":
    sys.exit(main())
