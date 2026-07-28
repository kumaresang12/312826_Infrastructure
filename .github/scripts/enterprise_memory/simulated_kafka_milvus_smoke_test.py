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
    - Extended: multi-vector insert, flush/load/visibility, query-by-id,
      vector search quality (self-recall), performance/latency metrics

What it does NOT test:
    - Real EM API (POST /v1/ingestions)
    - Real EM ingestion contract, tenant routing, Keycloak auth
    - Real EM Kafka topics (document.ingestion.events, document.ingestion.dlq)
    - Real EM consumer group (enterprise-memory-ingestion-group)
    - Real embedding generation by EM
    - Real EM -> MinIO -> Kafka -> Milvus pipeline
    - Real application-level retrieval / memory flow

Safety:
    - Requires explicit --run-simulated-flow flag.
    - Requires the exact devops11 Enterprise Memory confirmation phrase.
    - Environment must be in the allowlist (default: devops11).
    - Stress mode (10,000 vectors) requires explicit --allow-stress.
    - Creates only temporary Kafka topic and Milvus collection with unique names.
    - Never touches existing topics, collections, pods, services, or secrets.
    - Cleanup runs in a finally block even on failure.

Exit codes:
    0 = PASS    -- all checks passed, cleanup succeeded
    1 = WARNING -- checks passed but cleanup had issues or search quality mixed
    2 = FAIL    -- one or more checks failed

Usage (dry-run):
    python simulated_kafka_milvus_smoke_test.py \\
        --env devops11 --region us-east-1

Usage (small, default):
    python simulated_kafka_milvus_smoke_test.py \\
        --env devops11 --region us-east-1 \\
        --test-size small --run-simulated-flow \\
        --confirm "I_UNDERSTAND_DEVOPS11_ENTERPRISE_MEMORY_TEST_CREATES_DATA"

Usage (stress, 10k vectors):
    python simulated_kafka_milvus_smoke_test.py \\
        --env devops11 --region us-east-1 \\
        --test-size stress --allow-stress \\
        --run-simulated-flow \\
        --confirm "I_UNDERSTAND_DEVOPS11_ENTERPRISE_MEMORY_TEST_CREATES_DATA"
"""

from __future__ import annotations

import argparse
import json
import math
import os
import signal
import subprocess
import sys
import time
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Final

# ---------------------------------------------------------------------------
# sys.path -- allow imports from sibling packages (utilities/)
# ---------------------------------------------------------------------------
_SCRIPT_DIR = Path(__file__).resolve().parent
_SCRIPTS_ROOT = _SCRIPT_DIR.parent
sys.path.insert(0, str(_SCRIPTS_ROOT))

from utilities.validation_helpers import (              # noqa: E402
    run_kubectl,
    run_aws,
    kubectl_exec,
    discover_kafka_broker,
    discover_kafka_bin,
    list_kafka_topics,
    write_artifact,
)
from enterprise_memory.enterprise_memory_kafka_milvus_validation import (  # noqa: E402
    evaluate_mutation_identity,
    WRITE_CONFIRM_PHRASE,
)

# Excel / CSV report generator (sibling module)
try:
    from enterprise_memory.excel_report_generator import (  # noqa: E402
        generate_csv_artifacts,
        generate_xlsx_workbook,
    )
    _HAS_EXCEL_GENERATOR = True
except ImportError:
    _HAS_EXCEL_GENERATOR = False

try:
    from utilities.utility import mask_sensitive_data   # noqa: E402
except ImportError:
    def mask_sensitive_data(text: str) -> str:           # type: ignore[misc]
        return text

# ============================================================================
# Constants
# ============================================================================
TOOL_NAME: Final[str] = "Isolated Kafka and Milvus infrastructure test"
TOOL_VERSION: Final[str] = "3.0.0"

CONFIRM_PHRASE: Final[str] = WRITE_CONFIRM_PHRASE
DEFAULT_ALLOWED_ENVS: Final[str] = "devops11"

KAFKA_BOOTSTRAP: Final[str] = "localhost:9092"
KAFKA_TOPIC_RETENTION_MS: Final[int] = 120_000
MILVUS_PORT: Final[int] = 19530
MILVUS_LOCAL_PORT: Final[int] = 19530

CONSUMER_TIMEOUT_MS: Final[int] = 30_000
CONSUMER_EXEC_TIMEOUT: Final[int] = 45
PORTFORWARD_STARTUP_WAIT: Final[float] = 5.0

KAFKA_READY_MAX_RETRIES: Final[int] = 10
KAFKA_READY_RETRY_DELAY: Final[float] = 2.0
KAFKA_OFFSET_MAX_RETRIES: Final[int] = 8
KAFKA_OFFSET_RETRY_DELAY: Final[float] = 2.0
KAFKA_CONSUME_MAX_RETRIES: Final[int] = 5
KAFKA_CONSUME_RETRY_DELAY: Final[float] = 5.0
KAFKA_CONSUME_MAX_MESSAGES: Final[int] = 10

MILVUS_SEARCH_MAX_RETRIES: Final[int] = 10
MILVUS_SEARCH_RETRY_DELAY: Final[float] = 2.0
MILVUS_FLUSH_TIMEOUT: Final[int] = 30
MILVUS_ENTITY_WAIT_MAX_RETRIES: Final[int] = 30
MILVUS_ENTITY_WAIT_RETRY_DELAY: Final[float] = 2.0

DEFAULT_VECTOR_DIM: Final[int] = 1024
DEFAULT_VECTOR_COUNT: Final[int] = 10
DEFAULT_SEARCH_TOP_K: Final[int] = 5
DEFAULT_QUERY_COUNT: Final[int] = 3
DEFAULT_VECTOR_MODE: Final[str] = "deterministic"
DEFAULT_VECTOR_SEED: Final[int] = 42
DEFAULT_NOISE_LEVEL: Final[float] = 0.01
DEFAULT_GROUP_COUNT: Final[int] = 3
DEFAULT_GROUP_NAMES: Final[str] = "A,B,C"
DEFAULT_GROUPED_QUERY_COUNT: Final[int] = 15
DEFAULT_GROUP_SPREAD: Final[float] = 0.05

NOISY_PASS_TOPK_HIT_RATE: Final[float] = 0.95
NOISY_WARNING_TOPK_HIT_RATE: Final[float] = 0.80
GROUPED_PASS_TOP1_RATE: Final[float] = 0.90
GROUPED_PASS_RATIO_TOPK: Final[float] = 0.80
GROUPED_WARNING_TOP1_RATE: Final[float] = 0.70
GROUPED_WARNING_RATIO_TOPK: Final[float] = 0.60

# Test-size presets (query_count included)
TEST_SIZE_PRESETS: Final[dict[str, dict[str, int]]] = {
    "small":  {"vector_dim": 64, "vector_count": 2,       "query_count": 2,  "search_top_k": 2},
    "medium": {"vector_dim": 1024, "vector_count": 100,   "query_count": 10, "search_top_k": 10},
    "large":  {"vector_dim": 1024, "vector_count": 1000,  "query_count": 20, "search_top_k": 10},
    "stress": {"vector_dim": 1024, "vector_count": 10000, "query_count": 50, "search_top_k": 10},
}

PASS: Final[str] = "PASS"
WARNING: Final[str] = "WARNING"
FAIL: Final[str] = "FAIL"
SKIP: Final[str] = "SKIP"
CLEANUP_OK: Final[str] = "CLEANUP_OK"
CLEANUP_FAIL: Final[str] = "CLEANUP_FAIL"

DISCLAIMER: Final[str] = (
    "This is an isolated Kafka and Milvus infrastructure test. "
    "It does NOT validate the real Enterprise Memory ingestion flow."
)


# ============================================================================
# Percentile helper
# ============================================================================
def _percentile(sorted_values: list[float], p: float) -> float:
    """Return the p-th percentile (0-100) from an already-sorted list."""
    if not sorted_values:
        return 0.0
    k = (len(sorted_values) - 1) * (p / 100.0)
    f = int(k)
    c = f + 1
    if c >= len(sorted_values):
        return sorted_values[-1]
    return sorted_values[f] + (k - f) * (sorted_values[c] - sorted_values[f])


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
class SearchQueryResult:
    """Result of a single search quality query."""
    query_record_index: int
    expected_id: Any = None
    expected_metadata: str = ""
    top1_id: Any = None
    top1_score: float = 0.0
    expected_found_in_top_k: bool = False
    expected_rank: int = -1          # 0-based rank; -1 = not found
    top1_match: bool = False
    result_count: int = 0
    top_k_ids: list = field(default_factory=list)
    top_k_scores: list = field(default_factory=list)
    search_latency_ms: float = 0.0


@dataclass
class NoisySearchQueryResult:
    query_record_index: int
    expected_primary_key: Any = None
    top1_id: Any = None
    top1_score: float = 0.0
    expected_found_in_top_k: bool = False
    expected_rank: int = -1
    top1_match: bool = False
    result_count: int = 0
    search_latency_ms: float = 0.0
    noise_level: float = DEFAULT_NOISE_LEVEL


@dataclass
class GroupedSearchQueryResult:
    query_record_index: int
    query_group: str = ""
    top1_id: Any = None
    top1_group: str = ""
    same_group_top1: bool = False
    same_group_count_in_top_k: int = 0
    same_group_ratio_in_top_k: float = 0.0
    expected_self_found_in_top_k: bool = False
    expected_self_rank: int = -1
    result_count: int = 0
    search_latency_ms: float = 0.0


@dataclass
class AggregateSearchMetrics:
    """Aggregate search-quality and latency metrics."""
    query_count: int = 0
    successful_query_count: int = 0
    failed_query_count: int = 0
    zero_result_query_count: int = 0
    top1_match_count: int = 0
    top1_match_rate: float = 0.0
    topK_hit_count: int = 0
    topK_hit_rate: float = 0.0
    average_expected_rank: float = -1.0
    min_search_latency_ms: float = 0.0
    avg_search_latency_ms: float = 0.0
    p50_search_latency_ms: float = 0.0
    p95_search_latency_ms: float = 0.0
    p99_search_latency_ms: float = 0.0
    max_search_latency_ms: float = 0.0

    def to_dict(self) -> dict:
        return {k: round(v, 4) if isinstance(v, float) else v
                for k, v in self.__dict__.items()}


@dataclass
class NoisyAggregateSearchMetrics:
    noisy_query_count: int = 0
    noisy_top1_match_rate: float = 0.0
    noisy_topK_hit_rate: float = 0.0
    noisy_average_expected_rank: float = -1.0
    noisy_avg_search_latency_ms: float = 0.0
    noisy_p95_search_latency_ms: float = 0.0
    noisy_zero_result_query_count: int = 0

    def to_dict(self) -> dict:
        return {k: round(v, 4) if isinstance(v, float) else v
                for k, v in self.__dict__.items()}


@dataclass
class GroupedAggregateSearchMetrics:
    grouped_query_count: int = 0
    same_group_top1_rate: float = 0.0
    avg_same_group_ratio_topK: float = 0.0
    self_topK_hit_rate: float = 0.0
    grouped_avg_search_latency_ms: float = 0.0
    grouped_p95_search_latency_ms: float = 0.0
    grouped_zero_result_query_count: int = 0

    def to_dict(self) -> dict:
        return {k: round(v, 4) if isinstance(v, float) else v
                for k, v in self.__dict__.items()}


@dataclass
class PerformanceMetrics:
    """Performance / throughput metrics (all in ms)."""
    collection_create_time_ms: float = 0.0
    vector_generation_time_ms: float = 0.0
    insert_time_ms: float = 0.0
    insert_vectors_per_second: float = 0.0
    flush_time_ms: float = 0.0
    load_time_ms: float = 0.0
    visibility_wait_time_ms: float = 0.0
    total_search_time_ms: float = 0.0
    estimated_search_qps: float = 0.0
    total_milvus_test_time_ms: float = 0.0
    total_test_duration_ms: float = 0.0

    def to_dict(self) -> dict:
        return {k: round(v, 2) if isinstance(v, float) else v
                for k, v in self.__dict__.items()}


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
    # Vector search config
    test_size: str = "small"
    vector_dim: int = DEFAULT_VECTOR_DIM
    vector_count: int = DEFAULT_VECTOR_COUNT
    query_count: int = DEFAULT_QUERY_COUNT
    search_top_k: int = DEFAULT_SEARCH_TOP_K
    vector_mode: str = DEFAULT_VECTOR_MODE
    vector_seed: int = DEFAULT_VECTOR_SEED
    enable_noisy_search: bool = False
    noise_level: float = DEFAULT_NOISE_LEVEL
    enable_grouped_search: bool = False
    group_count: int = DEFAULT_GROUP_COUNT
    group_names: list[str] = field(default_factory=lambda: ["A", "B", "C"])
    grouped_query_count: int = DEFAULT_GROUPED_QUERY_COUNT
    group_spread: float = DEFAULT_GROUP_SPREAD
    metric_type: str = ""
    inserted_count: int = 0
    expected_entity_count: int = 0
    actual_entity_count: int = 0
    inserted_ids_sample: list = field(default_factory=list)
    query_by_id_result: str = ""
    query_indices: list[int] = field(default_factory=list)
    search_quality_results: list[SearchQueryResult] = field(default_factory=list)
    aggregate_metrics: AggregateSearchMetrics = field(default_factory=AggregateSearchMetrics)
    noisy_search_results: list[NoisySearchQueryResult] = field(default_factory=list)
    noisy_aggregate_metrics: NoisyAggregateSearchMetrics = field(default_factory=NoisyAggregateSearchMetrics)
    grouped_search_results: list[GroupedSearchQueryResult] = field(default_factory=list)
    grouped_aggregate_metrics: GroupedAggregateSearchMetrics = field(default_factory=GroupedAggregateSearchMetrics)
    grouped_assignments_sample: list[dict[str, Any]] = field(default_factory=list)
    perf: PerformanceMetrics = field(default_factory=PerformanceMetrics)
    keep_on_failure: bool = False
    run_id: str = ""
    created_resources: list[dict[str, str]] = field(default_factory=list)
    cleanup_manifest: list[dict[str, str]] = field(default_factory=list)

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
            "run_id": self.run_id,
            "created_resources": self.created_resources,
            "cleanup_manifest": self.cleanup_manifest,
            "test_size": self.test_size,
            "vector_dim": self.vector_dim,
            "vector_count": self.vector_count,
            "query_count": self.query_count,
            "search_top_k": self.search_top_k,
            "resolved_preset_configuration": {
                "test_size": self.test_size,
                "vector_dim": self.vector_dim,
                "vector_count": self.vector_count,
                "query_count": self.query_count,
                "search_top_k": self.search_top_k,
                "source": "test_size_preset" if self.test_size in TEST_SIZE_PRESETS else "custom_cli_overrides",
            },
            "vector_mode": self.vector_mode,
            "vector_seed": self.vector_seed,
            "enable_noisy_search": self.enable_noisy_search,
            "noise_level": self.noise_level,
            "enable_grouped_search": self.enable_grouped_search,
            "group_count": self.group_count,
            "group_names": self.group_names,
            "grouped_query_count": self.grouped_query_count,
            "group_spread": self.group_spread,
            "metric_type": self.metric_type,
            "inserted_count": self.inserted_count,
            "expected_entity_count": self.expected_entity_count,
            "actual_entity_count": self.actual_entity_count,
            "inserted_ids_sample": self.inserted_ids_sample[:10],
            "query_by_id_result": self.query_by_id_result,
            "query_indices": self.query_indices,
            "aggregate_search_metrics": self.aggregate_metrics.to_dict(),
            "noisy_aggregate_search_metrics": self.noisy_aggregate_metrics.to_dict(),
            "grouped_aggregate_search_metrics": self.grouped_aggregate_metrics.to_dict(),
            "grouped_assignments_sample": self.grouped_assignments_sample[:30],
            "performance_metrics": self.perf.to_dict(),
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
                "Grouped/noisy checks validate synthetic vector consistency only",
                "Does not validate real semantic retrieval quality",
                "Does not validate MinIO upload/download path",
                "Does not validate application-level retrieval/memory flow",
            ],
        }


# ============================================================================
# Printing helpers
# ============================================================================
def _icon(status: str) -> str:
    return {"PASS": "[OK]", "FAIL": "[XX]", "SKIP": "[--]",
            "WARNING": "[!!]",
            "CLEANUP_OK": "[OK]", "CLEANUP_FAIL": "[!!]"}.get(status, "[??]")


def _step(step: StepResult) -> None:
    print(f"  {_icon(step.status)} {step.status:<8} | {step.name:<50} | {step.message}")


def _banner(text: str) -> None:
    print(f"\n{'=' * 70}\n  {text}\n{'=' * 70}")


# ============================================================================
# Argument parsing
# ============================================================================
def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description=TOOL_NAME,
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=DISCLAIMER,
    )
    p.add_argument("--env", required=True)
    p.add_argument("--region", required=True)
    p.add_argument("--kafka-namespace", default="kafka")
    p.add_argument("--milvus-namespace", default="milvus")
    p.add_argument("--milvus-service", default="milvus")
    p.add_argument("--output-dir", default="")
    p.add_argument("--run-simulated-flow", action="store_true")
    p.add_argument("--confirm", default="")
    p.add_argument("--allowed-envs", default=DEFAULT_ALLOWED_ENVS)
    p.add_argument("--cluster-name", default="")
    p.add_argument("--environment-type", default="")
    p.add_argument("--run-id", default="")
    # Vector parameters
    p.add_argument("--vector-dim", type=int, default=DEFAULT_VECTOR_DIM)
    p.add_argument("--vector-count", type=int, default=DEFAULT_VECTOR_COUNT)
    p.add_argument("--search-top-k", type=int, default=DEFAULT_SEARCH_TOP_K)
    p.add_argument("--query-count", type=int, default=0,
                   help="Number of search queries (0 = use preset default)")
    p.add_argument("--vector-mode", default=DEFAULT_VECTOR_MODE,
                   choices=["deterministic", "random"])
    p.add_argument("--test-size", default=None,
                   choices=["small", "medium", "large", "stress"])
    p.add_argument("--enable-noisy-search", action="store_true", default=False)
    p.add_argument("--noise-level", type=float, default=DEFAULT_NOISE_LEVEL)
    p.add_argument("--enable-grouped-search", action="store_true", default=False)
    p.add_argument("--group-count", type=int, default=DEFAULT_GROUP_COUNT)
    p.add_argument("--group-names", default=DEFAULT_GROUP_NAMES)
    p.add_argument("--grouped-query-count", type=int, default=DEFAULT_GROUPED_QUERY_COUNT)
    p.add_argument("--group-spread", type=float, default=DEFAULT_GROUP_SPREAD)
    p.add_argument("--keep-on-failure", action="store_true", default=False)
    p.add_argument("--allow-stress", action="store_true", default=False,
                   help="Required to use --test-size stress")
    return p.parse_args(argv)


def apply_test_size_preset(args: argparse.Namespace) -> None:
    """Apply --test-size preset. When set, overrides dim/count/topk/query_count."""
    if args.test_size is None:
        # If no preset, ensure query_count has a sane default
        if args.query_count <= 0:
            args.query_count = DEFAULT_QUERY_COUNT
        return
    preset = TEST_SIZE_PRESETS[args.test_size]
    args.vector_dim = preset["vector_dim"]
    args.vector_count = preset["vector_count"]
    args.search_top_k = preset["search_top_k"]
    # Only override query_count if user did not explicitly set it
    if args.query_count <= 0:
        args.query_count = preset["query_count"]


def metric_requires_normalization(metric_type: str | None) -> bool:
    mt = (metric_type or "").upper()
    return mt in {"COSINE", "IP"}


def parse_group_names(raw: str, group_count: int) -> list[str]:
    names = [x.strip() for x in (raw or "").split(",") if x.strip()]
    if not names:
        names = ["A", "B", "C"]
    # de-duplicate while preserving order
    unique: list[str] = []
    for name in names:
        if name not in unique:
            unique.append(name)
    names = unique
    while len(names) < max(1, group_count):
        names.append(f"G{len(names) + 1}")
    return names[:max(1, group_count)]


def generate_grouped_vectors(vector_dim: int,
                             vector_count: int,
                             seed: int,
                             group_names: list[str],
                             group_spread: float,
                             normalize: bool = True
                             ) -> tuple[list[list[float]], list[str]]:
    groups = group_names if group_names else ["A", "B", "C"]
    centroids: dict[str, list[float]] = {}
    centroid_seed = seed ^ 0x9E3779B9
    for group_name in groups:
        centroid_seed += 17
        centroids[group_name] = generate_vectors(
            vector_dim=vector_dim,
            vector_count=1,
            seed=centroid_seed,
            mode="deterministic",
            normalize=normalize,
        )[0]

    vectors: list[list[float]] = []
    assignments: list[str] = []
    state = seed ^ 0xA5A5A5A5
    for i in range(vector_count):
        group_name = groups[i % len(groups)]
        base = centroids[group_name]
        vec: list[float] = []
        for d in range(vector_dim):
            state, val = _lcg_next(state)
            jitter = (val * 2.0 - 1.0) * group_spread
            vec.append(base[d] + jitter)
        if normalize:
            norm = math.sqrt(sum(v * v for v in vec)) or 1e-10
            vec = [v / norm for v in vec]
        vectors.append(vec)
        assignments.append(group_name)
    return vectors, assignments


def make_noisy_vector(base_vector: list[float],
                      seed: int,
                      noise_level: float,
                      normalize: bool = True) -> list[float]:
    vec = list(base_vector)
    state = seed
    for i in range(len(vec)):
        state, val = _lcg_next(state)
        vec[i] += (val * 2.0 - 1.0) * noise_level
    if normalize:
        norm = math.sqrt(sum(v * v for v in vec)) or 1e-10
        vec = [v / norm for v in vec]
    return vec


# ============================================================================
# Safety gates
# ============================================================================
def check_safety_gates(args: argparse.Namespace) -> tuple[bool, str]:
    if not args.run_simulated_flow:
        return False, (
            "Dry-run mode: --run-simulated-flow not set. "
            "Pass --run-simulated-flow to execute the smoke test.")
    context_result = run_kubectl("config", "current-context")
    context = (context_result.stdout or "").strip()
    resolved_result = run_aws(
        "eks", "describe-cluster", "--name", args.cluster_name,
        "--region", args.region, "--query", "cluster.name", "--output", "text")
    account_result = run_aws(
        "sts", "get-caller-identity", "--query", "Account", "--output", "text")
    region_result = run_aws("configure", "get", "region")
    active_region = (
        (region_result.stdout or "").strip()
        or os.getenv("AWS_REGION", "").strip()
        or os.getenv("AWS_DEFAULT_REGION", "").strip())
    allowed, reasons = evaluate_mutation_identity(
        environment=args.env,
        environment_type=args.environment_type,
        requested_cluster=args.cluster_name,
        kubectl_context=context,
        resolved_eks_cluster=(resolved_result.stdout or "").strip(),
        aws_account=(account_result.stdout or "").strip(),
        requested_region=args.region,
        active_region=active_region,
        confirmation=args.confirm,
        allowlist=[
            item for item in args.allowed_envs.split(",") if item.strip()],
    )
    if not allowed:
        return False, "; ".join(reasons)
    try:
        uuid.UUID(args.run_id)
    except (ValueError, TypeError, AttributeError):
        return False, "--run-id must be an explicit UUID"
    # Stress safety gate
    if args.test_size == "stress" and not args.allow_stress:
        return False, (
            "Safety gate: test_size=stress resolves to 10,000 vectors and is blocked by default. "
            "Set --allow-stress to proceed.")
    if args.noise_level < 0:
        return False, "--noise-level must be >= 0"
    if args.group_count <= 0:
        return False, "--group-count must be >= 1"
    if args.grouped_query_count <= 0:
        return False, "--grouped-query-count must be >= 1"
    if args.group_spread < 0:
        return False, "--group-spread must be >= 0"
    if args.keep_on_failure:
        return False, "--keep-on-failure must remain false for devops11"
    return True, ""


# ============================================================================
# Unique resource names
# ============================================================================
def _make_ts_tag() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m%d%H%M%S")

def make_topic_name(run_id: str) -> str:
    return f"riai-test-em-kafka-{uuid.UUID(run_id).hex}"

def make_collection_name(run_id: str) -> str:
    return f"riai_test_em_milvus_{uuid.UUID(run_id).hex}"


def validate_resource_ownership(
    resource_type: str,
    resource_name: str,
    run_id: str,
    created_resources: list[dict[str, str]],
) -> bool:
    """Allow cleanup only for exact resources recorded by this run."""
    expected_prefix = {
        "kafka_topic": "riai-test-em-kafka-",
        "milvus_collection": "riai_test_em_milvus_",
    }.get(resource_type)
    if not expected_prefix or not resource_name.startswith(expected_prefix):
        return False
    expected_token = uuid.UUID(run_id).hex
    if expected_token not in resource_name:
        return False
    return {
        "type": resource_type,
        "name": resource_name,
        "run_id": run_id,
    } in created_resources


# ============================================================================
# Query index selection
# ============================================================================
def select_query_indices(vector_count: int, query_count: int) -> list[int]:
    """Select query_count evenly-spaced indices across [0, vector_count-1]."""
    if query_count <= 0 or vector_count <= 0:
        return []
    if query_count >= vector_count:
        return list(range(vector_count))
    if query_count == 1:
        return [0]
    step = (vector_count - 1) / (query_count - 1)
    indices = sorted(set(int(round(i * step)) for i in range(query_count)))
    return indices


# ============================================================================
# Deterministic vector generation
# ============================================================================
def _lcg_next(state: int) -> tuple[int, float]:
    state = (state * 1664525 + 1013904223) & 0xFFFFFFFF
    return state, (state & 0x7FFFFFFF) / 2147483648.0


def generate_vectors(vector_dim: int, vector_count: int,
                     seed: int, mode: str = "deterministic",
                     normalize: bool = False) -> list[list[float]]:
    """Generate reproducible float32-compatible vectors."""
    vectors: list[list[float]] = []
    if mode == "random":
        import random as _rng
        _rng.seed(seed)
        for _ in range(vector_count):
            vec = [_rng.uniform(-1.0, 1.0) for _ in range(vector_dim)]
            if normalize:
                norm = math.sqrt(sum(v * v for v in vec)) or 1e-10
                vec = [v / norm for v in vec]
            vectors.append(vec)
    else:
        state = seed
        for _ in range(vector_count):
            vec: list[float] = []
            for _ in range(vector_dim):
                state, val = _lcg_next(state)
                vec.append(val * 2.0 - 1.0)
            if normalize:
                norm = math.sqrt(sum(v * v for v in vec)) or 1e-10
                vec = [v / norm for v in vec]
            vectors.append(vec)
    return vectors


# ============================================================================
# KAFKA STEPS  (unchanged from v2.0.0)
# ============================================================================
def step_verify_cluster(report: SmokeTestReport) -> bool:
    name = "Verify cluster connectivity"
    ctx = run_kubectl("config", "current-context")
    report.kubectl_context = (ctx.stdout or "").strip()
    if ctx.returncode != 0:
        s = StepResult(name, FAIL, "kubectl context not configured")
        report.add_step(s); _step(s); return False
    ci = run_kubectl("cluster-info")
    if ci.returncode != 0:
        s = StepResult(name, FAIL, f"cluster-info failed: {(ci.stderr or '')[:100]}")
        report.add_step(s); _step(s); return False
    s = StepResult(name, PASS, f"context={report.kubectl_context}")
    report.add_step(s); _step(s); return True


def step_discover_kafka(report: SmokeTestReport, kafka_ns: str
                        ) -> tuple[str, str | None, str]:
    name = "Discover Kafka broker"
    broker, container = discover_kafka_broker(kafka_ns)
    if not broker:
        s = StepResult(name, FAIL, f"No broker in '{kafka_ns}'")
        report.add_step(s); _step(s); return "", None, ""
    kafka_bin = discover_kafka_bin(kafka_ns, broker, container)
    s = StepResult(name, PASS, f"broker={broker}  bin={kafka_bin}")
    report.add_step(s); _step(s); return broker, container, kafka_bin


def step_kafka_create_topic(report: SmokeTestReport, kafka_ns: str,
                            broker: str, container: str | None,
                            kafka_bin: str, topic: str) -> bool:
    name = "Create temp Kafka topic"
    topics_before = {
        line.strip() for line in list_kafka_topics(
            kafka_ns, broker, container, kafka_bin, KAFKA_BOOTSTRAP
        ).splitlines()
    }
    if topic in topics_before:
        s = StepResult(
            name, FAIL,
            f"Refusing ownership of pre-existing topic: {topic}")
        report.add_step(s); _step(s); return False
    cmd = (f"{kafka_bin}/kafka-topics.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
           f"--create --topic {topic} --partitions 1 --replication-factor 1 "
           f"--config retention.ms={KAFKA_TOPIC_RETENTION_MS} 2>&1")
    r = kubectl_exec(kafka_ns, broker, cmd, container=container, timeout=30)
    if "already exists" in ((r.stdout or "") + (r.stderr or "")).lower():
        s = StepResult(
            name, FAIL,
            f"Refusing ownership of pre-existing topic: {topic}")
        report.add_step(s); _step(s); return False
    if r.returncode != 0:
        topics_after = {
            line.strip() for line in list_kafka_topics(
                kafka_ns, broker, container, kafka_bin, KAFKA_BOOTSTRAP
            ).splitlines()
        }
        if topic in topics_after:
            s = StepResult(
                name, PASS,
                f"topic={topic}; create response ambiguous but topic observed")
            report.add_step(s); _step(s); return True
        s = StepResult(name, FAIL, f"Failed: {topic}", (r.stdout or "")+(r.stderr or ""))
        report.add_step(s); _step(s); return False
    s = StepResult(name, PASS, f"topic={topic}")
    report.add_step(s); _step(s); return True


def step_kafka_wait_topic_ready(report: SmokeTestReport, kafka_ns: str,
                                broker: str, container: str | None,
                                kafka_bin: str, topic: str) -> tuple[bool, str]:
    name = "Wait for Kafka topic readiness"
    desc_cmd = (f"{kafka_bin}/kafka-topics.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
                f"--describe --topic {topic}")
    last_out = ""
    for attempt in range(1, KAFKA_READY_MAX_RETRIES + 1):
        r = kubectl_exec(kafka_ns, broker, desc_cmd, container=container, timeout=30)
        out = (r.stdout or "") + ("\n" + r.stderr if r.stderr else "")
        last_out = out.strip()
        if r.returncode == 0:
            ok = ("Partition: 0" in out or "PartitionCount:1" in out)
            ok = ok and "Leader: -1" not in out and "Leader:" in out
            if ok:
                s = StepResult(name, PASS, f"ready attempt {attempt}")
                report.add_step(s); _step(s); return True, last_out
        if attempt < KAFKA_READY_MAX_RETRIES:
            time.sleep(KAFKA_READY_RETRY_DELAY)
    s = StepResult(name, FAIL, f"Not ready after {KAFKA_READY_MAX_RETRIES}", last_out[:500])
    report.add_step(s); _step(s); return False, last_out


def _kafka_end_offset(kafka_ns: str, broker: str, container: str | None,
                      kafka_bin: str, topic: str) -> tuple[int | None, str]:
    for cmd in [
        f"{kafka_bin}/kafka-get-offsets.sh --bootstrap-server {KAFKA_BOOTSTRAP} --topic {topic}",
        (f"{kafka_bin}/kafka-run-class.sh kafka.tools.GetOffsetShell "
         f"--broker-list {KAFKA_BOOTSTRAP} --topic {topic} --time -1"),
    ]:
        r = kubectl_exec(kafka_ns, broker, cmd, container=container, timeout=30)
        raw = ((r.stdout or "") + ("\n" + r.stderr if r.stderr else "")).strip()
        if r.returncode != 0 or not raw:
            continue
        total, parsed = 0, False
        for ln in raw.splitlines():
            parts = ln.strip().split(":")
            if len(parts) >= 3:
                try:
                    total += int(parts[-1]); parsed = True
                except ValueError:
                    pass
        if parsed:
            return total, raw
    return None, "offset command unavailable"


def step_kafka_wait_offsets(report: SmokeTestReport, kafka_ns: str,
                            broker: str, container: str | None,
                            kafka_bin: str, topic: str,
                            baseline: int | None) -> tuple[bool, int | None, str]:
    name = "Wait for Kafka topic data"
    last_raw = ""
    for attempt in range(1, KAFKA_OFFSET_MAX_RETRIES + 1):
        end, raw = _kafka_end_offset(kafka_ns, broker, container, kafka_bin, topic)
        last_raw = raw
        if end is not None:
            if (baseline is None and end > 0) or (baseline is not None and end > baseline):
                s = StepResult(name, PASS, f"offset={end} attempt {attempt}")
                report.add_step(s); _step(s); return True, end, raw
        if attempt < KAFKA_OFFSET_MAX_RETRIES:
            time.sleep(KAFKA_OFFSET_RETRY_DELAY)
    s = StepResult(name, FAIL, "No new offsets", f"baseline={baseline}; raw={last_raw[:500]}")
    report.add_step(s); _step(s); return False, None, last_raw


def step_kafka_produce(report: SmokeTestReport, kafka_ns: str,
                       broker: str, container: str | None,
                       kafka_bin: str, topic: str,
                       message: dict) -> tuple[bool, str, str, str]:
    name = "Produce message to Kafka"
    msg = json.dumps(message, separators=(",", ":")).replace("'", "'\\''")
    cmd = (f"printf '%s\\n' '{msg}' | {kafka_bin}/kafka-console-producer.sh "
           f"--bootstrap-server {KAFKA_BOOTSTRAP} --topic {topic} "
           f"--producer-property acks=all")
    r = kubectl_exec(kafka_ns, broker, cmd, container=container, timeout=30)
    so, se = (r.stdout or "").strip(), (r.stderr or "").strip()
    if r.returncode != 0:
        s = StepResult(name, FAIL, "Produce failed", f"stdout={so[:500]}; stderr={se[:500]}")
        report.add_step(s); _step(s); return False, cmd, so, se
    s = StepResult(name, PASS, f"Produced to {topic}")
    report.add_step(s); _step(s); return True, cmd, so, se


def step_kafka_consume(report: SmokeTestReport, kafka_ns: str,
                       broker: str, container: str | None,
                       kafka_bin: str, topic: str, expected_id: str,
                       diagnostics: dict[str, str],
                       start_offset: int = 0) -> tuple[bool, str]:
    name = "Consume message from Kafka"
    cmd1 = (f"{kafka_bin}/kafka-console-consumer.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
            f"--topic {topic} --partition 0 --offset {start_offset} "
            f"--max-messages {KAFKA_CONSUME_MAX_MESSAGES} --timeout-ms {CONSUMER_TIMEOUT_MS}")
    cmd2 = (f"{kafka_bin}/kafka-console-consumer.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
            f"--topic {topic} --from-beginning "
            f"--max-messages {KAFKA_CONSUME_MAX_MESSAGES} --timeout-ms {CONSUMER_TIMEOUT_MS}")
    last_so = ""
    for attempt in range(1, KAFKA_CONSUME_MAX_RETRIES + 1):
        r = kubectl_exec(kafka_ns, broker, cmd1, container=container, timeout=CONSUMER_EXEC_TIMEOUT)
        if r.returncode != 0:
            r = kubectl_exec(kafka_ns, broker, cmd2, container=container, timeout=CONSUMER_EXEC_TIMEOUT)
        last_so = r.stdout or ""
        for ln in last_so.splitlines():
            if expected_id in ln:
                s = StepResult(name, PASS, f"Found test_id attempt {attempt}")
                report.add_step(s); _step(s); return True, ln.strip()
        if attempt < KAFKA_CONSUME_MAX_RETRIES:
            print(f"    [consume] attempt {attempt}/{KAFKA_CONSUME_MAX_RETRIES}, retrying...")
            time.sleep(KAFKA_CONSUME_RETRY_DELAY)
    s = StepResult(name, FAIL, f"test_id not found after {KAFKA_CONSUME_MAX_RETRIES}",
                   f"stdout={last_so[:500]}")
    report.add_step(s); _step(s); return False, ""


def step_kafka_delete_topic(kafka_ns: str, broker: str,
                            container: str | None, kafka_bin: str,
                            topic: str) -> bool:
    cmd = (f"{kafka_bin}/kafka-topics.sh --bootstrap-server {KAFKA_BOOTSTRAP} "
           f"--delete --topic {topic} 2>&1")
    r = kubectl_exec(kafka_ns, broker, cmd, container=container, timeout=30)
    accepted = r.returncode == 0 or "does not exist" in (r.stdout or "").lower()
    if not accepted:
        return False
    for _ in range(10):
        topics = list_kafka_topics(
            kafka_ns, broker, container, kafka_bin, KAFKA_BOOTSTRAP)
        if topic not in {line.strip() for line in topics.splitlines()}:
            return True
        time.sleep(1)
    return False


# ============================================================================
# MILVUS STEPS
# ============================================================================
def _check_pymilvus() -> bool:
    try:
        import pymilvus; return True  # noqa: F401, E702
    except ImportError:
        return False


def step_milvus_portforward_start(ns: str, svc: str) -> subprocess.Popen | None:
    try:
        proc = subprocess.Popen(
            ["kubectl", "-n", ns, "port-forward", f"svc/{svc}",
             f"{MILVUS_LOCAL_PORT}:{MILVUS_PORT}"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        time.sleep(PORTFORWARD_STARTUP_WAIT)
        return None if proc.poll() is not None else proc
    except (OSError, FileNotFoundError):
        return None


def step_milvus_portforward_stop(proc: subprocess.Popen | None) -> None:
    if proc is None:
        return
    try:
        proc.terminate(); proc.wait(timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        try:
            proc.kill()
        except OSError:
            pass


def step_milvus_connect(report: SmokeTestReport) -> "MilvusClient | None":
    name = "Connect to Milvus"
    if not _check_pymilvus():
        s = StepResult(name, FAIL, "pymilvus not installed")
        report.add_step(s); _step(s); return None
    from pymilvus import MilvusClient
    uri = f"http://127.0.0.1:{MILVUS_LOCAL_PORT}"
    try:
        client = MilvusClient(uri=uri, timeout=15)
        dbs = client.list_databases()
        s = StepResult(name, PASS, f"databases={dbs}")
        report.add_step(s); _step(s); return client
    except Exception as exc:
        s = StepResult(name, FAIL, f"{type(exc).__name__}: {str(exc)[:150]}")
        report.add_step(s); _step(s); return None


def step_milvus_create_collection(report: SmokeTestReport, client: "MilvusClient",
                                  collection: str, dim: int) -> bool:
    name = "Create temp Milvus collection"
    t0 = time.monotonic()
    try:
        if client.has_collection(collection):
            raise ValueError(
                f"Refusing ownership of pre-existing collection: {collection}")
        from pymilvus import CollectionSchema, FieldSchema, DataType
        schema = CollectionSchema(fields=[
            FieldSchema("id", DataType.INT64, is_primary=True, auto_id=False),
            FieldSchema("vector", DataType.FLOAT_VECTOR, dim=dim),
            FieldSchema("test_id", DataType.VARCHAR, max_length=256),
            FieldSchema("record_index", DataType.INT64),
            FieldSchema("group_name", DataType.VARCHAR, max_length=64),
            FieldSchema("marker", DataType.VARCHAR, max_length=256),
        ], description="Simulated smoke test collection")
        client.create_collection(collection_name=collection, schema=schema)
        ms = (time.monotonic() - t0) * 1000
        report.perf.collection_create_time_ms = ms
        s = StepResult(name, PASS, f"dim={dim} time={ms:.0f}ms")
        report.add_step(s); _step(s); return True
    except Exception as exc:
        try:
            if (not str(exc).startswith("Refusing ownership")
                    and client.has_collection(collection)):
                ms = (time.monotonic() - t0) * 1000
                report.perf.collection_create_time_ms = ms
                s = StepResult(
                    name, PASS,
                    f"collection={collection}; create response ambiguous but "
                    "collection observed")
                report.add_step(s); _step(s); return True
        except Exception:
            pass
        report.perf.collection_create_time_ms = (time.monotonic() - t0) * 1000
        s = StepResult(name, FAIL, f"{type(exc).__name__}: {str(exc)[:200]}")
        report.add_step(s); _step(s); return False


def _milvus_row_count(client: "MilvusClient", coll: str) -> int | None:
    try:
        st = client.get_collection_stats(coll)
        if isinstance(st, dict):
            v = st.get("row_count", st.get("rowCount"))
            return int(v) if v is not None else None
    except Exception:
        pass
    try:
        desc = client.describe_collection(collection_name=coll)
        if isinstance(desc, dict):
            for k in ("num_entities", "numEntities", "row_count", "rowCount"):
                if k in desc and desc[k] is not None:
                    return int(desc[k])
    except Exception:
        pass
    return None


def _milvus_count_by_test_id(client: "MilvusClient", coll: str,
                             test_id: str, expected: int) -> int | None:
    limit = max(expected, 200)
    filt = f'test_id == "{test_id}"'
    query_attempts = [
        {
            "collection_name": coll,
            "filter": filt,
            "output_fields": ["id"],
            "limit": limit,
        },
        {
            "collection_name": coll,
            "expr": filt,
            "output_fields": ["id"],
            "limit": limit,
        },
    ]
    for kwargs in query_attempts:
        try:
            rows = client.query(**kwargs)
            if isinstance(rows, list):
                return len(rows)
        except Exception:
            continue
    return None


def _milvus_index_metric_type(client: "MilvusClient", coll: str) -> str | None:
    try:
        names = client.list_indexes(coll)
        if not names:
            return None
        try:
            desc = client.describe_index(coll, names[0])
        except TypeError:
            desc = client.describe_index(collection_name=coll, index_name=names[0])
        if isinstance(desc, dict):
            p = desc.get("params", desc.get("index_param", {}))
            if isinstance(p, dict) and p.get("metric_type"):
                return str(p["metric_type"])
            for k in ("metric_type", "metricType"):
                if k in desc and desc[k]:
                    return str(desc[k])
    except Exception:
        pass
    return None


def step_milvus_insert_vectors(report: SmokeTestReport, client: "MilvusClient",
                               collection: str, vectors: list[list[float]],
                               test_id: str,
                               group_assignments: list[str] | None = None
                               ) -> tuple[bool, list[int]]:
    name = "Insert vectors into Milvus"
    n = len(vectors)
    t0 = time.monotonic()
    try:
        data = [{"id": i, "vector": vectors[i], "test_id": test_id,
                 "record_index": i,
                 "group_name": (group_assignments[i]
                                 if group_assignments and i < len(group_assignments)
                                 else ""),
                 "marker": f"smoke_test_record_{i}"}
                for i in range(n)]
        bs = 500
        ids: list[int] = []
        for start in range(0, n, bs):
            res = client.insert(collection_name=collection, data=data[start:start+bs])
            ids.extend(res.get("ids", []) if isinstance(res, dict)
                       else list(range(start, start + min(bs, n - start))))
        ms = (time.monotonic() - t0) * 1000
        report.perf.insert_time_ms = ms
        report.perf.insert_vectors_per_second = (n / (ms / 1000)) if ms > 0 else 0
        if len(ids) != n:
            s = StepResult(name, FAIL, f"count mismatch {len(ids)}/{n}")
            report.add_step(s); _step(s); return False, ids
        report.inserted_count = n
        report.expected_entity_count = n
        report.inserted_ids_sample = ids[:10]
        s = StepResult(name, PASS,
                       f"{n} records  {ms:.0f}ms  "
                       f"{report.perf.insert_vectors_per_second:.0f} vec/s")
        report.add_step(s); _step(s); return True, ids
    except Exception as exc:
        report.perf.insert_time_ms = (time.monotonic() - t0) * 1000
        s = StepResult(name, FAIL, f"{type(exc).__name__}: {str(exc)[:200]}")
        report.add_step(s); _step(s); return False, []


def step_milvus_flush_load_wait(report: SmokeTestReport, client: "MilvusClient",
                                collection: str, expected: int,
                                test_id: str) -> bool:
    name = "Flush / load / wait visibility"
    # Flush
    t0 = time.monotonic()
    try:
        flush_fn = getattr(client, "flush", None)
        if callable(flush_fn):
            try:
                flush_fn(collection_name=collection)
            except TypeError:
                flush_fn(collection)
    except Exception as exc:
        report.perf.flush_time_ms = (time.monotonic() - t0) * 1000
        s = StepResult(name, FAIL, f"Flush: {exc}")
        report.add_step(s); _step(s); return False
    report.perf.flush_time_ms = (time.monotonic() - t0) * 1000
    # Index
    try:
        try:
            existing_indexes = client.list_indexes(collection)
        except TypeError:
            existing_indexes = client.list_indexes(collection_name=collection)
        if not existing_indexes:
            index_created = False
            index_errors: list[str] = []

            # Newer MilvusClient API variant
            try:
                prep = getattr(client, "prepare_index_params", None)
                if callable(prep):
                    params = prep()
                    params.add_index(field_name="vector", metric_type="COSINE",
                                     index_type="FLAT")
                    client.create_index(collection_name=collection, index_params=params)
                    index_created = True
            except Exception as exc:
                index_errors.append(f"new-api: {type(exc).__name__}: {str(exc)[:120]}")

            # Legacy API variant
            if not index_created:
                try:
                    client.create_index(
                        collection_name=collection,
                        field_name="vector",
                        index_params={
                            "index_type": "FLAT",
                            "metric_type": "COSINE",
                            "params": {}
                        },
                    )
                    index_created = True
                except Exception as exc:
                    index_errors.append(f"legacy-api: {type(exc).__name__}: {str(exc)[:120]}")

            if not index_created:
                s = StepResult(name, FAIL, f"Index creation failed: {' | '.join(index_errors)}")
                report.add_step(s); _step(s); return False

            # Verify index is now visible
            try:
                existing_indexes = client.list_indexes(collection)
            except TypeError:
                existing_indexes = client.list_indexes(collection_name=collection)
            if not existing_indexes:
                s = StepResult(name, FAIL, "Index creation returned success but no index found")
                report.add_step(s); _step(s); return False
    except Exception as exc:
        s = StepResult(name, FAIL, f"Index check/create: {exc}")
        report.add_step(s); _step(s); return False
    # Load
    t0 = time.monotonic()
    try:
        load_collection_fn = getattr(client, "load_collection", None)
        load_fn = getattr(client, "load", None)
        if callable(load_collection_fn):
            try:
                load_collection_fn(collection_name=collection)
            except TypeError:
                load_collection_fn(collection)
        elif callable(load_fn):
            try:
                load_fn(collection_name=collection)
            except TypeError:
                load_fn(collection)
    except Exception as exc:
        report.perf.load_time_ms = (time.monotonic() - t0) * 1000
        s = StepResult(name, FAIL, f"Load: {exc}")
        report.add_step(s); _step(s); return False
    report.perf.load_time_ms = (time.monotonic() - t0) * 1000
    # Wait
    t0 = time.monotonic()
    actual: int | None = None
    for _ in range(MILVUS_ENTITY_WAIT_MAX_RETRIES):
        actual = _milvus_row_count(client, collection)
        if actual is None or actual < expected:
            scoped_count = _milvus_count_by_test_id(client, collection, test_id, expected)
            if scoped_count is not None:
                actual = scoped_count
        if actual is not None and actual >= expected:
            break
        time.sleep(MILVUS_ENTITY_WAIT_RETRY_DELAY)
    report.perf.visibility_wait_time_ms = (time.monotonic() - t0) * 1000
    report.actual_entity_count = actual if actual is not None else 0
    if actual is None or actual < expected:
        s = StepResult(name, FAIL,
                       f"Visibility failed: expected {expected}, got {actual}")
        report.add_step(s); _step(s); return False
    s = StepResult(name, PASS,
                   f"entities={actual}/{expected} "
                   f"flush={report.perf.flush_time_ms:.0f}ms "
                   f"load={report.perf.load_time_ms:.0f}ms "
                   f"wait={report.perf.visibility_wait_time_ms:.0f}ms")
    report.add_step(s); _step(s); return True


def step_milvus_query_check(report: SmokeTestReport, client: "MilvusClient",
                            collection: str, check_id: int,
                            test_id: str) -> bool:
    name = "Query-by-id / metadata check"
    pk_found = meta_found = False
    try:
        rows = client.query(collection_name=collection,
                            filter=f"id == {check_id}",
                            output_fields=["id","test_id","record_index","marker"],
                            limit=1)
        pk_found = len(rows) > 0
    except Exception as exc:
        s = StepResult(name, FAIL, f"Query error: {exc}")
        report.add_step(s); _step(s)
        report.query_by_id_result = "error"; return False
    try:
        rows2 = client.query(collection_name=collection,
                             filter=f'test_id == "{test_id}" and record_index == {check_id}',
                             output_fields=["id"], limit=1)
        meta_found = len(rows2) > 0
    except Exception:
        pass
    if not pk_found:
        s = StepResult(name, FAIL, "PK not found")
        report.add_step(s); _step(s)
        report.query_by_id_result = "pk_not_found"; return False
    report.query_by_id_result = f"pk={pk_found} meta={meta_found}"
    s = StepResult(name, PASS, f"pk={pk_found} meta={meta_found}")
    report.add_step(s); _step(s); return True


def _single_vector_search(client: "MilvusClient", collection: str,
                          query_vector: list[float], expected_id: int,
                          top_k: int) -> SearchQueryResult:
    """Run one vector search, return structured result."""
    res = SearchQueryResult(query_record_index=expected_id,
                            expected_id=expected_id,
                            expected_metadata=f"smoke_test_record_{expected_id}")
    mt = _milvus_index_metric_type(client, collection)
    t0 = time.monotonic()
    try:
        kw: dict = {"collection_name": collection, "data": [query_vector],
                     "limit": top_k,
                     "output_fields": ["id","test_id","record_index","marker"],
                     "consistency_level": "Strong", "anns_field": "vector"}
        if mt:
            kw["search_params"] = {"metric_type": mt}
        try:
            results = client.search(**kw)
        except TypeError:
            kw.pop("consistency_level", None)
            results = client.search(**kw)
        ms = (time.monotonic() - t0) * 1000
        res.search_latency_ms = ms
        if results and results[0]:
            hits = results[0]
            res.result_count = len(hits)
            res.top_k_ids = [h.get("id", h.get("entity",{}).get("id")) for h in hits]
            res.top_k_scores = [h.get("distance", 0.0) for h in hits]
            res.top1_id = res.top_k_ids[0] if res.top_k_ids else None
            res.top1_score = res.top_k_scores[0] if res.top_k_scores else 0.0
            res.top1_match = (res.top1_id == expected_id)
            if expected_id in res.top_k_ids:
                res.expected_found_in_top_k = True
                res.expected_rank = res.top_k_ids.index(expected_id)
    except Exception as exc:
        res.search_latency_ms = (time.monotonic() - t0) * 1000
        print(f"    [search] error idx={expected_id}: {type(exc).__name__}: {str(exc)[:120]}")
    return res


def _compute_aggregate_metrics(results: list[SearchQueryResult]) -> AggregateSearchMetrics:
    """Compute aggregate search-quality / latency metrics."""
    m = AggregateSearchMetrics()
    m.query_count = len(results)
    if not results:
        return m
    m.successful_query_count = sum(1 for r in results if r.result_count > 0)
    m.failed_query_count = sum(1 for r in results if r.result_count == 0 and r.search_latency_ms > 0)
    m.zero_result_query_count = sum(1 for r in results if r.result_count == 0)
    m.top1_match_count = sum(1 for r in results if r.top1_match)
    m.topK_hit_count = sum(1 for r in results if r.expected_found_in_top_k)
    n = m.query_count
    m.top1_match_rate = m.top1_match_count / n if n else 0
    m.topK_hit_rate = m.topK_hit_count / n if n else 0
    ranks = [r.expected_rank for r in results if r.expected_rank >= 0]
    m.average_expected_rank = (sum(ranks) / len(ranks)) if ranks else -1.0
    latencies = sorted(r.search_latency_ms for r in results)
    if latencies:
        m.min_search_latency_ms = latencies[0]
        m.max_search_latency_ms = latencies[-1]
        m.avg_search_latency_ms = sum(latencies) / len(latencies)
        m.p50_search_latency_ms = _percentile(latencies, 50)
        m.p95_search_latency_ms = _percentile(latencies, 95)
        m.p99_search_latency_ms = _percentile(latencies, 99)
    return m


def step_milvus_search_quality(report: SmokeTestReport, client: "MilvusClient",
                               collection: str, vectors: list[list[float]],
                               top_k: int,
                               query_indices: list[int]) -> bool:
    """Run search quality check over evenly-spaced query vectors."""
    name = "Vector search quality check"
    all_results: list[SearchQueryResult] = []
    t_search_total = time.monotonic()

    for idx in query_indices:
        qr = _single_vector_search(client, collection, vectors[idx], idx, top_k)
        all_results.append(qr)
        # Print progress for every query (compact for large sets)
        if len(query_indices) <= 20 or idx == query_indices[0] or idx == query_indices[-1]:
            print(f"    [quality] idx={idx}: results={qr.result_count} "
                  f"top1_match={qr.top1_match} topk_hit={qr.expected_found_in_top_k} "
                  f"latency={qr.search_latency_ms:.1f}ms")

    total_search_ms = (time.monotonic() - t_search_total) * 1000
    report.perf.total_search_time_ms = total_search_ms
    report.perf.estimated_search_qps = (
        len(query_indices) / (total_search_ms / 1000)
        if total_search_ms > 0 else 0)

    report.search_quality_results = all_results
    report.query_indices = query_indices
    agg = _compute_aggregate_metrics(all_results)
    report.aggregate_metrics = agg
    report.metric_type = _milvus_index_metric_type(client, collection) or "COSINE"

    # Classification
    qc = agg.query_count
    if agg.zero_result_query_count > 0 or agg.topK_hit_rate < 1.0:
        s = StepResult(name, FAIL,
                       f"topK_hit_rate={agg.topK_hit_rate:.1%} "
                       f"zero_results={agg.zero_result_query_count}/{qc} "
                       f"top1_match_rate={agg.top1_match_rate:.1%}",
                       f"queries={qc} top_k={top_k}")
        report.add_step(s); _step(s); return False

    if agg.top1_match_rate < 0.9:
        s = StepResult(name, WARNING,
                       f"topK_hit_rate=100% but top1_match_rate={agg.top1_match_rate:.1%} "
                       f"avg_rank={agg.average_expected_rank:.1f} "
                       f"p95_latency={agg.p95_search_latency_ms:.1f}ms",
                       f"queries={qc}")
        report.add_step(s); _step(s)
        if report.overall_status == PASS:
            report.overall_status = WARNING
            report.overall_reason = s.message
        return True

    s = StepResult(name, PASS,
                   f"{qc} queries: top1={agg.top1_match_rate:.0%} "
                   f"topK={agg.topK_hit_rate:.0%} "
                   f"avg_lat={agg.avg_search_latency_ms:.1f}ms "
                   f"p95={agg.p95_search_latency_ms:.1f}ms "
                   f"qps={report.perf.estimated_search_qps:.1f}")
    report.add_step(s); _step(s); return True


def step_milvus_noisy_search_quality(report: SmokeTestReport,
                                     client: "MilvusClient",
                                     collection: str,
                                     vectors: list[list[float]],
                                     top_k: int,
                                     query_indices: list[int],
                                     noise_level: float) -> bool:
    name = "Noisy vector search quality check"
    metric_type = report.metric_type or "COSINE"
    normalize = metric_requires_normalization(metric_type)
    results: list[NoisySearchQueryResult] = []
    for idx in query_indices:
        noisy_query = make_noisy_vector(
            base_vector=vectors[idx],
            seed=DEFAULT_VECTOR_SEED + idx * 97 + 11,
            noise_level=noise_level,
            normalize=normalize,
        )
        exact_res = _single_vector_search(client, collection, noisy_query, idx, top_k)
        results.append(NoisySearchQueryResult(
            query_record_index=idx,
            expected_primary_key=idx,
            top1_id=exact_res.top1_id,
            top1_score=exact_res.top1_score,
            expected_found_in_top_k=exact_res.expected_found_in_top_k,
            expected_rank=exact_res.expected_rank,
            top1_match=exact_res.top1_match,
            result_count=exact_res.result_count,
            search_latency_ms=exact_res.search_latency_ms,
            noise_level=noise_level,
        ))

    report.noisy_search_results = results
    m = NoisyAggregateSearchMetrics()
    m.noisy_query_count = len(results)
    if results:
        m.noisy_top1_match_rate = sum(1 for r in results if r.top1_match) / len(results)
        m.noisy_topK_hit_rate = sum(1 for r in results if r.expected_found_in_top_k) / len(results)
        ranks = [r.expected_rank for r in results if r.expected_rank >= 0]
        m.noisy_average_expected_rank = (sum(ranks) / len(ranks)) if ranks else -1.0
        lats = sorted(r.search_latency_ms for r in results)
        m.noisy_avg_search_latency_ms = sum(lats) / len(lats)
        m.noisy_p95_search_latency_ms = _percentile(lats, 95)
        m.noisy_zero_result_query_count = sum(1 for r in results if r.result_count == 0)
    report.noisy_aggregate_metrics = m

    if m.noisy_zero_result_query_count > 0:
        s = StepResult(
            name,
            FAIL,
            f"zero_results={m.noisy_zero_result_query_count}/{m.noisy_query_count} "
            f"topK_hit_rate={m.noisy_topK_hit_rate:.1%}",
            "Synthetic noisy search only; not real EM retrieval quality.",
        )
        report.add_step(s); _step(s); return False

    if m.noisy_topK_hit_rate < NOISY_WARNING_TOPK_HIT_RATE:
        s = StepResult(
            name,
            FAIL,
            f"noisy_topK_hit_rate={m.noisy_topK_hit_rate:.1%} "
            f"(<{NOISY_WARNING_TOPK_HIT_RATE:.0%})",
            "Thresholds are synthetic quality signals, not semantic EM quality.",
        )
        report.add_step(s); _step(s); return False

    if m.noisy_topK_hit_rate < NOISY_PASS_TOPK_HIT_RATE:
        s = StepResult(
            name,
            WARNING,
            f"noisy_topK_hit_rate={m.noisy_topK_hit_rate:.1%} "
            f"avg_lat={m.noisy_avg_search_latency_ms:.1f}ms "
            f"p95={m.noisy_p95_search_latency_ms:.1f}ms",
            "Synthetic noisy search only; not real EM retrieval quality.",
        )
        report.add_step(s); _step(s)
        if report.overall_status == PASS:
            report.overall_status = WARNING
            report.overall_reason = s.message
        return True

    s = StepResult(
        name,
        PASS,
        f"{m.noisy_query_count} noisy queries: top1={m.noisy_top1_match_rate:.0%} "
        f"topK={m.noisy_topK_hit_rate:.0%} avg_lat={m.noisy_avg_search_latency_ms:.1f}ms "
        f"p95={m.noisy_p95_search_latency_ms:.1f}ms",
    )
    report.add_step(s); _step(s); return True


def step_milvus_grouped_search_consistency(report: SmokeTestReport,
                                           client: "MilvusClient",
                                           collection: str,
                                           vectors: list[list[float]],
                                           top_k: int,
                                           grouped_query_count: int,
                                           group_by_index: dict[int, str]) -> bool:
    name = "Grouped synthetic vector consistency check"
    query_indices = select_query_indices(len(vectors), grouped_query_count)
    results: list[GroupedSearchQueryResult] = []

    for idx in query_indices:
        query_group = group_by_index.get(idx, "")
        qr = _single_vector_search(client, collection, vectors[idx], idx, top_k)
        top1_group = group_by_index.get(qr.top1_id, "") if qr.top1_id is not None else ""
        same_group_count = sum(1 for hid in qr.top_k_ids if group_by_index.get(hid, "") == query_group)
        ratio = (same_group_count / len(qr.top_k_ids)) if qr.top_k_ids else 0.0
        results.append(GroupedSearchQueryResult(
            query_record_index=idx,
            query_group=query_group,
            top1_id=qr.top1_id,
            top1_group=top1_group,
            same_group_top1=(top1_group == query_group and top1_group != ""),
            same_group_count_in_top_k=same_group_count,
            same_group_ratio_in_top_k=ratio,
            expected_self_found_in_top_k=qr.expected_found_in_top_k,
            expected_self_rank=qr.expected_rank,
            result_count=qr.result_count,
            search_latency_ms=qr.search_latency_ms,
        ))

    report.grouped_search_results = results
    m = GroupedAggregateSearchMetrics()
    m.grouped_query_count = len(results)
    if results:
        m.same_group_top1_rate = sum(1 for r in results if r.same_group_top1) / len(results)
        m.avg_same_group_ratio_topK = (
            sum(r.same_group_ratio_in_top_k for r in results) / len(results)
        )
        m.self_topK_hit_rate = sum(1 for r in results if r.expected_self_found_in_top_k) / len(results)
        lats = sorted(r.search_latency_ms for r in results)
        m.grouped_avg_search_latency_ms = sum(lats) / len(lats)
        m.grouped_p95_search_latency_ms = _percentile(lats, 95)
        m.grouped_zero_result_query_count = sum(1 for r in results if r.result_count == 0)
    report.grouped_aggregate_metrics = m

    if m.grouped_zero_result_query_count > 0:
        s = StepResult(
            name,
            FAIL,
            f"zero_results={m.grouped_zero_result_query_count}/{m.grouped_query_count}",
            "This is grouped synthetic vector consistency, not real semantic retrieval quality.",
        )
        report.add_step(s); _step(s); return False

    if (m.same_group_top1_rate >= GROUPED_PASS_TOP1_RATE and
            m.avg_same_group_ratio_topK >= GROUPED_PASS_RATIO_TOPK):
        s = StepResult(
            name,
            PASS,
            f"queries={m.grouped_query_count} same_group_top1={m.same_group_top1_rate:.0%} "
            f"ratio_topK={m.avg_same_group_ratio_topK:.0%} "
            f"self_topK={m.self_topK_hit_rate:.0%}",
        )
        report.add_step(s); _step(s); return True

    if (m.same_group_top1_rate >= GROUPED_WARNING_TOP1_RATE or
            m.avg_same_group_ratio_topK >= GROUPED_WARNING_RATIO_TOPK):
        s = StepResult(
            name,
            WARNING,
            f"same_group_top1={m.same_group_top1_rate:.1%} "
            f"ratio_topK={m.avg_same_group_ratio_topK:.1%} "
            f"self_topK={m.self_topK_hit_rate:.1%}",
            "Synthetic consistency warning; not a real EM semantic quality signal.",
        )
        report.add_step(s); _step(s)
        if report.overall_status == PASS:
            report.overall_status = WARNING
            report.overall_reason = s.message
        return True

    s = StepResult(
        name,
        FAIL,
        f"same_group_top1={m.same_group_top1_rate:.1%} "
        f"ratio_topK={m.avg_same_group_ratio_topK:.1%} "
        f"self_topK={m.self_topK_hit_rate:.1%}",
        "This is grouped synthetic vector consistency, not real semantic retrieval quality.",
    )
    report.add_step(s); _step(s); return False


def step_milvus_drop_collection(client: "MilvusClient", coll: str) -> bool:
    try:
        if client.has_collection(coll):
            client.drop_collection(coll)
        for _ in range(10):
            if not client.has_collection(coll):
                return True
            time.sleep(1)
        return False
    except Exception:
        return False


# ============================================================================
# Report generation
# ============================================================================
def generate_summary_md(report: SmokeTestReport) -> str:
    ln = [f"# {TOOL_NAME} -- Report", "",
          f"> **{DISCLAIMER}**", "",
          "## Environment", "",
          "| Field | Value |", "|-------|-------|"]
    for k, v in [("Environment", report.environment), ("Region", report.region),
                 ("Timestamp", report.timestamp), ("kubectl context", report.kubectl_context),
                 ("Kafka namespace", report.kafka_namespace),
                 ("Milvus namespace", report.milvus_namespace),
                 ("Test topic", report.test_topic), ("Test collection", report.test_collection),
                 ("Overall status", f"**{report.overall_status}**"),
                 ("Cleanup", report.cleanup_status)]:
        ln.append(f"| {k} | `{v}` |")
    if report.overall_reason:
        ln.append(f"| Failure reason | {report.overall_reason} |")
    ln += ["", "## Resolved preset configuration", "",
           "| Parameter | Value |", "|-----------|-------|"]
    a = report.aggregate_metrics
    p = report.perf
    for k, v in [("test_size", report.test_size), ("vector_dim", report.vector_dim),
                 ("vector_count", report.vector_count), ("query_count", report.query_count),
                 ("search_top_k", report.search_top_k),
                 ("source", "derived from test_size preset")]:
        ln.append(f"| {k} | {v} |")
    ln += ["", "## Vector search options and results", "",
           "| Parameter | Value |", "|-----------|-------|"]
    for k, v in [("vector_mode", report.vector_mode),
                 ("enable_noisy_search", report.enable_noisy_search),
                 ("noise_level", report.noise_level),
                 ("enable_grouped_search", report.enable_grouped_search),
                 ("group_count", report.group_count),
                 ("group_names", ",".join(report.group_names)),
                 ("grouped_query_count", report.grouped_query_count),
                 ("group_spread", report.group_spread),
                 ("seed", report.vector_seed), ("metric_type", report.metric_type or "auto"),
                 ("inserted_count", report.inserted_count),
                 ("actual_entity_count", report.actual_entity_count),
                 ("top1_match_rate", f"{a.top1_match_rate:.1%}"),
                 ("topK_hit_rate", f"{a.topK_hit_rate:.1%}"),
                 ("avg_search_latency_ms", f"{a.avg_search_latency_ms:.1f}"),
                 ("p95_search_latency_ms", f"{a.p95_search_latency_ms:.1f}"),
                 ("insert_vectors_per_second", f"{p.insert_vectors_per_second:.0f}")]:
        ln.append(f"| {k} | {v} |")
    ln += ["", "## Performance Timings", "",
           "| Operation | Duration |", "|-----------|----------|"]
    for k, v in [("Collection create", p.collection_create_time_ms),
                 ("Vector generation", p.vector_generation_time_ms),
                 ("Insert", p.insert_time_ms),
                 ("Flush", p.flush_time_ms), ("Load", p.load_time_ms),
                 ("Visibility wait", p.visibility_wait_time_ms),
                 ("Total search", p.total_search_time_ms),
                 ("**Total Milvus**", p.total_milvus_test_time_ms),
                 ("**Total test**", p.total_test_duration_ms)]:
        ln.append(f"| {k} | {v:.0f}ms |")

    ln += ["", "## A. Exact self-search", "",
           "| Metric | Value |", "|--------|-------|"]
    for k, v in [
        ("top1_match_rate", f"{a.top1_match_rate:.1%}"),
        ("topK_hit_rate", f"{a.topK_hit_rate:.1%}"),
        ("avg_latency_ms", f"{a.avg_search_latency_ms:.1f}"),
        ("p95_latency_ms", f"{a.p95_search_latency_ms:.1f}"),
    ]:
        ln.append(f"| {k} | {v} |")

    if report.enable_noisy_search:
        n = report.noisy_aggregate_metrics
        ln += ["", "## B. Noisy search", "",
               "| Metric | Value |", "|--------|-------|"]
        for k, v in [
            ("noise_level", report.noise_level),
            ("noisy_top1_match_rate", f"{n.noisy_top1_match_rate:.1%}"),
            ("noisy_topK_hit_rate", f"{n.noisy_topK_hit_rate:.1%}"),
            ("noisy_avg_latency_ms", f"{n.noisy_avg_search_latency_ms:.1f}"),
            ("noisy_p95_latency_ms", f"{n.noisy_p95_search_latency_ms:.1f}"),
        ]:
            ln.append(f"| {k} | {v} |")

    if report.enable_grouped_search:
        g = report.grouped_aggregate_metrics
        ln += ["", "## C. Grouped search", "",
               "| Metric | Value |", "|--------|-------|"]
        for k, v in [
            ("group_count", report.group_count),
            ("group_names", ",".join(report.group_names)),
            ("grouped_query_count", g.grouped_query_count),
            ("same_group_top1_rate", f"{g.same_group_top1_rate:.1%}"),
            ("avg_same_group_ratio_topK", f"{g.avg_same_group_ratio_topK:.1%}"),
            ("self_topK_hit_rate", f"{g.self_topK_hit_rate:.1%}"),
            ("grouped_avg_latency_ms", f"{g.grouped_avg_search_latency_ms:.1f}"),
            ("grouped_p95_latency_ms", f"{g.grouped_p95_search_latency_ms:.1f}"),
        ]:
            ln.append(f"| {k} | {v} |")

    ln += ["", "## D. Overall", "",
           "| Metric | Value |", "|--------|-------|",
           f"| overall_status | **{report.overall_status}** |",
           f"| cleanup_status | {report.cleanup_status} |",
           f"| total_test_duration_ms | {p.total_test_duration_ms:.0f} |",
           f"| disclaimer | {DISCLAIMER} |"]
    # Search quality table (first 20 rows)
    if report.search_quality_results:
        ln += ["", "## Search Quality Results (sample)", "",
               "| Idx | Top-1 Match | Top-K Hit | Rank | Score | Latency |",
               "|-----|-------------|-----------|------|-------|---------|"]
        for r in report.search_quality_results[:20]:
            ln.append(f"| {r.query_record_index} | "
                      f"{'Y' if r.top1_match else 'N'} | "
                      f"{'Y' if r.expected_found_in_top_k else 'N'} | "
                      f"{r.expected_rank} | {r.top1_score:.6f} | "
                      f"{r.search_latency_ms:.1f}ms |")
        if len(report.search_quality_results) > 20:
            ln.append(f"| ... | ({len(report.search_quality_results)-20} more in artifact) | | | | |")
    # Steps
    ln += ["", "## Steps", "", "| # | Step | Status | Message |",
           "|---|------|--------|---------|"]
    for i, s in enumerate(report.steps, 1):
        ln.append(f"| {i} | {s.name} | **{s.status}** | {s.message} |")
    ln += ["", "## Limitations", "",
           "This test validates **simulated infrastructure readiness only**:", "",
           "- Does NOT validate real Enterprise Memory API",
           "- Does NOT validate real EM ingestion contract or Kafka topics",
           "- Does NOT validate real embedding generation or EM write path",
           "- Does NOT validate MinIO upload/download or application retrieval",
           "", f"---\n\n*Generated by {TOOL_NAME} v{TOOL_VERSION}*"]
    return "\n".join(ln)


def generate_step_summary_snippet(report: SmokeTestReport) -> str:
    a = report.aggregate_metrics
    n = report.noisy_aggregate_metrics
    g = report.grouped_aggregate_metrics
    p = report.perf
    ln = ["| Field | Value |", "|-------|-------|"]
    for k, v in [("section", "Resolved preset configuration"),
                 ("resolved_test_size", report.test_size),
                 ("resolved_vector_dim", report.vector_dim),
                 ("resolved_vector_count", report.vector_count),
                 ("resolved_query_count", report.query_count),
                 ("resolved_search_top_k", report.search_top_k),
                 ("resolved_source", "derived from test_size preset" if report.test_size in TEST_SIZE_PRESETS else "custom_cli_overrides"),
                 ("top1_match_rate", f"{a.top1_match_rate:.1%}"),
                 ("topK_hit_rate", f"{a.topK_hit_rate:.1%}"),
                 ("avg_latency_ms", f"{a.avg_search_latency_ms:.1f}"),
                 ("p95_latency_ms", f"{a.p95_search_latency_ms:.1f}"),
                 ("noisy_enabled", report.enable_noisy_search),
                 ("noisy_topK_hit_rate", f"{n.noisy_topK_hit_rate:.1%}"),
                 ("grouped_enabled", report.enable_grouped_search),
                 ("same_group_top1_rate", f"{g.same_group_top1_rate:.1%}"),
                 ("avg_same_group_ratio_topK", f"{g.avg_same_group_ratio_topK:.1%}"),
                 ("insert_vec_per_s", f"{p.insert_vectors_per_second:.0f}"),
                 ("status", f"**{report.overall_status}**"),
                 ("cleanup", report.cleanup_status)]:
        ln.append(f"| {k} | {v} |")
    return "\n".join(ln)


# ============================================================================
# Main orchestrator
# ============================================================================
def run_smoke_test(args: argparse.Namespace) -> int:
    test_t0 = time.monotonic()
    apply_test_size_preset(args)

    ts = _make_ts_tag()
    try:
        uuid.UUID(args.run_id)
        valid_run_id = True
    except (ValueError, TypeError, AttributeError):
        valid_run_id = False
    report = SmokeTestReport(
        environment=args.env, region=args.region, timestamp=ts,
        kafka_namespace=args.kafka_namespace,
        milvus_namespace=args.milvus_namespace,
        milvus_service=args.milvus_service,
        test_topic=make_topic_name(args.run_id) if valid_run_id else "",
        test_collection=make_collection_name(args.run_id) if valid_run_id else "",
        test_size=args.test_size or "custom",
        vector_dim=args.vector_dim, vector_count=args.vector_count,
        query_count=args.query_count, search_top_k=args.search_top_k,
        vector_mode=args.vector_mode, vector_seed=DEFAULT_VECTOR_SEED,
        enable_noisy_search=args.enable_noisy_search,
        noise_level=args.noise_level,
        enable_grouped_search=args.enable_grouped_search,
        group_count=max(1, args.group_count),
        group_names=parse_group_names(args.group_names, max(1, args.group_count)),
        grouped_query_count=max(1, args.grouped_query_count),
        group_spread=max(0.0, args.group_spread),
        keep_on_failure=args.keep_on_failure,
        run_id=args.run_id,
    )
    output_dir = Path(args.output_dir) if args.output_dir else Path(
        f"reports/em_kafka_milvus_validation/{args.env}/{ts}/simulated-kafka-milvus")

    _banner(TOOL_NAME)
    for k, v in [("Version", TOOL_VERSION), ("Disclaimer", DISCLAIMER),
                 ("Environment", args.env), ("Region", args.region),
                 ("Kafka NS", args.kafka_namespace),
                 ("Milvus NS", args.milvus_namespace),
                 ("Test topic", report.test_topic),
                 ("Test coll", report.test_collection),
                 ("Test size", args.test_size or "custom"),
                 ("Vector dim", args.vector_dim),
                 ("Vector count", args.vector_count),
                 ("Query count", args.query_count),
                 ("Search top-k", args.search_top_k),
                 ("Vector mode", args.vector_mode),
                 ("Noisy search", args.enable_noisy_search),
                 ("Noise level", args.noise_level),
                 ("Grouped search", args.enable_grouped_search),
                 ("Group count", args.group_count),
                 ("Group names", args.group_names),
                 ("Grouped queries", args.grouped_query_count),
                 ("Group spread", args.group_spread),
                 ("Keep on fail", args.keep_on_failure),
                 ("Output", output_dir)]:
        print(f"  {k + ':':<16}{v}")
    print()

    ok, reason = check_safety_gates(args)
    if not ok:
        print(f"\n  [GATE] {reason}")
        s = StepResult("Safety gates", FAIL, reason)
        report.add_step(s); _step(s)
        report.overall_status = FAIL; report.overall_reason = reason
        report.cleanup_status = "N/A (dry-run)"
        _write_reports(report, output_dir)
        return 2
    s = StepResult("Safety gates", PASS, f"env={args.env}")
    report.add_step(s); _step(s)

    # Generate vectors
    vgen_t0 = time.monotonic()
    group_assignments: list[str] = []
    if args.enable_grouped_search:
        group_names = parse_group_names(args.group_names, max(1, args.group_count))
        vectors, group_assignments = generate_grouped_vectors(
            vector_dim=args.vector_dim,
            vector_count=args.vector_count,
            seed=DEFAULT_VECTOR_SEED,
            group_names=group_names,
            group_spread=max(0.0, args.group_spread),
            normalize=True,
        )
        report.grouped_assignments_sample = [
            {"record_index": i, "group_name": g}
            for i, g in enumerate(group_assignments[:100])
        ]
    else:
        vectors = generate_vectors(args.vector_dim, args.vector_count,
                                   DEFAULT_VECTOR_SEED, args.vector_mode)
    report.perf.vector_generation_time_ms = (time.monotonic() - vgen_t0) * 1000

    # Select query indices
    query_indices = select_query_indices(args.vector_count, args.query_count)
    report.query_indices = query_indices

    topic_created = collection_created = False
    milvus_client: Any = None
    pf_proc: subprocess.Popen | None = None
    kafka_broker = ""
    kafka_container: str | None = None
    kafka_bin = ""
    kafka_diag: dict[str, str] = {}
    test_id = f"smoke-{ts}-{uuid.uuid4().hex[:8]}"
    test_message = {"test_id": test_id, "tool": TOOL_NAME,
                    "environment": args.env, "timestamp": ts,
                    "purpose": "infrastructure-smoke-test",
                    "disclaimer": "NOT a real EM ingestion event"}

    milvus_t0 = 0.0

    try:
        # Phase 1: Cluster
        _banner("Phase 1: Cluster Verification")
        if not step_verify_cluster(report):
            return 2

        # Phase 2: Kafka
        _banner("Phase 2: Kafka Smoke Test")
        kafka_broker, kafka_container, kafka_bin = step_discover_kafka(
            report, args.kafka_namespace)
        if not kafka_broker:
            return 2
        if not step_kafka_create_topic(report, args.kafka_namespace, kafka_broker,
                                       kafka_container, kafka_bin, report.test_topic):
            return 2
        topic_created = True
        report.created_resources.append({
            "type": "kafka_topic",
            "name": report.test_topic,
            "run_id": args.run_id,
        })
        ok_t, desc = step_kafka_wait_topic_ready(report, args.kafka_namespace,
                                                  kafka_broker, kafka_container,
                                                  kafka_bin, report.test_topic)
        kafka_diag["topic_describe"] = desc
        if not ok_t:
            return 2
        off_before, off_raw = _kafka_end_offset(args.kafka_namespace, kafka_broker,
                                                 kafka_container, kafka_bin, report.test_topic)
        kafka_diag["offset_before"] = off_raw
        prod_ok, pcmd, pso, pse = step_kafka_produce(
            report, args.kafka_namespace, kafka_broker, kafka_container,
            kafka_bin, report.test_topic, test_message)
        kafka_diag.update(producer_cmd=pcmd, producer_stdout=pso, producer_stderr=pse)
        if not prod_ok:
            return 2
        ok_o, _, oraw = step_kafka_wait_offsets(report, args.kafka_namespace,
                                                 kafka_broker, kafka_container,
                                                 kafka_bin, report.test_topic, off_before)
        kafka_diag["offset_after"] = oraw
        if not ok_o:
            return 2
        cons_ok, consumed = step_kafka_consume(report, args.kafka_namespace,
                                               kafka_broker, kafka_container,
                                               kafka_bin, report.test_topic,
                                               test_id, kafka_diag,
                                               start_offset=off_before or 0)
        if not cons_ok:
            return 2

        # Phase 3: Milvus
        _banner(f"Phase 3: Milvus ({args.vector_count} vec, dim={args.vector_dim}, "
                f"{args.query_count} queries)")
        milvus_t0 = time.monotonic()
        pf_proc = step_milvus_portforward_start(args.milvus_namespace, args.milvus_service)
        if pf_proc is None:
            s = StepResult("Start Milvus port-forward", FAIL, "failed")
            report.add_step(s); _step(s); return 2
        s = StepResult("Start Milvus port-forward", PASS,
                       f"svc/{args.milvus_service}")
        report.add_step(s); _step(s)
        milvus_client = step_milvus_connect(report)
        if milvus_client is None:
            return 2
        if not step_milvus_create_collection(report, milvus_client,
                                              report.test_collection, args.vector_dim):
            return 2
        collection_created = True
        report.created_resources.append({
            "type": "milvus_collection",
            "name": report.test_collection,
            "run_id": args.run_id,
        })
        ins_ok, ins_ids = step_milvus_insert_vectors(
            report, milvus_client, report.test_collection, vectors, test_id,
            group_assignments=group_assignments if group_assignments else None)
        if not ins_ok:
            return 2
        if not step_milvus_flush_load_wait(report, milvus_client,
                            report.test_collection, args.vector_count,
                            test_id):
            return 2
        if not step_milvus_query_check(report, milvus_client,
                                        report.test_collection, 0, test_id):
            return 2
        if not step_milvus_search_quality(report, milvus_client,
                                           report.test_collection, vectors,
                                           args.search_top_k, query_indices):
            return 2
        if args.enable_noisy_search:
            if not step_milvus_noisy_search_quality(
                    report, milvus_client, report.test_collection,
                    vectors, args.search_top_k, query_indices,
                    max(0.0, args.noise_level)):
                return 2
        if args.enable_grouped_search:
            group_by_index = {i: g for i, g in enumerate(group_assignments)}
            if not step_milvus_grouped_search_consistency(
                    report, milvus_client, report.test_collection,
                    vectors, args.search_top_k,
                    max(1, args.grouped_query_count),
                    group_by_index):
                return 2
        report.perf.total_milvus_test_time_ms = (time.monotonic() - milvus_t0) * 1000

        # Phase 4: Combined
        _banner("Phase 4: Combined Flow Result")
        combo = StepResult("Simulated Kafka -> Milvus flow",
                           report.overall_status,
                           f"Kafka OK, Milvus insert({args.vector_count})+search OK  "
                           f"top1={report.aggregate_metrics.top1_match_rate:.0%} "
                           f"topK={report.aggregate_metrics.topK_hit_rate:.0%}")
        report.add_step(combo); _step(combo)

    finally:
        if milvus_t0 > 0 and report.perf.total_milvus_test_time_ms == 0:
            report.perf.total_milvus_test_time_ms = (time.monotonic() - milvus_t0) * 1000
        report.perf.total_test_duration_ms = (time.monotonic() - test_t0) * 1000

        _banner("Phase 5: Cleanup")
        cleanup_ok = True
        skip = report.keep_on_failure and report.overall_status == FAIL
        if skip:
            print(f"  [!!] --keep-on-failure: keeping {report.test_topic} "
                  f"and {report.test_collection}")
        else:
            if collection_created and milvus_client is not None:
                owned = validate_resource_ownership(
                    "milvus_collection", report.test_collection, args.run_id,
                    report.created_resources)
                removed = owned and step_milvus_drop_collection(
                    milvus_client, report.test_collection)
                report.cleanup_manifest.append({
                    "type": "milvus_collection",
                    "name": report.test_collection,
                    "run_id": args.run_id,
                    "ownership_validated": str(owned).lower(),
                    "absence_verified": str(removed).lower(),
                })
                if removed:
                    print(f"  [OK] Dropped {report.test_collection}")
                else:
                    print(f"  [!!] Failed to drop {report.test_collection}")
                    cleanup_ok = False
            if topic_created and kafka_broker:
                owned = validate_resource_ownership(
                    "kafka_topic", report.test_topic, args.run_id,
                    report.created_resources)
                removed = owned and step_kafka_delete_topic(
                    args.kafka_namespace, kafka_broker, kafka_container,
                    kafka_bin, report.test_topic)
                report.cleanup_manifest.append({
                    "type": "kafka_topic",
                    "name": report.test_topic,
                    "run_id": args.run_id,
                    "ownership_validated": str(owned).lower(),
                    "absence_verified": str(removed).lower(),
                })
                if removed:
                    print(f"  [OK] Deleted {report.test_topic}")
                else:
                    print(f"  [!!] Failed to delete {report.test_topic}")
                    cleanup_ok = False
        if milvus_client is not None:
            try:
                milvus_client.close()
            except Exception:
                pass
        step_milvus_portforward_stop(pf_proc)
        if pf_proc:
            print("  [OK] Stopped port-forward")
        report.cleanup_status = ("SKIPPED (--keep-on-failure)" if skip
                                  else CLEANUP_OK if cleanup_ok else CLEANUP_FAIL)
        if report.cleanup_status == CLEANUP_FAIL:
            report.overall_status = FAIL
            report.overall_reason = "Cleanup verification failed"
        _write_reports(report, output_dir)

    _banner("Final Result")
    a = report.aggregate_metrics
    print(f"  Status:  {report.overall_status}")
    print(f"  Cleanup: {report.cleanup_status}")
    print(f"  Vectors: {report.inserted_count}/{report.vector_count} "
          f"(dim={report.vector_dim})")
    print(f"  Queries: {a.query_count}  top1={a.top1_match_rate:.0%} "
          f"topK={a.topK_hit_rate:.0%}")
    if report.enable_noisy_search:
        n = report.noisy_aggregate_metrics
        print(f"  Noisy:   queries={n.noisy_query_count} top1={n.noisy_top1_match_rate:.0%} "
              f"topK={n.noisy_topK_hit_rate:.0%} p95={n.noisy_p95_search_latency_ms:.1f}ms")
    if report.enable_grouped_search:
        g = report.grouped_aggregate_metrics
        print(f"  Grouped: queries={g.grouped_query_count} same_top1={g.same_group_top1_rate:.0%} "
              f"same_ratio={g.avg_same_group_ratio_topK:.0%} self_topK={g.self_topK_hit_rate:.0%}")
    print(f"  Latency: avg={a.avg_search_latency_ms:.1f}ms "
          f"p95={a.p95_search_latency_ms:.1f}ms "
          f"p99={a.p99_search_latency_ms:.1f}ms")
    print(f"  Timing:  milvus={report.perf.total_milvus_test_time_ms:.0f}ms "
          f"total={report.perf.total_test_duration_ms:.0f}ms")
    print(f"\n  {DISCLAIMER}")

    if report.overall_status == FAIL:
        return 2
    if report.cleanup_status == CLEANUP_FAIL:
        return 2
    return 0


def _write_reports(report: SmokeTestReport, output_dir: Path) -> None:
    try:
        write_artifact(output_dir, "summary.md", generate_summary_md(report))
        write_artifact(output_dir, "summary.json",
                       json.dumps(report.to_dict(), indent=2))
        write_artifact(output_dir, "step_summary_snippet.md",
                       generate_step_summary_snippet(report))
        write_artifact(
            output_dir, "created-resource-manifest.json",
            json.dumps(report.created_resources, indent=2))
        write_artifact(
            output_dir, "cleanup-manifest.json",
            json.dumps({
                "status": report.cleanup_status,
                "resources": report.cleanup_manifest,
            }, indent=2))
        # Detailed search quality results
        write_artifact(output_dir, "milvus_search_quality_results.json",
                       json.dumps([{
                           "query_record_index": r.query_record_index,
                           "expected_id": r.expected_id,
                           "top1_id": r.top1_id,
                           "top1_score": r.top1_score,
                           "top1_match": r.top1_match,
                           "expected_found_in_top_k": r.expected_found_in_top_k,
                           "expected_rank": r.expected_rank,
                           "result_count": r.result_count,
                           "search_latency_ms": round(r.search_latency_ms, 4),
                           "top_k_ids": r.top_k_ids,
                           "top_k_scores": [round(s, 6) for s in r.top_k_scores],
                       } for r in report.search_quality_results], indent=2))
        write_artifact(output_dir, "milvus_noisy_search_results.json",
                       json.dumps({
                           "enabled": report.enable_noisy_search,
                           "noise_level": report.noise_level,
                           "thresholds": {
                               "pass_noisy_topK_hit_rate_gte": NOISY_PASS_TOPK_HIT_RATE,
                               "warning_noisy_topK_hit_rate_gte": NOISY_WARNING_TOPK_HIT_RATE,
                           },
                           "aggregate_metrics": report.noisy_aggregate_metrics.to_dict(),
                           "results": [{
                               "query_record_index": r.query_record_index,
                               "expected_primary_key": r.expected_primary_key,
                               "top1_id": r.top1_id,
                               "top1_score": round(r.top1_score, 6),
                               "expected_found_in_top_k": r.expected_found_in_top_k,
                               "expected_rank": r.expected_rank,
                               "top1_match": r.top1_match,
                               "result_count": r.result_count,
                               "search_latency_ms": round(r.search_latency_ms, 4),
                               "noise_level": r.noise_level,
                           } for r in report.noisy_search_results],
                       }, indent=2))
        write_artifact(output_dir, "milvus_grouped_search_results.json",
                       json.dumps({
                           "enabled": report.enable_grouped_search,
                           "group_count": report.group_count,
                           "group_names": report.group_names,
                           "grouped_query_count_requested": report.grouped_query_count,
                           "group_spread": report.group_spread,
                           "thresholds": {
                               "pass_same_group_top1_rate_gte": GROUPED_PASS_TOP1_RATE,
                               "pass_avg_same_group_ratio_topK_gte": GROUPED_PASS_RATIO_TOPK,
                               "warning_same_group_top1_rate_gte": GROUPED_WARNING_TOP1_RATE,
                               "warning_avg_same_group_ratio_topK_gte": GROUPED_WARNING_RATIO_TOPK,
                           },
                           "aggregate_metrics": report.grouped_aggregate_metrics.to_dict(),
                           "grouped_assignments_sample": report.grouped_assignments_sample,
                           "results": [{
                               "query_record_index": r.query_record_index,
                               "query_group": r.query_group,
                               "top1_id": r.top1_id,
                               "top1_group": r.top1_group,
                               "same_group_top1": r.same_group_top1,
                               "same_group_count_in_top_k": r.same_group_count_in_top_k,
                               "same_group_ratio_in_top_k": round(r.same_group_ratio_in_top_k, 6),
                               "expected_self_found_in_top_k": r.expected_self_found_in_top_k,
                               "expected_self_rank": r.expected_self_rank,
                               "result_count": r.result_count,
                               "search_latency_ms": round(r.search_latency_ms, 4),
                           } for r in report.grouped_search_results],
                       }, indent=2))
        # Performance metrics
        write_artifact(output_dir, "milvus_performance_metrics.json",
                       json.dumps({
                           "performance_metrics": report.perf.to_dict(),
                           "exact_search_metrics": report.aggregate_metrics.to_dict(),
                           "noisy_search_metrics": report.noisy_aggregate_metrics.to_dict(),
                           "grouped_search_metrics": report.grouped_aggregate_metrics.to_dict(),
                       }, indent=2))

        # ---------------------------------------------------------------
        # CSV + XLSX structured report
        # ---------------------------------------------------------------
        if _HAS_EXCEL_GENERATOR:
            try:
                report_dict = report.to_dict()
                # Enrich with per-query results for the Per-Query Results sheet
                report_dict["_per_query_results"] = [{
                    "query_record_index": r.query_record_index,
                    "expected_id": r.expected_id,
                    "top1_id": r.top1_id,
                    "top1_score": r.top1_score,
                    "top1_match": r.top1_match,
                    "expected_found_in_top_k": r.expected_found_in_top_k,
                    "expected_rank": r.expected_rank,
                    "result_count": r.result_count,
                    "search_latency_ms": round(r.search_latency_ms, 4),
                } for r in report.search_quality_results]

                csv_files = generate_csv_artifacts(report_dict, output_dir)
                print(f"  CSV artifacts: {csv_files}")

                xlsx_name = generate_xlsx_workbook(report_dict, output_dir)
                if xlsx_name:
                    print(f"  XLSX workbook: {xlsx_name}")
            except Exception as exc:
                print(f"  [!!] CSV/XLSX generation error: {exc}")
        else:
            print("  [!!] excel_report_generator not available — CSV/XLSX skipped")

        print(f"\n  Reports written to: {output_dir}")
    except Exception as exc:
        print(f"\n  [!!] Failed to write reports: {exc}")


def main() -> None:
    args = parse_args()
    sys.exit(run_smoke_test(args))


if __name__ == "__main__":
    main()
