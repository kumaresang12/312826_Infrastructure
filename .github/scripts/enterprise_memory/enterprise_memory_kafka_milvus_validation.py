#!/usr/bin/env python3
"""Enterprise Memory / Kafka / Milvus Standalone Validation

Comprehensive, environment-agnostic validation for the EM ingestion pipeline.

Read-only flow (default):
  A. Kubernetes / EKS — pods, services, endpoints, PVCs, PV→EBS, events, logs
  B. Enterprise Memory config — configmap/secret key presence (no values)
  C. Kafka — broker, topics, consumer groups, lag, DLQ
  D. Milvus runtime — collections, schemas, indexes, load state, entity counts
  E. Milvus Pulsar — topics, DML topics, per-topic stats
  F. AWS S3 — bucket settings, CloudWatch metrics
  G. AWS EBS — PVC→PV→EBS mapping, snapshots
  H. AWS Backup — vaults, plans, protected resources
  I. Kubernetes backup — VolumeSnapshot CRDs, Velero

Internal integration flow (disabled by default):
  Requires --run-internal-flow, --allow-cleanup-pending, explicit
  confirmation, and the exact devops11 sandbox identity gate.
  Invokes the deployed Enterprise Memory business functions inside its app
  pod, then validates Kafka processing, Milvus persistence, and retrieval.
  External API authentication is explicitly NOT tested and is reported as a
  blocker. Run-owned resources are recorded for deferred cleanup.

STRICTLY READ-ONLY unless --run-internal-flow is passed.

Reuse of existing repository tooling:
  - utilities/utility.py            → mask_sensitive_data()
  - utilities/validation_helpers.py → run_kubectl, run_aws, kubectl_exec,
      discover_kafka_broker, discover_kafka_bin, list_kafka_topics,
      describe_kafka_topic, list_kafka_consumer_groups,
      describe_kafka_consumer_group, parse_consumer_lag,
      generate_milvus_inspect_script, run_milvus_inspect_in_pod,
      milvus_count_in_pod, milvus_search_in_pod,
      get_pods, get_containers, get_logs,
      sanitize_filename, search_log_lines, write_artifact

Usage (read-only):
    python enterprise_memory_kafka_milvus_validation.py \\
        --env devops18 --region us-east-1

Usage (write flow — sandbox only):
    python enterprise_memory_kafka_milvus_validation.py \\
        --env devops11 --region us-east-1 \\
        --run-internal-flow --allow-cleanup-pending \\
        --confirm "I_UNDERSTAND_DEVOPS11_ENTERPRISE_MEMORY_TEST_CREATES_DATA" \\
        --test-tenant emtenant1 --test-context sop --test-language en

Safety:
    - No kubectl apply/delete/patch/edit/scale/rollout restart
    - No Kafka topic create/delete or offset reset
    - No Milvus direct create/drop/insert/flush/load/release
    - No terraform/helm mutations. No secret values printed.
"""

from __future__ import annotations

import argparse
import base64
import importlib
import json
import os
import re
import sys
import textwrap
import time
import uuid
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Final
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

# ---------------------------------------------------------------------------
# sys.path — allow imports from sibling packages (utilities/)
# ---------------------------------------------------------------------------
_SCRIPT_DIR = Path(__file__).resolve().parent
_SCRIPTS_ROOT = _SCRIPT_DIR.parent          # .github/scripts
sys.path.insert(0, str(_SCRIPTS_ROOT))

# --- Reuse: mask_sensitive_data from utilities/utility.py -----------------
from utilities.utility import mask_sensitive_data       # noqa: E402  # pylint: disable=wrong-import-position

# --- Reuse: shared validation helpers from utilities/validation_helpers.py -
from utilities.validation_helpers import (              # noqa: E402  # pylint: disable=wrong-import-position
    run_kubectl,
    run_aws,
    kubectl_exec,
    get_pods,
    get_containers,
    get_logs,
    discover_kafka_broker,
    discover_kafka_bin,
    list_kafka_topics,
    describe_kafka_topic,
    parse_kafka_topic_description,
    get_kafka_topic_offsets,
    list_kafka_consumer_groups,
    describe_kafka_consumer_group,
    parse_consumer_lag,
    parse_consumer_group_description,
    run_milvus_inspect_in_pod,
    milvus_count_in_pod,
    milvus_search_in_pod,
    sanitize_filename,
    search_log_lines,
    write_artifact,
)

# ============================================================================
# Constants
# ============================================================================
TOOL_NAME: Final[str] = "EM/Kafka/Milvus Validation"
TOOL_VERSION: Final[str] = "4.1.0"

# --- Status codes ---
OK:             Final[str] = "OK"
WARNING:        Final[str] = "WARNING"
CRITICAL:       Final[str] = "CRITICAL"
NOT_CHECKED:    Final[str] = "NOT_CHECKED"
NOT_APPLICABLE: Final[str] = "NOT_APPLICABLE"

DEFAULT_LOG_TAIL: Final[int] = 200

EM_SEARCH_PATTERNS: Final[list[str]] = [
    "milvus", "insert", "flush", "collection", "get_flush_state",
    "collection not found", "Failed to store embeddings",
    "kafka", "consumer", "offset", "rebalance", "retry", "dlq",
    "max_poll_interval", "poll timeout", "session timeout",
    "timeout", "failed", "error", "exception",
    "BM25", "bm25_function", "missing BM25 function mapping",
]
MILVUS_SEARCH_PATTERNS: Final[list[str]] = [
    "flush", "GetFlushState", "segment", "seal", "growing",
    "compact", "compaction", "tSafe", "channel",
    "pulsar", "etcd", "minio",
    "timeout", "deadline", "unavailable",
    "failed", "error", "panic", "oom", "memory", "killed",
]
MILVUS_METRICS_KEYWORDS: Final[list[str]] = [
    "flush", "segment", "sealed", "growing", "compaction",
    "index", "load", "memory", "querynode", "datanode", "mixcoord",
]
EM_CONFIG_KEYS: Final[list[str]] = [
    "MILVUS_URL", "MILVUS_HOST", "MILVUS_DB", "MILVUS_URI",
    "KAFKA_BOOTSTRAP_SERVERS", "KAFKA_BROKERS",
    "KAFKA_TOPIC", "INGESTION_TOPIC", "DOCUMENT_INGESTION",
    "DLQ_TOPIC", "DEAD_LETTER",
    "TENANT", "CLASSIFICATION", "LANGUAGE",
    "PURGE", "TTL",
]

# --- Write-flow constants ---
WRITE_TEST_PREFIX: Final[str] = "riai-test/devops11/enterprise-memory"
WRITE_CONFIRM_PHRASE: Final[str] = (
    "I_UNDERSTAND_DEVOPS11_ENTERPRISE_MEMORY_TEST_CREATES_DATA"
)
WRITE_MAX_WAIT: Final[int] = 300
WRITE_POLL_INTERVAL: Final[int] = 5
MUTATION_ENVIRONMENT: Final[str] = "devops11"
MUTATION_ENVIRONMENT_TYPE: Final[str] = "sandbox"
MUTATION_CLUSTER: Final[str] = "devops11-riai-eks"
MUTATION_AWS_ACCOUNT: Final[str] = "787673060237"
MUTATION_AWS_REGION: Final[str] = "us-east-1"

# --- Discovered Enterprise Memory API contract -----------------------------
# Confirmed from the Enterprise Memory RIAI-698 tests and deployed devops11
# configuration. These values are intentionally internal implementation
# details rather than workflow inputs.
E2E_API_BASE_URL: Final[str] = (
    "https://devops11.riai-le.accenture.com/riai/enterprise-memory"
)
E2E_PROJECT_INIT_PATH: Final[str] = "/v1/projects/init"
E2E_INGESTION_PATH: Final[str] = "/v1/ingestions"
E2E_STATUS_PATH: Final[str] = "/v1/ingestions/{ingestion_id}"
E2E_RETRIEVAL_PATH: Final[str] = "/v1/retrieval"
E2E_TEST_TENANT: Final[str] = "emtenant1"
E2E_TEST_CONTEXT: Final[str] = "sop"
E2E_TEST_LANGUAGE: Final[str] = "en"
E2E_TEST_EMBEDDING_MODEL: Final[str] = (
    "azure-openai-text-embedding-3-large"
)
E2E_AUTH_TOKEN_ENV: Final[str] = "ENTERPRISE_MEMORY_E2E_AUTH_TOKEN"
E2E_AUTH_DIAGNOSTIC_ENV: Final[str] = (
    "ENTERPRISE_MEMORY_E2E_AUTH_DIAGNOSTIC"
)
E2E_REQUIRED_AUDIENCE: Final[str] = "enterprise-memory-backend-core"
INTERNAL_RESULT_PREFIX: Final[str] = "__EM_INTERNAL_RESULT__="

# ============================================================================
# Data classes
# ============================================================================
@dataclass
class Finding:
    section: str
    severity: str
    message: str
    details: str = ""


@dataclass
class ValidationReport:
    environment: str
    region: str
    timestamp: str
    cluster_name: str = ""
    kubectl_context: str = ""
    namespaces: dict[str, str] = field(default_factory=dict)
    overall_status: str = OK
    overall_reason: str = ""
    findings: list[Finding] = field(default_factory=list)
    raw_files: dict[str, str] = field(default_factory=dict)
    metrics: dict[str, object] = field(default_factory=dict)
    status_summary: dict[str, str] = field(default_factory=dict)
    created_resources: list[dict[str, str]] = field(default_factory=list)
    cleanup_manifest: list[dict[str, str]] = field(default_factory=list)

    def add(self, section: str, severity: str, message: str,
            details: str = "") -> None:
        self.findings.append(Finding(section, severity, message, details))
        if severity == CRITICAL and self.overall_status != CRITICAL:
            self.overall_status = CRITICAL
            self.overall_reason = f"{section}: {message}"
        elif severity == WARNING and self.overall_status == OK:
            self.overall_status = WARNING
            self.overall_reason = f"{section}: {message}"
        prio = {OK: 0, NOT_APPLICABLE: 0, NOT_CHECKED: 1, WARNING: 2,
                CRITICAL: 3}
        cur = self.status_summary.get(section)
        if (
            cur is None
            or prio.get(severity, 0) > prio.get(cur, 0)
        ):
            self.status_summary[section] = severity

    def to_dict(self) -> dict:
        return {
            "tool": TOOL_NAME, "version": TOOL_VERSION,
            "environment": self.environment, "region": self.region,
            "timestamp": self.timestamp,
            "cluster_name": self.cluster_name,
            "kubectl_context": self.kubectl_context,
            "namespaces": self.namespaces,
            "overall_status": self.overall_status,
            "overall_reason": self.overall_reason,
            "status_summary": self.status_summary,
            "findings": [
                {"section": f.section, "severity": f.severity,
                 "message": f.message,
                 "details": f.details[:500] if f.details else ""}
                for f in self.findings
            ],
            "metrics": {
                k: (list(v) if isinstance(v, set) else v)
                for k, v in self.metrics.items()
            },
            "raw_files": sorted(self.raw_files.keys()),
            "created_resources": self.created_resources,
            "cleanup_manifest": self.cleanup_manifest,
        }


# ============================================================================
# Small local helpers (thin wrappers over shared helpers)
# ============================================================================

def _safe(text: str | None) -> str:
    """Mask sensitive data — delegates to utilities/utility.py."""
    return mask_sensitive_data(text) if text else ""


def _status(section: str, severity: str, msg: str) -> None:
    icon = {OK: "[ok]", WARNING: "[!!]", CRITICAL: "[XX]",
            NOT_CHECKED: "[--]", NOT_APPLICABLE: "[na]"}.get(severity, "[??]")
    print(f"  {icon} {severity:<14} | {section:<30} | {msg}")


def _w(output_dir: Path, filename: str, content: str) -> None:
    """Write artifact — delegates to validation_helpers.write_artifact."""
    write_artifact(output_dir, filename, content)


def evaluate_mutation_identity(
    *,
    environment: str,
    environment_type: str,
    requested_cluster: str,
    kubectl_context: str,
    resolved_eks_cluster: str,
    aws_account: str,
    requested_region: str,
    active_region: str,
    confirmation: str,
    allowlist: list[str],
) -> tuple[bool, list[str]]:
    """Pure fail-closed gate for every devops11 mutation entry point."""
    reasons: list[str] = []
    exact = {
        "environment": (environment, MUTATION_ENVIRONMENT),
        "environment type": (environment_type, MUTATION_ENVIRONMENT_TYPE),
        "requested cluster": (requested_cluster, MUTATION_CLUSTER),
        "resolved EKS cluster": (resolved_eks_cluster, MUTATION_CLUSTER),
        "AWS account": (aws_account, MUTATION_AWS_ACCOUNT),
        "requested region": (requested_region, MUTATION_AWS_REGION),
        "active AWS region": (active_region, MUTATION_AWS_REGION),
        "confirmation phrase": (confirmation, WRITE_CONFIRM_PHRASE),
    }
    for label, (actual, expected) in exact.items():
        if not actual or actual.strip() != expected:
            reasons.append(f"{label} must be exactly '{expected}'")
    context_matches = (
        kubectl_context == MUTATION_CLUSTER
        or kubectl_context.endswith(f":cluster/{MUTATION_CLUSTER}")
    )
    if not context_matches:
        reasons.append(
            f"active Kubernetes context must identify '{MUTATION_CLUSTER}'")
    normalized_allowlist = [
        item.strip() for item in allowlist if item and item.strip()]
    if normalized_allowlist != [MUTATION_ENVIRONMENT]:
        reasons.append(
            "mutation allowlist must contain only 'devops11' for this invocation")
    return not reasons, reasons


def run_mutation_safety_gate(
    rpt: ValidationReport, args: argparse.Namespace,
) -> bool:
    """Resolve live identity and apply the pure mutation gate."""
    context_result = run_kubectl("config", "current-context")
    context = (context_result.stdout or "").strip()
    rpt.kubectl_context = context
    eks_result = run_aws(
        "eks", "describe-cluster", "--name", args.cluster_name,
        "--region", args.region, "--query", "cluster.name", "--output", "text")
    resolved_cluster = (eks_result.stdout or "").strip()
    account_result = run_aws(
        "sts", "get-caller-identity", "--query", "Account", "--output", "text")
    account = (account_result.stdout or "").strip()
    region_result = run_aws("configure", "get", "region")
    active_region = (
        (region_result.stdout or "").strip()
        or os.getenv("AWS_REGION", "").strip()
        or os.getenv("AWS_DEFAULT_REGION", "").strip()
    )
    allowlist = [item for item in args.allowed_write_envs.split(",")]
    allowed, reasons = evaluate_mutation_identity(
        environment=args.env,
        environment_type=args.environment_type,
        requested_cluster=args.cluster_name,
        kubectl_context=context,
        resolved_eks_cluster=resolved_cluster,
        aws_account=account,
        requested_region=args.region,
        active_region=active_region,
        confirmation=args.confirm,
        allowlist=allowlist,
    )
    evidence = {
        "environment": args.env,
        "environment_type": args.environment_type,
        "requested_cluster": args.cluster_name,
        "kubectl_context": context,
        "resolved_eks_cluster": resolved_cluster,
        "aws_account": account,
        "requested_region": args.region,
        "active_region": active_region,
        "allowlist": [item.strip() for item in allowlist if item.strip()],
        "confirmation_supplied": bool(args.confirm),
        "allowed": allowed,
        "reasons": reasons,
    }
    rpt.metrics["mutation_identity"] = evidence
    if allowed:
        rpt.add("Safety and identity", OK, "devops11 mutation identity verified")
    else:
        rpt.add(
            "Safety and identity", CRITICAL,
            "Mutation blocked by fail-closed identity gate",
            "; ".join(reasons))
    return allowed


# ============================================================================
# A. Kubernetes / EKS
# ============================================================================
def run_kubernetes_checks(rpt: ValidationReport, args: argparse.Namespace,
                          out: Path) -> bool:
    """Validate cluster connectivity, namespaces, pods, services, PVCs, etc.

    Returns True if cluster is reachable, False otherwise.
    """
    sec = "Kubernetes"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")

    ctx = run_kubectl("config", "current-context")
    rpt.kubectl_context = (ctx.stdout or "").strip()
    if ctx.returncode != 0:
        rpt.add(sec, CRITICAL, "kubectl context not configured")
        _status(sec, CRITICAL, "No kubectl context")
        return False
    rpt.add(sec, OK, f"Context: {rpt.kubectl_context}")
    _status(sec, OK, f"Context: {rpt.kubectl_context}")

    ci = run_kubectl("cluster-info", timeout=45)
    combo = ((ci.stdout or "") + " " + (ci.stderr or "")).lower()
    if ci.returncode != 0 or "error" in combo:
        if "session has expired" in combo or "reauthenticate" in combo:
            rpt.add(sec, CRITICAL,
                     "AWS session expired. Run 'aws login' or 'aws sso login'.")
            _status(sec, CRITICAL, "AWS session expired")
            print("\n  *** AWS session expired. Reauthenticate and retry. ***\n")
            return False
        rpt.add(sec, CRITICAL,
                 f"Cluster unreachable: {(ci.stderr or '')[:200]}")
        _status(sec, CRITICAL, "Cluster unreachable")
        return False

    _w(out, "k8s_cluster_info.txt", _safe(ci.stdout))
    rpt.raw_files["k8s_cluster_info.txt"] = "collected"

    ns_map = {"enterprise_memory": args.enterprise_memory_namespace,
              "milvus": args.milvus_namespace,
              "kafka": args.kafka_namespace}
    for label, ns in ns_map.items():
        r = run_kubectl("get", "namespace", ns, "-o", "name")
        if r.returncode == 0:
            rpt.add(sec, OK, f"Namespace '{ns}' exists")
            _status(sec, OK, f"Namespace '{ns}' exists")
        else:
            rpt.add(sec, CRITICAL, f"Namespace '{ns}' not found ({label})")
            _status(sec, CRITICAL, f"Namespace '{ns}' missing")

    all_ns = list(set(ns_map.values()))
    pods_all, svcs_all, eps_all, slices_all, pvcs_all, evts_all = [], [], [], [], [], []

    for ns in all_ns:
        r = run_kubectl("get", "pods", "-n", ns, "-o", "wide")
        pods_all.append(f"=== {ns} ===\n{_safe(r.stdout)}")
        if r.returncode == 0:
            for ln in (r.stdout or "").strip().splitlines():
                if any(s in ln for s in ("CrashLoopBackOff", "Error",
                                         "OOMKilled", "ImagePullBackOff")):
                    rpt.add(sec, CRITICAL, f"Unhealthy pod in {ns}", ln)
            rr = run_kubectl("get", "pods", "-n", ns, "-o",
                r"jsonpath={range .items[*]}{.metadata.name}{'|'}"
                r"{range .status.containerStatuses[*]}"
                r"{.restartCount}{','}{end}{'\n'}{end}")
            for line in (rr.stdout or "").splitlines():
                if "|" not in line:
                    continue
                pn, cs = line.split("|", 1)
                total = sum(int(c) for c in cs.replace(",", " ").split()
                            if c.isdigit())
                if total > 5:
                    rpt.add(sec, WARNING,
                            f"Pod {pn.strip()} has {total} restarts in {ns}")

        r = run_kubectl("get", "deployments", "-n", ns, "-o", "wide")
        if r.returncode == 0 and r.stdout:
            _w(out, f"k8s_deployments_{ns}.txt", _safe(r.stdout))

        r = run_kubectl("get", "svc", "-n", ns, "-o", "wide")
        svcs_all.append(f"=== {ns} ===\n{_safe(r.stdout)}")

        r = run_kubectl("get", "endpoints", "-n", ns, "-o", "wide")
        eps_all.append(f"=== {ns} ===\n{_safe(r.stdout)}")

        r = run_kubectl("get", "endpointslices.discovery.k8s.io",
                        "-n", ns, "-o", "wide")
        slices_all.append(f"=== {ns} ===\n{_safe(r.stdout)}")

        r = run_kubectl("get", "ingress", "-n", ns, "-o", "wide")
        if r.returncode == 0 and r.stdout and "No resources" not in (r.stderr or ""):
            ingress_artifact = f"k8s_ingress_{ns}.txt"
            _w(out, ingress_artifact, _safe(r.stdout))
            rpt.raw_files[ingress_artifact] = "collected"

        r = run_kubectl("get", "pvc", "-n", ns, "-o", "wide")
        if r.returncode == 0 and r.stdout:
            pvcs_all.append(f"=== {ns} ===\n{_safe(r.stdout)}")
            for ln in _safe(r.stdout).strip().splitlines()[1:]:
                parts = ln.split()
                if len(parts) >= 3 and parts[1] != "Bound":
                    rpt.add(sec, CRITICAL,
                            f"PVC {parts[0]} in {ns} is {parts[1]}")

        r = run_kubectl("get", "events", "-n", ns,
                         "--field-selector=type=Warning",
                         "--sort-by=.metadata.creationTimestamp")
        if r.returncode == 0 and r.stdout and r.stdout.strip():
            evts_all.append(f"=== {ns} ===\n{_safe(r.stdout)}")

        r = run_kubectl("top", "pods", "-n", ns, "--no-headers")
        if r.returncode == 0 and r.stdout:
            _w(out, f"k8s_top_{ns}.txt", _safe(r.stdout))

    _w(out, "k8s_pods.txt", "\n\n".join(pods_all))
    _w(out, "k8s_services.txt", "\n\n".join(svcs_all))
    _w(out, "k8s_endpoints.txt", "\n\n".join(eps_all))
    _w(out, "k8s_endpointslices.txt", "\n\n".join(slices_all))
    if pvcs_all:
        _w(out, "k8s_pvc.txt", "\n\n".join(pvcs_all))
    if evts_all:
        _w(out, "k8s_events.txt", "\n\n".join(evts_all))
        rpt.add(sec, WARNING,
                 f"Warning events in {len(evts_all)} namespace(s)")
    for k in ("k8s_pods.txt", "k8s_services.txt", "k8s_endpoints.txt",
              "k8s_endpointslices.txt"):
        rpt.raw_files[k] = "collected"

    # PV → EBS mapping
    pv_lines = ["PV_NAME | PVC | NAMESPACE | EBS_VOLUME_ID | CAPACITY"]
    for ns in all_ns:
        r = run_kubectl("get", "pvc", "-n", ns, "-o", "json")
        if r.returncode != 0:
            continue
        try:
            for item in json.loads(r.stdout or "{}").get("items", []):
                pvc = item["metadata"]["name"]
                pv = item.get("spec", {}).get("volumeName", "")
                cap = (item.get("status", {}).get("capacity", {})
                       .get("storage", ""))
                if pv:
                    pr = run_kubectl("get", "pv", pv, "-o", "json")
                    if pr.returncode == 0:
                        pd = json.loads(pr.stdout or "{}")
                        vid = (pd.get("spec", {}).get("csi", {})
                               .get("volumeHandle", ""))
                        if not vid:
                            vid = (pd.get("spec", {})
                                   .get("awsElasticBlockStore", {})
                                   .get("volumeID", ""))
                        pv_lines.append(
                            f"{pv} | {pvc} | {ns} | {vid} | {cap}")
        except (json.JSONDecodeError, KeyError):
            pass
    _w(out, "pv_ebs_mapping.txt", "\n".join(pv_lines))
    rpt.raw_files["pv_ebs_mapping.txt"] = "collected"
    rpt.metrics["pv_ebs_mapping_count"] = len(pv_lines) - 1

    # Selected logs — uses shared get_logs() + search_log_lines()
    log_targets = {
        args.enterprise_memory_namespace: ["enterprise-memory"],
        args.milvus_namespace: ["milvus-datanode", "milvus-querynode",
                                "milvus-mixcoord", "milvus-proxy",
                                "milvus-pulsar-broker",
                                "milvus-pulsar-bookie",
                                "milvus-pulsar-zookeeper"],
        args.kafka_namespace: ["kafka"],
    }
    for ns, targets in log_targets.items():
        pods_in_ns = get_pods(ns)
        for tgt in targets:
            for pod in [p for p in pods_in_ns if tgt in p][:2]:
                lg = get_logs(ns, pod, tail=args.tail, since=args.since)
                if lg:
                    _w(out, f"logs/{sanitize_filename(f'{ns}_{pod}')}.txt",
                       _safe(lg))

    return True


# ============================================================================
# B. Enterprise Memory Config
# ============================================================================
def run_enterprise_memory_config_checks(
    rpt: ValidationReport, args: argparse.Namespace, out: Path,
) -> None:
    """Check EM configmaps, secrets, and config key presence."""
    sec = "EM Config"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")
    ns = args.enterprise_memory_namespace

    r = run_kubectl("get", "configmaps", "-n", ns, "-o",
                     r"jsonpath={range .items[*]}{.metadata.name}{'\n'}{end}")
    if r.returncode != 0:
        rpt.add(sec, WARNING, f"Cannot list configmaps in {ns}")
        _status(sec, WARNING, "ConfigMaps unavailable")
        return
    cm_names = [n.strip() for n in (r.stdout or "").splitlines() if n.strip()]
    _w(out, "em_configmaps.txt", "\n".join(cm_names))

    r = run_kubectl("get", "secrets", "-n", ns, "-o",
                     r"jsonpath={range .items[*]}{.metadata.name}{'\n'}{end}")
    secret_names = [n.strip() for n in (r.stdout or "").splitlines()
                    if n.strip()]
    _w(out, "em_secrets_names.txt", "\n".join(secret_names))

    env_keys = ""
    r = run_kubectl("get", "deployments", "-n", ns, "-o", "json")
    if r.returncode == 0 and r.stdout:
        try:
            for item in json.loads(r.stdout).get("items", []):
                for ctr in (item.get("spec", {}).get("template", {})
                            .get("spec", {}).get("containers", [])):
                    for e in ctr.get("env", []):
                        env_keys += e.get("name", "") + "\n"
                    for ef in ctr.get("envFrom", []):
                        cmr = ef.get("configMapRef", {}).get("name", "")
                        sr = ef.get("secretRef", {}).get("name", "")
                        if cmr:
                            env_keys += f"ENV_FROM_CM:{cmr}\n"
                        if sr:
                            env_keys += f"ENV_FROM_SECRET:{sr}\n"
        except (json.JSONDecodeError, KeyError):
            pass
    for cm in cm_names:
        if any(kw in cm.lower()
               for kw in ("enterprise-memory", "em-", "ingestion")):
            r = run_kubectl("get", "configmap", cm, "-n", ns, "-o",
                             r"jsonpath={range .data}{keys}{end}")
            env_keys += " " + (r.stdout or "")

    found = [k for k in EM_CONFIG_KEYS if k.lower() in env_keys.lower()]
    missing = [k for k in EM_CONFIG_KEYS if k.lower() not in env_keys.lower()]
    _w(out, "em_config_keys_found.txt",
       f"Found: {found}\nNot found: {missing}\n"
       "Note: Missing keys may be set via envFrom or different naming.")
    if found:
        rpt.add(sec, OK, f"Config keys found: {', '.join(found[:8])}")
        _status(sec, OK, f"{len(found)} config keys found")
    if missing:
        rpt.add(sec, NOT_CHECKED,
                 f"Keys not directly matched: {', '.join(missing[:8])}")

    rpt.metrics["em_configmaps"] = cm_names
    rpt.metrics["em_secrets_count"] = len(secret_names)


# ============================================================================
# C. Kafka — reuses broker discovery, topic listing, lag parsing helpers
# ============================================================================
def run_kafka_checks(rpt: ValidationReport, args: argparse.Namespace,
                     out: Path) -> None:
    """Validate Kafka broker connectivity, topics, consumer lag, DLQ."""
    sec = "Kafka"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")
    ns = args.kafka_namespace
    topic = args.kafka_topic
    dlq = args.kafka_dlq_topic
    cg = args.kafka_consumer_group

    # --- Broker discovery (reused from validation_helpers) ---
    broker, kc = discover_kafka_broker(ns)
    if not broker:
        rpt.add(sec, CRITICAL, f"No Kafka broker pod in '{ns}'")
        _status(sec, CRITICAL, "No broker pod")
        return
    _status(sec, OK, f"Broker: {broker}")

    # --- Kafka binary path discovery (reused) ---
    kbin = discover_kafka_bin(ns, broker, kc)
    bs = "localhost:9092"

    # --- Topic listing (reused from validation_helpers) ---
    topics_raw = list_kafka_topics(ns, broker, kc, kbin, bs)
    _w(out, "kafka_topics.txt", _safe(topics_raw))
    rpt.raw_files["kafka_topics.txt"] = "collected"
    if topic.lower() in topics_raw.lower():
        rpt.add(sec, OK, f"Topic '{topic}' exists")
        _status(sec, OK, f"Topic '{topic}' present")
    else:
        rpt.add(sec, CRITICAL, f"Topic '{topic}' not found")
        _status(sec, CRITICAL, f"Topic '{topic}' missing")

    # --- Topic describe (reused) ---
    desc_raw = describe_kafka_topic(ns, broker, kc, kbin, topic, bs)
    _w(out, "kafka_topic_describe.txt", _safe(desc_raw))
    topic_description = parse_kafka_topic_description(desc_raw)
    rpt.metrics["kafka_topic_description"] = topic_description
    desired_topic = None
    kafka_topic_resources = run_kubectl(
        "get", "kafkatopics.kafka.strimzi.io", "-n", ns, "-o", "json")
    if kafka_topic_resources.returncode == 0:
        try:
            for item in json.loads(
                    kafka_topic_resources.stdout or "{}").get("items", []):
                spec = item.get("spec", {})
                declared_name = (
                    spec.get("topicName") or item.get("metadata", {}).get("name"))
                if declared_name == topic:
                    status = item.get("status", {})
                    conditions = [
                        {
                            key: condition.get(key)
                            for key in (
                                "type",
                                "status",
                                "reason",
                                "message",
                                "lastTransitionTime",
                            )
                            if condition.get(key) is not None
                        }
                        for condition in status.get("conditions", [])
                        if isinstance(condition, dict)
                    ]
                    desired_topic = {
                        "resource_name": item.get("metadata", {}).get("name"),
                        "topic_name": declared_name,
                        "partitions": spec.get("partitions"),
                        "replicas": spec.get("replicas"),
                        "observed_generation": status.get(
                            "observedGeneration"),
                        "conditions": conditions,
                    }
                    break
        except (json.JSONDecodeError, AttributeError):
            desired_topic = None
    drift: list[str] = []
    if desired_topic:
        if desired_topic["partitions"] != topic_description["partition_count"]:
            drift.append(
                "partition count differs: "
                f"declared={desired_topic['partitions']} "
                f"runtime={topic_description['partition_count']}")
        if desired_topic["replicas"] != topic_description["replication_factor"]:
            drift.append(
                "replication factor differs: "
                f"declared={desired_topic['replicas']} "
                f"runtime={topic_description['replication_factor']}")
        for condition in desired_topic.get("conditions", []):
            if (
                condition.get("type") == "Ready"
                and str(condition.get("status")).lower() != "true"
            ):
                detail = ": ".join(
                    value for value in (
                        condition.get("reason"),
                        condition.get("message"),
                    ) if value
                )
                drift.append(
                    "KafkaTopic declaration Ready="
                    f"{condition.get('status')}"
                    + (f" ({detail})" if detail else "")
                )
        rpt.add(
            "Kafka declarative drift", WARNING if drift else OK,
            "; ".join(drift) if drift else "KafkaTopic matches runtime topic")
    else:
        rpt.add(
            "Kafka declarative drift", NOT_CHECKED,
            "No matching KafkaTopic declaration was discovered")
    rpt.metrics["kafka_declarative_drift"] = {
        "desired": desired_topic,
        "runtime": topic_description,
        "differences": drift,
    }
    topic_offsets = get_kafka_topic_offsets(
        ns, broker, kc, kbin, topic, bs)
    rpt.metrics["kafka_topic_offsets"] = {
        "available": topic_offsets["available"],
        "partitions": topic_offsets["partitions"],
        "total_log_end_offset": (
            sum(
                int(partition["log_end_offset"])
                for partition in topic_offsets["partitions"]
            )
            if topic_offsets["available"] else None
        ),
    }
    _w(out, "kafka_topic_offsets.json",
       json.dumps(rpt.metrics["kafka_topic_offsets"], indent=2))
    rpt.raw_files["kafka_topic_offsets.json"] = "collected"

    # --- DLQ check (reused) ---
    dlq_raw = describe_kafka_topic(ns, broker, kc, kbin, dlq, bs)
    if "does not exist" in dlq_raw.lower() or not dlq_raw.strip():
        rpt.add(sec, WARNING, f"DLQ topic '{dlq}' not found")
        _status(sec, WARNING, "DLQ missing")
    else:
        rpt.add(sec, OK, f"DLQ topic '{dlq}' exists")
        _status(sec, OK, "DLQ present")
    dlq_offsets = get_kafka_topic_offsets(ns, broker, kc, kbin, dlq, bs)
    rpt.metrics["kafka_dlq_offsets"] = {
        "available": dlq_offsets["available"],
        "partitions": dlq_offsets["partitions"],
        "total_log_end_offset": (
            sum(
                int(partition["log_end_offset"])
                for partition in dlq_offsets["partitions"]
            )
            if dlq_offsets["available"] else None
        ),
    }
    _w(out, "kafka_dlq_offsets.json",
       json.dumps(rpt.metrics["kafka_dlq_offsets"], indent=2))
    rpt.raw_files["kafka_dlq_offsets.json"] = "collected"
    if dlq_offsets["available"]:
        dlq_total = rpt.metrics["kafka_dlq_offsets"][
            "total_log_end_offset"]
        if dlq_total == 0:
            rpt.add(sec, OK, "DLQ is empty at the read-only baseline")
        else:
            rpt.add(
                sec, WARNING,
                f"DLQ contains {dlq_total} record(s) at the baseline",
                "Existing records are not attributed to this validation run")
    else:
        rpt.add(sec, NOT_CHECKED, "Could not read DLQ end offsets")

    # --- Consumer groups (reused) ---
    cg_list_raw = list_kafka_consumer_groups(ns, broker, kc, kbin, bs)
    _w(out, "kafka_consumer_groups.txt", _safe(cg_list_raw))
    rpt.raw_files["kafka_consumer_groups.txt"] = "collected"

    # --- Consumer lag (reused helpers: describe + parse) ---
    cg_desc_raw = describe_kafka_consumer_group(ns, broker, kc, kbin, cg, bs)
    cg_out = _safe(cg_desc_raw)
    _w(out, "kafka_lag.txt", cg_out)
    rpt.raw_files["kafka_lag.txt"] = "collected"

    consumer_evidence = parse_consumer_group_description(cg_out)
    _w(out, "kafka_consumer_group.json",
       json.dumps(consumer_evidence, indent=2, default=str))
    rpt.raw_files["kafka_consumer_group.json"] = "collected"
    rpt.metrics["kafka_consumer_group"] = consumer_evidence
    total_lag, parsed = parse_consumer_lag(cg_out)
    rpt.metrics["kafka_lag_total"] = total_lag
    if not parsed:
        lo = cg_out.lower()
        if "does not exist" in lo:
            rpt.add(sec, WARNING, f"Consumer group '{cg}' not found")
        elif "no active members" in lo:
            rpt.add(sec, WARNING, f"Consumer group '{cg}' has no members")
        else:
            rpt.add(sec, NOT_CHECKED, "Could not parse consumer lag")
    elif total_lag == 0:
        rpt.add(sec, OK, "Consumer lag = 0")
        _status(sec, OK, "Lag = 0")
    elif total_lag <= 100:
        rpt.add(sec, WARNING, f"Consumer lag = {total_lag}")
        _status(sec, WARNING, f"Lag = {total_lag}")
    else:
        rpt.add(sec, CRITICAL, f"Consumer lag = {total_lag}")
        _status(sec, CRITICAL, f"Lag = {total_lag}")
    unavailable_offsets = int(
        consumer_evidence.get("unavailable_committed_offsets", 0))
    if unavailable_offsets:
        rpt.add(
            sec, NOT_CHECKED,
            f"{unavailable_offsets} committed offset(s) unavailable",
            "Kafka rendered CURRENT-OFFSET as '-'; preserved as an evidence "
            "limitation and not treated as an automatic functional failure.")

    # --- EM consumer pods ---
    em_ps = get_pods(args.enterprise_memory_namespace)
    cpods = [p for p in em_ps
             if "consumer" in p.lower() or "enterprise-memory" in p.lower()]
    if not cpods:
        cpods = [p for p in em_ps if "purge" not in p.lower()]
    rpt.metrics["em_consumer_pods"] = len(cpods)
    if not cpods:
        rpt.add(sec, CRITICAL, "No EM consumer pods found")
    else:
        rpt.add(sec, OK, f"{len(cpods)} EM consumer pod(s)")

    for pod in cpods[:3]:
        lg = get_logs(
            args.enterprise_memory_namespace, pod, tail=args.tail,
            since=args.since)
        errs = search_log_lines(lg, ["error", "exception", "failed",
                                      "timeout", "dlq", "max_poll"])
        if errs:
            _w(out, f"em_consumer_errors_{sanitize_filename(pod)}.txt", errs)
        observability = search_log_lines(
            lg,
            ["otel", "opentelemetry", "dns", "name resolution",
             "temporary failure in name resolution"],
        )
        if observability:
            artifact = (
                f"observability_warnings_{sanitize_filename(pod)}.txt")
            _w(out, artifact, observability)
            rpt.raw_files[artifact] = "collected"
            rpt.add(
                "Observability warnings", WARNING,
                f"OTEL/DNS warning evidence found in {pod}",
                "Non-functional warning; does not by itself fail integration")
        protected_health_401 = "\n".join(
            line for line in lg.splitlines()
            if "/health/ready" in line
            and (
                "401" in line
                or "unauthorized" in line.lower()
            )
        )
        if protected_health_401:
            artifact = (
                f"protected_health_401_{sanitize_filename(pod)}.txt")
            _w(out, artifact, protected_health_401)
            rpt.raw_files[artifact] = "collected"
            rpt.add(
                "Observability warnings", WARNING,
                f"Protected /health/ready requests returned 401 in {pod}",
                "The deployed Kubernetes liveness/readiness probes use '/' "
                "on port 8000, so this does not by itself indicate that the "
                "pod is unready.")


# ============================================================================
# D. Milvus Runtime — reuses in-pod pymilvus inspection
# ============================================================================
def run_milvus_runtime_checks(
    rpt: ValidationReport, args: argparse.Namespace, out: Path,
) -> None:
    """Validate Milvus collections, schemas, indexes, entity counts."""
    sec = "Milvus Runtime"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")
    ns = args.milvus_namespace
    all_p = get_pods(ns)
    if not all_p:
        rpt.add(sec, CRITICAL, f"No pods in '{ns}'")
        _status(sec, CRITICAL, "No Milvus pods")
        return

    # --- Try pymilvus inspection in proxy pod (reused helper) ---
    milvus_data = None
    for pod in [p for p in all_p if "milvus-proxy" in p]:
        milvus_data = run_milvus_inspect_in_pod(
            ns, pod, "http://localhost:19530")
        if milvus_data:
            break
    # --- Fallback: try via EM pod ---
    if not milvus_data:
        for pod in get_pods(args.enterprise_memory_namespace)[:3]:
            milvus_data = run_milvus_inspect_in_pod(
                args.enterprise_memory_namespace, pod,
                f"http://milvus.{ns}.svc.cluster.local:19530")
            if milvus_data:
                break

    if milvus_data and "error" not in milvus_data:
        _w(out, "milvus_collections.json",
           json.dumps(milvus_data, indent=2))
        rpt.raw_files["milvus_collections.json"] = "collected"

        ver = milvus_data.get("version", "unknown")
        rpt.metrics["milvus_version"] = ver
        rpt.add(sec, OK, f"Milvus version: {ver}")
        _status(sec, OK, f"Version: {ver}")

        cc = milvus_data.get("collection_count", 0)
        rpt.metrics["milvus_collection_count"] = cc
        rpt.add(sec, OK, f"{cc} collections")
        _status(sec, OK, f"{cc} collections")

        idx_lines = []
        for c in milvus_data.get("collections", []):
            nm = c.get("name", "")
            rc = c.get("row_count", "?")
            ls = c.get("load_state", "?")
            idxs = c.get("indexes", [])
            bm = c.get("has_bm25", False)
            idx_lines.append(f"{nm}: rows={rc}, load={ls}, "
                             f"indexes={idxs}, bm25={bm}")
            if "Loaded" in str(ls) and str(rc) == "0":
                rpt.add(sec, WARNING, f"'{nm}' loaded but empty")
            if not bm and str(rc) != "0":
                rpt.add(sec, WARNING, f"'{nm}' missing BM25 mapping")
            for ix in idxs:
                ix_info = c.get(f"index_{ix}", "")
                m = re.search(r"pending_index_rows.*?(\d+)", ix_info)
                if m and int(m.group(1)) > 0:
                    rpt.add(sec, WARNING,
                            f"Index '{ix}' on '{nm}' pending: {m.group(1)}")
        _w(out, "milvus_indexes.txt", "\n".join(idx_lines))
        rpt.raw_files["milvus_indexes.txt"] = "collected"

    elif milvus_data and "error" in milvus_data:
        err = milvus_data["error"]
        if "pymilvus not installed" in err:
            rpt.add(sec, NOT_CHECKED, "pymilvus unavailable in pods")
            _status(sec, NOT_CHECKED, "pymilvus unavailable")
        else:
            rpt.add(sec, WARNING, f"Query failed: {err}")
    else:
        rpt.add(sec, NOT_CHECKED, "Could not run pymilvus in any pod")
        _status(sec, NOT_CHECKED, "No pymilvus access")

    # --- Metrics endpoint ---
    metrics_pods = [p for p in all_p
                    if any(x in p for x in ("milvus-proxy",
                                            "milvus-mixcoord",
                                            "milvus-datanode"))]
    for pod in metrics_pods[:3]:
        r = kubectl_exec(
            ns, pod,
            "wget -qO- http://localhost:9091/metrics 2>/dev/null "
            "|| curl -s http://localhost:9091/metrics 2>/dev/null",
            timeout=30)
        if r.returncode == 0 and r.stdout and len(r.stdout) > 100:
            filtered = [ln for ln in r.stdout.splitlines()
                        if any(kw in ln.lower()
                               for kw in MILVUS_METRICS_KEYWORDS)]
            metrics_filename = f"milvus_metrics_{sanitize_filename(pod)}.txt"
            _w(out, metrics_filename, "\n".join(filtered[:500]))
            rpt.raw_files[metrics_filename] = "collected"

            flush_n = sum(1 for l in filtered
                          if "flush" in l.lower() and not l.startswith("#"))
            rpt.metrics["milvus_flush_metric_lines"] = flush_n
            if flush_n > 50:
                rpt.add(sec, WARNING, f"Heavy Flush: {flush_n} lines")
            grow = sum(1 for l in filtered
                       if "growing" in l.lower() and not l.startswith("#"))
            seal = sum(1 for l in filtered
                       if "sealed" in l.lower() and not l.startswith("#"))
            rpt.metrics["milvus_growing_segment_lines"] = grow
            rpt.metrics["milvus_sealed_segment_lines"] = seal
            break
    else:
        rpt.add(sec, NOT_CHECKED, "Metrics endpoint unreachable")


# ============================================================================
# E. Milvus Pulsar
# ============================================================================
def run_pulsar_checks(rpt: ValidationReport, args: argparse.Namespace,
                      out: Path) -> None:
    """Check Milvus internal Pulsar topics and backlog."""
    sec = "Milvus Pulsar"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")
    ns = args.milvus_namespace
    all_p = get_pods(ns)
    pp = ([p for p in all_p if "pulsar-proxy" in p]
          + [p for p in all_p if "pulsar-broker" in p])
    if not pp:
        rpt.add(sec, NOT_APPLICABLE, "No Pulsar pods found")
        _status(sec, NOT_APPLICABLE, "No Pulsar pods")
        return
    ppod = pp[0]
    pa = ""
    for path in ("/pulsar/bin/pulsar-admin", "/usr/local/bin/pulsar-admin",
                 "/usr/bin/pulsar-admin"):
        r = kubectl_exec(ns, ppod, f"test -f {path} && echo found")
        if "found" in (r.stdout or ""):
            pa = path
            break
    if not pa:
        rpt.add(sec, NOT_CHECKED, "pulsar-admin not found")
        _status(sec, NOT_CHECKED, "pulsar-admin missing")
        return

    r = kubectl_exec(ns, ppod, f"{pa} topics list public/default 2>&1",
                     timeout=30)
    _w(out, "pulsar_topics.txt", _safe(r.stdout))
    rpt.raw_files["pulsar_topics.txt"] = "collected"
    all_topics = [t.strip() for t in (r.stdout or "").splitlines()
                  if t.strip() and not t.startswith("(")]
    dml = [t for t in all_topics if "by-dev-rootcoord-dml" in t.lower()]
    rpt.metrics["pulsar_topic_count"] = len(all_topics)
    rpt.metrics["pulsar_dml_topic_count"] = len(dml)
    rpt.add(sec, OK, f"{len(all_topics)} topics ({len(dml)} DML)")
    _status(sec, OK, f"{len(all_topics)} topics")

    stats_dir = out / "pulsar_topic_stats"
    stats_dir.mkdir(parents=True, exist_ok=True)
    total_bl = 0
    for tn in all_topics[:30]:
        r = kubectl_exec(ns, ppod, f"{pa} topics stats {tn} 2>&1",
                         timeout=20)
        if r.returncode != 0:
            continue
        _w(stats_dir, sanitize_filename(tn) + ".json", _safe(r.stdout))
        try:
            total_bl += json.loads(r.stdout).get("msgBacklog", 0)
        except (json.JSONDecodeError, KeyError):
            pass

    rpt.metrics["pulsar_total_backlog"] = total_bl
    if total_bl > 1000:
        rpt.add(sec, WARNING, f"Backlog: {total_bl}")
    else:
        rpt.add(sec, OK, f"Backlog: {total_bl}")
    _status(sec, OK, f"Backlog: {total_bl}")


# ============================================================================
# F. AWS S3
# ============================================================================
def run_s3_checks(rpt: ValidationReport, args: argparse.Namespace,
                  out: Path) -> None:
    """Validate S3 bucket settings, CloudWatch metrics."""
    sec = "AWS S3"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")
    s3d = out / "s3_bucket_checks"
    s3d.mkdir(parents=True, exist_ok=True)
    ns = args.milvus_namespace

    bucket = ""
    # From ConfigMap
    r = run_kubectl("get", "configmaps", "-n", ns, "-o", "json")
    if r.returncode == 0 and r.stdout:
        try:
            for item in json.loads(r.stdout).get("items", []):
                for v in item.get("data", {}).values():
                    if isinstance(v, str):
                        m = re.search(r'(milvus-[a-z0-9]+-[a-f0-9]+)', v)
                        if m:
                            bucket = m.group(1)
                            break
                if bucket:
                    break
        except (json.JSONDecodeError, KeyError):
            pass
    # From pod env
    if not bucket:
        for pod in [p for p in get_pods(ns) if "milvus" in p.lower()][:3]:
            r = kubectl_exec(ns, pod, "env | grep -i bucket 2>/dev/null")
            m = re.search(r'(milvus-[a-z0-9]+-[a-f0-9]+)', r.stdout or "")
            if m:
                bucket = m.group(1)
                break
    # From env outputs yaml
    if not bucket:
        yp = Path(f"environments/{args.env}/outputs/milvus.yaml")
        if yp.exists():
            m = re.search(r's3_bucket_name:\s*(.+)',
                          yp.read_text(encoding="utf-8"))
            if m:
                bucket = m.group(1).strip()

    if not bucket:
        rpt.add(sec, NOT_CHECKED, "Could not discover Milvus S3 bucket")
        _status(sec, NOT_CHECKED, "Bucket not discovered")
        return

    rpt.metrics["s3_bucket_name"] = bucket
    rpt.add(sec, OK, f"Bucket: {bucket}")
    _status(sec, OK, f"Bucket: {bucket}")
    region = args.region

    checks: list[tuple[str, list[str], str]] = [
        ("versioning", ["s3api", "get-bucket-versioning",
                        "--bucket", bucket, "--region", region,
                        "--output", "json"], "versioning.json"),
        ("encryption", ["s3api", "get-bucket-encryption",
                        "--bucket", bucket, "--region", region,
                        "--output", "json"], "encryption.json"),
        ("public_access", ["s3api", "get-public-access-block",
                           "--bucket", bucket, "--region", region,
                           "--output", "json"], "public_access_block.json"),
        ("lifecycle", ["s3api", "get-bucket-lifecycle-configuration",
                       "--bucket", bucket, "--region", region,
                       "--output", "json"], "lifecycle.json"),
        ("replication", ["s3api", "get-bucket-replication",
                         "--bucket", bucket, "--region", region,
                         "--output", "json"], "replication.json"),
        ("object_lock", ["s3api", "get-object-lock-configuration",
                         "--bucket", bucket, "--region", region,
                         "--output", "json"], "object_lock.json"),
        ("logging", ["s3api", "get-bucket-logging",
                     "--bucket", bucket, "--region", region,
                     "--output", "json"], "logging.json"),
        ("tags", ["s3api", "get-bucket-tagging",
                  "--bucket", bucket, "--region", region,
                  "--output", "json"], "tags.json"),
        ("policy_status", ["s3api", "get-bucket-policy-status",
                           "--bucket", bucket, "--region", region,
                           "--output", "json"], "policy_status.json"),
    ]
    for label, cmd_args, fname in checks:
        r = run_aws(*cmd_args)
        _w(s3d, fname, r.stdout or r.stderr or "")
        if label == "versioning" and r.returncode == 0:
            try:
                st = json.loads(r.stdout or "{}").get("Status", "Disabled")
                if st == "Enabled":
                    rpt.add(sec, OK, "Versioning: Enabled")
                else:
                    rpt.add(sec, WARNING, f"Versioning: {st}")
            except json.JSONDecodeError:
                pass
        elif label == "encryption":
            if r.returncode == 0:
                rpt.add(sec, OK, "Encryption: Enabled")
                _status(sec, OK, "Encryption: Enabled")
            else:
                rpt.add(sec, WARNING, "Encryption: Not configured")
        elif label == "public_access" and r.returncode == 0:
            try:
                pab = (json.loads(r.stdout)
                       .get("PublicAccessBlockConfiguration", {}))
                if all(pab.get(k, False)
                       for k in ("BlockPublicAcls", "IgnorePublicAcls",
                                 "BlockPublicPolicy",
                                 "RestrictPublicBuckets")):
                    rpt.add(sec, OK, "Public access: Blocked")
                else:
                    rpt.add(sec, WARNING, "Public access: Partially open")
            except json.JSONDecodeError:
                pass
        elif label == "replication":
            if r.returncode == 0 and "ReplicationConfiguration" in (
                    r.stdout or ""):
                rpt.add(sec, OK, "Replication: Configured")
            else:
                rpt.add(sec, WARNING, "No S3 replication")
                _status(sec, WARNING, "No replication")
        elif label == "object_lock":
            if r.returncode == 0 and "Enabled" in (r.stdout or ""):
                rpt.add(sec, OK, "Object Lock: Enabled")
            else:
                rpt.add(sec, WARNING, "Object Lock: Not enabled")

    # CloudWatch
    end = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    start = "2026-01-01T00:00:00Z"
    for mn, stat in [("BucketSizeBytes", "Average"),
                     ("NumberOfObjects", "Average")]:
        r = run_aws("cloudwatch", "get-metric-statistics",
                     "--namespace", "AWS/S3", "--metric-name", mn,
                     "--dimensions",
                     f"Name=BucketName,Value={bucket}",
                     "Name=StorageType,Value=StandardStorage",
                     "--start-time", start, "--end-time", end,
                     "--period", "86400", "--statistics", stat,
                     "--region", region, "--output", "json",
                     timeout=45)
        _w(s3d, f"cloudwatch_{mn}.json", r.stdout or r.stderr or "")
        if r.returncode == 0 and r.stdout:
            try:
                dp = json.loads(r.stdout).get("Datapoints", [])
                if dp:
                    v = max(dp, key=lambda d: d.get("Timestamp", "")
                            ).get(stat, 0)
                    rpt.metrics[f"s3_{mn}"] = v
                    if mn == "BucketSizeBytes":
                        rpt.add(sec, OK, f"Size: {v / 1024**3:.1f} GB")
                    else:
                        rpt.add(sec, OK, f"Objects: {int(v):,}")
            except (json.JSONDecodeError, KeyError):
                pass


# ============================================================================
# G. AWS EBS / Snapshots
# ============================================================================
def run_ebs_snapshot_checks(rpt: ValidationReport, args: argparse.Namespace,
                            out: Path) -> None:
    """Validate EBS volume details and snapshots for Milvus PVCs."""
    sec = "AWS EBS"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")
    ebs_d = out / "ebs_volume_checks"
    ebs_d.mkdir(parents=True, exist_ok=True)

    mapping = out / "pv_ebs_mapping.txt"
    vols: list[str] = []
    if mapping.exists():
        for ln in mapping.read_text(encoding="utf-8").splitlines()[1:]:
            parts = [p.strip() for p in ln.split("|")]
            if len(parts) >= 4 and parts[3].startswith("vol-"):
                vols.append(parts[3])

    if not vols:
        rpt.add(sec, NOT_CHECKED, "No EBS volumes from Milvus PVCs")
        _status(sec, NOT_CHECKED, "No EBS volumes")
        return

    rpt.metrics["ebs_volume_count"] = len(vols)
    rpt.add(sec, OK, f"{len(vols)} EBS volume(s)")
    _status(sec, OK, f"{len(vols)} volumes")
    region = args.region

    for vid in vols:
        r = run_aws("ec2", "describe-volumes", "--volume-ids", vid,
                     "--region", region, "--output", "json")
        _w(ebs_d, f"{vid}.json", r.stdout or r.stderr or "")
        if r.returncode == 0 and r.stdout:
            try:
                v = json.loads(r.stdout).get("Volumes", [{}])[0]
                _status(sec, OK,
                        f"{vid}: {v.get('VolumeType','?')}, "
                        f"{v.get('Size','?')}GB, "
                        f"enc={v.get('Encrypted',False)}")
            except (json.JSONDecodeError, KeyError, IndexError):
                pass
        r = run_aws("ec2", "describe-snapshots",
                     "--filters", f"Name=volume-id,Values={vid}",
                     "--owner-ids", "self",
                     "--region", region, "--output", "json")
        _w(ebs_d, f"{vid}_snapshots.json", r.stdout or r.stderr or "")
        if r.returncode == 0 and r.stdout:
            try:
                snaps = json.loads(r.stdout).get("Snapshots", [])
                if snaps:
                    rpt.metrics[f"ebs_{vid}_snapshots"] = len(snaps)
                    _status(sec, OK, f"{vid}: {len(snaps)} snapshot(s)")
                else:
                    rpt.add(sec, WARNING, f"No snapshots for {vid}")
            except (json.JSONDecodeError, KeyError):
                pass


# ============================================================================
# H. AWS Backup
# ============================================================================
def run_aws_backup_checks(rpt: ValidationReport, args: argparse.Namespace,
                          out: Path) -> None:
    """Validate AWS Backup vaults, plans, protected resources."""
    sec = "AWS Backup"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")
    bd = out / "aws_backup_checks"
    bd.mkdir(parents=True, exist_ok=True)
    region = args.region

    r = run_aws("backup", "list-backup-vaults",
                 "--region", region, "--output", "json")
    _w(bd, "backup_vaults.json", r.stdout or r.stderr or "")
    vaults: list[dict] = []
    if r.returncode == 0 and r.stdout:
        try:
            vaults = json.loads(r.stdout).get("BackupVaultList", [])
            rpt.metrics["aws_backup_vault_count"] = len(vaults)
            rpt.add(sec, OK, f"{len(vaults)} vault(s)")
            _status(sec, OK, f"{len(vaults)} vaults")
        except (json.JSONDecodeError, KeyError):
            pass
    else:
        rpt.add(sec, NOT_CHECKED, "Cannot list backup vaults")
        _status(sec, NOT_CHECKED, "Vaults inaccessible")

    r = run_aws("backup", "list-backup-plans",
                 "--region", region, "--output", "json")
    _w(bd, "backup_plans.json", r.stdout or r.stderr or "")
    if r.returncode == 0 and r.stdout:
        try:
            plans = json.loads(r.stdout).get("BackupPlansList", [])
            rpt.metrics["aws_backup_plan_count"] = len(plans)
        except (json.JSONDecodeError, KeyError):
            pass

    r = run_aws("backup", "list-protected-resources",
                 "--region", region, "--output", "json")
    _w(bd, "protected_resources.json", r.stdout or r.stderr or "")
    if r.returncode == 0 and r.stdout:
        try:
            resources = json.loads(r.stdout).get("Results", [])
            rpt.metrics["aws_backup_protected_count"] = len(resources)
            arns = [x.get("ResourceArn", "") for x in resources]
            bkt = rpt.metrics.get("s3_bucket_name", "")
            s3_prot = any(bkt in a for a in arns) if bkt else False
            ebs_prot = "EBS" in str(
                [x.get("ResourceType") for x in resources])
            if s3_prot:
                rpt.add(sec, OK, "Milvus S3 bucket protected")
            else:
                rpt.add(sec, WARNING, "Milvus S3 NOT in AWS Backup")
                _status(sec, WARNING, "S3 not protected")
            if ebs_prot:
                rpt.add(sec, OK, "EBS volumes protected")
            else:
                rpt.add(sec, WARNING, "EBS NOT in AWS Backup")
        except (json.JSONDecodeError, KeyError):
            pass

    for vault in vaults[:5]:
        vn = vault.get("BackupVaultName", "")
        if vn:
            r = run_aws("backup", "list-recovery-points-by-backup-vault",
                         "--backup-vault-name", vn,
                         "--region", region, "--max-results", "10",
                         "--output", "json")
            _w(bd, f"recovery_points_{sanitize_filename(vn)}.json",
               r.stdout or r.stderr or "")


# ============================================================================
# I. K8s Backup Mechanisms
# ============================================================================
def run_kubernetes_backup_checks(
    rpt: ValidationReport, args: argparse.Namespace, out: Path,
) -> None:
    """Validate VolumeSnapshot CRDs, Velero, and snapshot resources."""
    sec = "K8s Backup"
    print(f"\n{'='*60}\n  Section: {sec}\n{'='*60}")
    lines: list[str] = []

    r = run_kubectl("get", "crd", "-o", "name")
    crds = (r.stdout or "").lower()
    vs_crds = [l for l in crds.splitlines() if "volumesnapshot" in l]
    if vs_crds:
        rpt.add(sec, OK, f"VolumeSnapshot CRDs: {len(vs_crds)}")
        _status(sec, OK, f"VS CRDs: {len(vs_crds)}")
        lines.append(f"VolumeSnapshot CRDs: {vs_crds}")
        r = run_kubectl("get", "volumesnapshotclass", "-o", "wide")
        if r.returncode == 0 and r.stdout:
            lines.append(f"VolumeSnapshotClasses:\n{r.stdout}")
            rpt.add(sec, OK, "VolumeSnapshotClasses found")
        else:
            rpt.add(sec, WARNING, "No VolumeSnapshotClasses")
        r = run_kubectl("get", "volumesnapshots", "--all-namespaces",
                         "-o", "wide")
        lines.append(
            f"VolumeSnapshots:\n{r.stdout}"
            if r.returncode == 0 and r.stdout else "VolumeSnapshots: None")
    else:
        rpt.add(sec, WARNING, "VolumeSnapshot CRDs not installed")
        _status(sec, WARNING, "No VS CRDs")
        lines.append("VolumeSnapshot CRDs: NOT INSTALLED")

    r = run_kubectl("get", "namespace", "velero", "-o", "name")
    if r.returncode == 0:
        rpt.add(sec, OK, "Velero namespace exists")
        _status(sec, OK, "Velero ns exists")
        r = run_kubectl("get", "all", "-n", "velero", "-o", "wide")
        lines.append(f"Velero resources:\n{_safe(r.stdout)}")
        for res in ("schedules.velero.io", "backups.velero.io"):
            r = run_kubectl("get", res, "-n", "velero", "-o", "wide")
            if r.returncode == 0 and r.stdout:
                lines.append(f"Velero {res}:\n{_safe(r.stdout)}")
    else:
        rpt.add(sec, WARNING, "Velero namespace not found")
        _status(sec, WARNING, "No Velero")
        lines.append("Velero: NOT FOUND")

    velero_crds = [l for l in crds.splitlines() if "velero" in l]
    lines.append(f"Velero CRDs: {velero_crds or 'NOT INSTALLED'}")

    _w(out, "backup_snapshot_findings.md",
       "# Kubernetes Backup Findings\n\n" + "\n\n".join(lines))
    rpt.raw_files["backup_snapshot_findings.md"] = "collected"


def capture_structured_read_only_baseline(
    rpt: ValidationReport, args: argparse.Namespace, out: Path,
) -> None:
    """Organize existing read-only evidence into one before-state object."""
    baseline = {
        "enterprise_memory_readiness": {
            "status": rpt.status_summary.get("Kubernetes", NOT_CHECKED),
            "namespace": args.enterprise_memory_namespace,
        },
        "network": {
            "services_artifact": "k8s_services.txt",
            "endpointslices_artifact": "k8s_endpointslices.txt",
            "ingress_artifacts": sorted(
                name for name in rpt.raw_files
                if name.startswith("k8s_ingress_")),
        },
        "kafka": {
            "topic_offsets": rpt.metrics.get("kafka_topic_offsets"),
            "consumer_group": rpt.metrics.get("kafka_consumer_group"),
            "dlq_offsets": rpt.metrics.get("kafka_dlq_offsets"),
        },
        "milvus": {
            "collection_count": rpt.metrics.get("milvus_collection_count"),
            "collections_artifact": "milvus_collections.json",
        },
        "logs": {
            "tail": args.tail,
            "since": args.since,
            "bounded": bool(args.since),
        },
        "minio_test_prefix": {
            "available": False,
            "limitation": (
                "exact discovered bucket/credential reference and prefix-list "
                "adapter are not configured in this repository"),
        },
        "tracking": {
            "available": False,
            "limitation": (
                "discovered Enterprise Memory tracking schema/query contract "
                "was not supplied as repository configuration"),
        },
        "litellm": {
            "available": False,
            "limitation": (
                "exact discovered model and credential reference are required "
                "for the reused real embeddings check"),
        },
    }
    rpt.metrics["before_state"] = baseline
    _w(out, "before-state.json", json.dumps(baseline, indent=2, default=str))
    rpt.raw_files["before-state.json"] = "collected"
    for source in ("MinIO test-prefix", "tracking", "LiteLLM"):
        rpt.add(
            "Component readiness", NOT_CHECKED,
            f"{source} baseline unavailable; recorded as an evidence limitation")


# ============================================================================
# Reusable component behavioral tests
# ============================================================================
def _load_component_module(component: str):
    """Load an existing component script without colliding with PyPI names."""
    module_path = _SCRIPTS_ROOT / component / f"{component}_sanity.py"
    module_name = f"riai_existing_{component}_sanity"
    spec = importlib.util.spec_from_file_location(module_name, module_path)
    if spec is None or spec.loader is None:
        raise ImportError(f"cannot load existing component script: {component}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[module_name] = module
    spec.loader.exec_module(module)
    return module


def run_reusable_component_tests(
    rpt: ValidationReport, args: argparse.Namespace, out: Path,
) -> int:
    """Orchestrate existing component implementations and consume results."""
    section = "Reusable component behavioral tests"
    component_results: dict[str, object] = {}
    failed = False

    if not args.run_id:
        rpt.add(section, CRITICAL, "An explicit UUID --run-id is required")
        return 2
    try:
        normalized_run_id = str(uuid.UUID(args.run_id))
    except ValueError:
        rpt.add(section, CRITICAL, "--run-id must be a UUID")
        return 2
    if not args.minio_bucket:
        rpt.add(section, CRITICAL, "--minio-bucket must be explicit")
        return 2

    try:
        minio = _load_component_module("minio")
        minio_result = minio.check_s3_object_lifecycle(
            bucket_name=args.minio_bucket,
            run_id=normalized_run_id,
            key_prefix=f"{WRITE_TEST_PREFIX}/{normalized_run_id}",
            require_explicit_bucket=True,
        )
        component_results["minio"] = minio_result
        if minio_result.get("key"):
            resource = {
                "type": "minio_object",
                "name": f"{args.minio_bucket}/{minio_result['key']}",
                "run_id": normalized_run_id,
            }
            rpt.created_resources.append(resource)
            rpt.cleanup_manifest.append({
                **resource,
                "absence_verified": str(
                    bool(minio_result.get("cleanup_verified"))).lower(),
            })
        failed = failed or minio_result.get("status") != "PASSED"
    except (ImportError, RuntimeError, ValueError, OSError) as exc:
        component_results["minio"] = {"error": _safe(str(exc))}
        failed = True

    try:
        milvus = _load_component_module("milvus")
        milvus_result = milvus.check_vector_workflow(
            run_id=normalized_run_id,
            collection_prefix="riai_test_devops11_em",
            force_local_embedding=True,
        )
        component_results["milvus"] = milvus_result
        collection = str(milvus_result.get("collection", ""))
        if collection:
            resource = {
                "type": "milvus_collection",
                "name": collection,
                "run_id": normalized_run_id,
            }
            rpt.created_resources.append(resource)
            rpt.cleanup_manifest.append({
                **resource,
                "absence_verified": str(
                    bool(milvus_result.get("cleanup_verified"))).lower(),
            })
        milvus_status = (
            milvus_result.get("result", {}).get("overall_status")
            if isinstance(milvus_result.get("result"), dict) else None)
        failed = (
            failed
            or not bool(milvus_result.get("cleanup_verified"))
            or milvus_status != "PASSED"
        )
    except (ImportError, RuntimeError, ValueError, OSError) as exc:
        component_results["milvus"] = {"error": _safe(str(exc))}
        failed = True

    if args.litellm_embedding_model:
        try:
            litellm = _load_component_module("litellm")
            litellm_result = litellm.check_real_embedding(
                args.litellm_embedding_model)
            component_results["litellm"] = litellm_result
            failed = (
                failed
                or litellm_result.get("overall_status") != "PASSED")
        except (ImportError, RuntimeError, ValueError, OSError) as exc:
            component_results["litellm"] = {"error": _safe(str(exc))}
            failed = True
    else:
        component_results["litellm"] = {
            "status": "BLOCKED",
            "reason": "exact discovered embedding model was not supplied",
        }
        failed = True

    redis_socket = None
    try:
        redis = _load_component_module("redis")
        redis_socket = redis.check_connectivity(
            test_case="TC-PRIVATE-REDIS-EM-001")
        redis_ok = bool(
            redis_socket and redis.check_write_read_delete(
                redis_socket,
                test_case="TC-PRIVATE-REDIS-EM-002",
                run_id=normalized_run_id,
                key_prefix="riai:test:devops11:enterprise-memory",
                created_resources=rpt.created_resources,
                cleanup_manifest=rpt.cleanup_manifest))
        component_results["redis"] = redis.results.to_dict()
        failed = failed or not redis_ok
    except (ImportError, RuntimeError, ValueError, OSError) as exc:
        component_results["redis"] = {"error": _safe(str(exc))}
        failed = True
    finally:
        if redis_socket is not None:
            redis_socket.close()

    component_results["tracking"] = {
        "status": "BLOCKED",
        "reason": (
            "tracking-specific mutation is disabled until the discovered "
            "schema and supported run-owned cleanup contract are supplied"),
    }
    _w(out, "component-test-results.json",
       json.dumps(component_results, indent=2, default=str))
    _w(out, "created-resource-manifest.json",
       json.dumps(rpt.created_resources, indent=2))
    _w(out, "cleanup-manifest.json",
       json.dumps({
           "status": "FAILED" if failed else "PASSED",
           "resources": rpt.cleanup_manifest,
       }, indent=2))
    for filename in (
            "component-test-results.json", "created-resource-manifest.json",
            "cleanup-manifest.json"):
        rpt.raw_files[filename] = "collected"
    rpt.add(
        section, CRITICAL if failed else OK,
        "One or more component tests or cleanup checks failed"
        if failed else "Existing component behavioral tests passed")
    rpt.add(
        "Cleanup result", CRITICAL if failed else OK,
        "Cleanup manifest contains a failure"
        if failed else "All run-created component resources are absent")
    return 2 if failed else 0


# ============================================================================
# Write / E2E Flow
# ============================================================================
def _normalize_bearer_token(raw_token: str) -> str:
    """Return a raw JWT without logging or persisting it."""
    token = raw_token.strip()
    if token.lower().startswith("bearer "):
        token = token[7:].strip()
    return token


def _decode_api_payload(raw_body: bytes) -> dict[str, object]:
    """Decode an API response without failing on an empty/non-JSON body."""
    text = raw_body.decode("utf-8", errors="replace")
    if not text.strip():
        return {}
    try:
        decoded = json.loads(text)
        return decoded if isinstance(decoded, dict) else {"data": decoded}
    except json.JSONDecodeError:
        return {"raw": _safe(text[:1000])}


def _api_json_request(
    method: str,
    path: str,
    *,
    token: str,
    tenant: str,
    context: str,
    language: str,
    body: dict[str, object] | None = None,
    timeout: int = 60,
) -> tuple[int, dict[str, object]]:
    """Call the discovered Enterprise Memory API contract."""
    headers = {
        "Authorization": f"Bearer {token}",
        "tenant-id": tenant,
        "classification-context": context,
        "language": language,
        "x-productCaller": "enterprise-memory-integration-test",
        "x-transactionId": str(uuid.uuid4()),
        "trace-id": str(uuid.uuid4()),
        "Accept": "application/json",
    }
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    request = Request(
        f"{E2E_API_BASE_URL.rstrip('/')}/{path.lstrip('/')}",
        data=data,
        headers=headers,
        method=method.upper(),
    )
    try:
        with urlopen(request, timeout=timeout) as response:
            return int(response.status), _decode_api_payload(response.read())
    except HTTPError as exc:
        return int(exc.code), _decode_api_payload(exc.read())


def _api_multipart_ingestion(
    *,
    token: str,
    tenant: str,
    context: str,
    language: str,
    source_id: str,
    filename: str,
    content: bytes,
    timeout: int = 120,
) -> tuple[int, dict[str, object]]:
    """Upload one run-owned text document through the supported API."""
    boundary = f"----riai-e2e-{uuid.uuid4().hex}"
    chunks = [
        f"--{boundary}\r\n".encode(),
        (
            'Content-Disposition: form-data; name="source_id"\r\n\r\n'
            f"{source_id}\r\n"
        ).encode(),
        f"--{boundary}\r\n".encode(),
        (
            'Content-Disposition: form-data; name="files"; '
            f'filename="{filename}"\r\n'
        ).encode(),
        b"Content-Type: text/plain; charset=utf-8\r\n\r\n",
        content,
        b"\r\n",
        f"--{boundary}--\r\n".encode(),
    ]
    request_body = b"".join(chunks)
    request = Request(
        f"{E2E_API_BASE_URL.rstrip('/')}/{E2E_INGESTION_PATH.lstrip('/')}",
        data=request_body,
        headers={
            "Authorization": f"Bearer {token}",
            "tenant-id": tenant,
            "classification-context": context,
            "language": language,
            "x-productCaller": "enterprise-memory-integration-test",
            "x-transactionId": str(uuid.uuid4()),
            "trace-id": str(uuid.uuid4()),
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Accept": "application/json",
        },
        method="POST",
    )
    try:
        with urlopen(request, timeout=timeout) as response:
            return int(response.status), _decode_api_payload(response.read())
    except HTTPError as exc:
        return int(exc.code), _decode_api_payload(exc.read())


def _ingestion_state(payload: dict[str, object]) -> str:
    """Normalize initial and status-response shapes to one state."""
    direct = str(
        payload.get("ingestion_status") or payload.get("status") or ""
    ).upper()
    if direct in {"COMPLETED", "FAILED", "PENDING"}:
        return direct
    failed = int(payload.get("failed_count") or 0)
    pending = int(payload.get("pending_count") or 0)
    completed = int(payload.get("completed_count") or 0)
    total = int(payload.get("total_documents") or 0)
    if failed:
        return "FAILED"
    if total and completed >= total and not pending:
        return "COMPLETED"
    documents = payload.get("documents")
    if isinstance(documents, list):
        states = {
            str(document.get("status") or "").upper()
            for document in documents
            if isinstance(document, dict)
        }
        if "FAILED" in states:
            return "FAILED"
        if states and states == {"COMPLETED"}:
            return "COMPLETED"
    return "PENDING"


def _document_evidence(
    payload: dict[str, object],
) -> list[dict[str, object]]:
    """Keep useful document fields while excluding presigned URLs."""
    documents = payload.get("documents")
    if not isinstance(documents, list):
        return []
    allowed = (
        "document_id",
        "filename",
        "status",
        "source_id",
        "collection_name",
        "minio_path",
        "kafka_published",
        "chunks_count",
        "error_message",
    )
    return [
        {
            key: document.get(key)
            for key in allowed
            if document.get(key) is not None
        }
        for document in documents
        if isinstance(document, dict)
    ]


def _capture_e2e_topic_offsets(
    args: argparse.Namespace,
) -> dict[str, object]:
    """Capture read-only per-partition offsets around the API POST."""
    broker, container = discover_kafka_broker(args.kafka_namespace)
    if not broker:
        return {"available": False, "partitions": {}, "total": None}
    kafka_bin = discover_kafka_bin(
        args.kafka_namespace, broker, container)
    result = get_kafka_topic_offsets(
        args.kafka_namespace,
        broker,
        container,
        kafka_bin,
        args.kafka_topic,
        "localhost:9092",
    )
    partitions = {
        str(item["partition"]): int(item["log_end_offset"])
        for item in result.get("partitions", [])
        if isinstance(item, dict)
    }
    return {
        "available": bool(result.get("available")),
        "partitions": partitions,
        "total": sum(partitions.values()) if partitions else None,
    }


def _append_run_resource(
    rpt: ValidationReport,
    resource_type: str,
    name: str,
    run_id: str,
) -> None:
    """Record a resource once for later manual/scheduled cleanup."""
    if not name:
        return
    resource = {"type": resource_type, "name": name, "run_id": run_id}
    if resource not in rpt.created_resources:
        rpt.created_resources.append(resource)


def _write_cleanup_pending_artifacts(
    rpt: ValidationReport,
    out: Path,
    *,
    reason: str,
) -> None:
    """Persist ownership immediately; cleanup is intentionally deferred."""
    rpt.cleanup_manifest = [
        {
            **resource,
            "cleanup_status": "PENDING",
        }
        for resource in rpt.created_resources
    ]
    _w(
        out,
        "created-resource-manifest.json",
        json.dumps(rpt.created_resources, indent=2),
    )
    _w(
        out,
        "cleanup-manifest.json",
        json.dumps(
            {
                "status": "PENDING",
                "reason": reason,
                "scheduled_project_ttl_days": 90,
                "minio_cleanup_verified": False,
                "resources": rpt.cleanup_manifest,
            },
            indent=2,
        ),
    )
    rpt.raw_files["created-resource-manifest.json"] = "collected"
    rpt.raw_files["cleanup-manifest.json"] = "collected"


def _discover_ready_em_app_pod(
    namespace: str,
) -> tuple[str, str, str]:
    """Find a running, ready Enterprise Memory app container."""
    result = run_kubectl(
        "get", "pods", "-n", namespace, "-o", "json", timeout=30)
    if result.returncode != 0:
        return "", "", _safe(result.stderr or "kubectl get pods failed")
    try:
        payload = json.loads(result.stdout or "{}")
    except json.JSONDecodeError as exc:
        return "", "", f"invalid pod JSON: {exc}"

    candidates: list[tuple[str, str]] = []
    for item in payload.get("items", []):
        metadata = item.get("metadata") or {}
        status = item.get("status") or {}
        spec = item.get("spec") or {}
        name = str(metadata.get("name") or "")
        if (
            not name.startswith("enterprise-memory-app-")
            or metadata.get("deletionTimestamp")
            or status.get("phase") != "Running"
        ):
            continue
        ready = {
            str(entry.get("name")): bool(entry.get("ready"))
            for entry in status.get("containerStatuses", [])
            if isinstance(entry, dict)
        }
        containers = [
            str(entry.get("name"))
            for entry in spec.get("containers", [])
            if isinstance(entry, dict) and entry.get("name")
        ]
        container = "app" if "app" in containers else (
            containers[0] if containers else "")
        if container and ready.get(container):
            candidates.append((name, container))
    if not candidates:
        return "", "", (
            "no running and ready enterprise-memory-app container found")
    pod, container = sorted(candidates)[0]
    return pod, container, ""


def _build_internal_em_script(config: dict[str, object]) -> str:
    """Build the in-pod business-flow diagnostic without embedding secrets."""
    config_b64 = base64.b64encode(
        json.dumps(config).encode("utf-8")).decode("ascii")
    return (
        "import asyncio,base64,io,json,time,traceback\n"
        f"CONFIG=json.loads(base64.b64decode({config_b64!r}))\n"
        + r'''
from fastapi import BackgroundTasks, HTTPException, UploadFile
from src.reinvention_ai_auth_shim.models import TokenClaims
from src.reinvention_ai_enterprise_memory.app import (
    create_ingestion,
    get_ingestion_status,
    initialize_project,
    retrieve_documents,
)
from src.reinvention_ai_enterprise_memory.models.project import ProjectInitRequest
from src.reinvention_ai_enterprise_memory.models.retrieval import RetrievalRequest

PREFIX = "__EM_INTERNAL_RESULT__="

def dump(value):
    if hasattr(value, "model_dump"):
        return value.model_dump(mode="json")
    if isinstance(value, dict):
        return value
    return json.loads(json.dumps(value, default=str))

def ingestion_state(payload):
    raw = payload.get("ingestion_status") or payload.get("status") or ""
    state = str(getattr(raw, "value", raw)).upper()
    if state in {"COMPLETED", "FAILED", "PENDING"}:
        return state
    documents = payload.get("documents") or []
    states = {
        str(getattr(item.get("status"), "value", item.get("status"))).upper()
        for item in documents if isinstance(item, dict)
    }
    if states and states <= {"COMPLETED"}:
        return "COMPLETED"
    if "FAILED" in states:
        return "FAILED"
    return "PENDING"

async def run():
    run_id = CONFIG["run_id"]
    marker = CONFIG["marker"]
    tenant = CONFIG["tenant"]
    context = CONFIG["context"]
    language = CONFIG["language"]
    headers = {
        "tenant_id": tenant,
        "classification_context": context,
        "language": language,
        "trace_id": run_id,
        "product_caller": "em-internal-diagnostic",
        "transaction_id": run_id,
    }
    claims = TokenClaims(
        realm_id="riai-sec",
        user_id="em-internal-diagnostic",
        raw={"sub": "em-internal-diagnostic"},
    )
    result = {
        "run_id": run_id,
        "marker": marker,
        "execution_boundary": "inside_enterprise_memory_app_pod",
        "external_api_authentication": "NOT_TESTED",
        "functional_flow": "FAILED",
    }
    try:
        project = await initialize_project(
            request=ProjectInitRequest(
                project_name="RIAI Internal Diagnostic " + run_id.replace("-", "")[:12],
                description="Temporary devops11 internal integration diagnostic " + run_id,
                embedding_dimension=1024,
            ),
            authorization=claims,
            tenant_id=tenant,
            classification_context=context,
            language=language,
            trace_id=run_id,
            x_product_caller=None,
            x_transaction_id=None,
        )
        result["project"] = dump(project)
        project_id = result["project"].get("project_id")
        collection = result["project"].get("milvus_collection_name")
        if not project_id or not collection:
            raise RuntimeError("project init omitted project_id or collection")

        content = (
            marker + "\n"
            "This temporary document verifies Enterprise Memory business logic, "
            "Kafka consumer processing, Milvus persistence, and retrieval."
        ).encode("utf-8")
        upload = UploadFile(
            file=io.BytesIO(content),
            filename="riai-internal-diagnostic-" + run_id + ".txt",
        )
        try:
            ingestion = await create_ingestion(
                background_tasks=BackgroundTasks(),
                files=[upload],
                headers=headers,
                authorization=claims,
                ingestion_id=None,
                document_id=None,
                document_list=None,
                source_id=project_id,
                batch_mode=True,
            )
        finally:
            await upload.close()
        result["ingestion_initial"] = dump(ingestion)
        ingestion_id = result["ingestion_initial"].get("ingestion_id")
        if not ingestion_id:
            raise RuntimeError("internal ingestion omitted ingestion_id")

        deadline = time.monotonic() + int(CONFIG["max_wait"])
        final = result["ingestion_initial"]
        state = ingestion_state(final)
        while state == "PENDING" and time.monotonic() < deadline:
            await asyncio.sleep(5)
            final = dump(await get_ingestion_status(
                ingestion_id=ingestion_id,
                headers=headers,
                authorization=claims,
                version=None,
            ))
            state = ingestion_state(final)
        result["ingestion_final"] = final
        result["ingestion_state"] = state
        if state != "COMPLETED":
            raise RuntimeError("ingestion did not complete; final state=" + state)

        retrieval = await retrieve_documents(
            request=RetrievalRequest(
                search_query=marker,
                ingestion_id=ingestion_id,
                source_id=project_id,
                chunk_limit=10,
                filter_criteria={"similarity_percentage": 0},
            ),
            background_tasks=BackgroundTasks(),
            headers=headers,
            authorization=claims,
        )
        result["retrieval"] = dump(retrieval)
        chunks = result["retrieval"].get("chunks") or []
        result["matching_ingestion_chunks"] = sum(
            1 for chunk in chunks
            if isinstance(chunk, dict)
            and str(chunk.get("ingestion_id") or "") == str(ingestion_id)
        )
        if result["matching_ingestion_chunks"] < 1:
            raise RuntimeError(
                "internal retrieval did not return the ingested document")
        result["functional_flow"] = "PASSED"
    except Exception as exc:
        result["error_type"] = type(exc).__name__
        result["error"] = str(getattr(exc, "detail", exc))
        if isinstance(exc, HTTPException):
            result["http_status"] = exc.status_code
    print(PREFIX + json.dumps(result, default=str, separators=(",", ":")))
    return 0 if result["functional_flow"] == "PASSED" else 2

raise SystemExit(asyncio.run(run()))
'''
    )


def _run_internal_em_business_flow(
    args: argparse.Namespace,
    *,
    run_id: str,
    marker: str,
) -> tuple[dict[str, object], str]:
    """Execute the deployed EM route functions inside the ready app pod."""
    pod, container, discovery_error = _discover_ready_em_app_pod(
        args.enterprise_memory_namespace)
    if discovery_error:
        return {}, discovery_error
    script = _build_internal_em_script({
        "run_id": run_id,
        "marker": marker,
        "tenant": args.test_tenant or E2E_TEST_TENANT,
        "context": args.test_context or E2E_TEST_CONTEXT,
        "language": args.test_language or E2E_TEST_LANGUAGE,
        "max_wait": max(1, int(args.write_max_wait)),
    })
    encoded = base64.b64encode(script.encode("utf-8")).decode("ascii")
    command = (
        "python -c \"import base64;"
        f"exec(base64.b64decode('{encoded}'))\""
    )
    result = kubectl_exec(
        args.enterprise_memory_namespace,
        pod,
        command,
        container=container,
        timeout=max(300, int(args.write_max_wait) + 240),
    )
    for line in reversed((result.stdout or "").splitlines()):
        if line.startswith(INTERNAL_RESULT_PREFIX):
            try:
                payload = json.loads(
                    line[len(INTERNAL_RESULT_PREFIX):])
            except json.JSONDecodeError as exc:
                return {}, f"invalid internal result JSON: {exc}"
            payload["pod"] = pod
            payload["container"] = container
            if result.returncode != 0 and not payload.get("error"):
                payload["error"] = _safe(
                    result.stderr or f"kubectl exec exited {result.returncode}")
            return payload, ""
    return {}, _safe(
        result.stderr
        or result.stdout
        or f"internal kubectl exec exited {result.returncode}"
    )


def _set_e2e_contract_metrics(
    rpt: ValidationReport,
    args: argparse.Namespace,
    *,
    token_available: bool,
) -> None:
    """Attach the locally and operationally discovered API contract."""
    rpt.metrics["enterprise_memory_e2e_contract"] = {
        "api_base_url": E2E_API_BASE_URL,
        "project_init": f"POST {E2E_PROJECT_INIT_PATH}",
        "ingestion": f"POST {E2E_INGESTION_PATH}",
        "status": f"GET {E2E_STATUS_PATH}",
        "retrieval": f"POST {E2E_RETRIEVAL_PATH}",
        "tenant": args.test_tenant or E2E_TEST_TENANT,
        "classification_context": args.test_context or E2E_TEST_CONTEXT,
        "language": args.test_language or E2E_TEST_LANGUAGE,
        "tenant_registration_verified": True,
        "tenant_source": "deployed devops11 em_tenant_configs table",
        "embedding_model_id": E2E_TEST_EMBEDDING_MODEL,
        "authentication": (
            "short-lived caller-supplied token with the Enterprise Memory "
            "audience; this optional external API path is not used by the "
            "internal workflow"
        ),
        "deployed_keycloak_client_id": E2E_REQUIRED_AUDIENCE,
        "required_token_audience": E2E_REQUIRED_AUDIENCE,
        "service_token_exchange_available": token_available,
        "auth_token_configured": token_available,
        "deployed_embedding_dimension": 1024,
        "collection_routing": (
            "project_id returned by project init is passed as multipart "
            "source_id, routing ingestion to a dedicated project collection"
        ),
        "cleanup": (
            "Cleanup is deliberately pending for this temporary diagnostic. "
            "Project TTL purge is configured, but immediate ingestion and "
            "verified MinIO cleanup are unsupported."
        ),
        "deployed_project_ttl_days": 90,
    }


def _run_external_api_flow_if_token_supplied(
    rpt: ValidationReport, args: argparse.Namespace, out: Path,
) -> int:
    """Run one explicitly approved devops11 diagnostic with deferred cleanup."""
    sec = "External Enterprise Memory API"
    raw_token = os.getenv(E2E_AUTH_TOKEN_ENV, "")
    token = _normalize_bearer_token(raw_token)
    token_available = bool(token)
    _set_e2e_contract_metrics(
        rpt, args, token_available=token_available)

    blockers: list[str] = []
    if not token_available:
        auth_diagnostic = os.getenv(E2E_AUTH_DIAGNOSTIC_ENV, "").strip()
        auth_reasons = {
            "integration_hub_pod_missing": (
                "the previously attempted service-token source was not found"
            ),
            "service_token_exchange_failed": (
                "the previously attempted service identity could not exchange "
                "its short-lived token for Enterprise Memory"
            ),
            "service_token_audience_missing": (
                "the exchanged service token does not contain required "
                f"audience {E2E_REQUIRED_AUDIENCE}"
            ),
        }
        blockers.append(auth_reasons.get(
            auth_diagnostic,
            "automatic Enterprise Memory service authentication did not "
            "provide an API token",
        ))
    if not getattr(args, "allow_cleanup_pending", False):
        blockers.append(
            "--allow-cleanup-pending was not supplied; immediate complete "
            "Enterprise Memory cleanup is unavailable"
        )
    if blockers:
        reason = "BLOCKED before API POST: " + "; ".join(blockers)
        rpt.add(sec, CRITICAL, reason)
        rpt.add(
            "Cleanup result", NOT_CHECKED,
            "No mutation attempted; no run-created resources require cleanup")
        _w(out, "created-resource-manifest.json", "[]\n")
        _w(out, "cleanup-manifest.json", json.dumps({
            "status": "NOT_APPLICABLE",
            "reason": "mutation blocked before resource creation",
            "resources": [],
        }, indent=2))
        rpt.raw_files["created-resource-manifest.json"] = "collected"
        rpt.raw_files["cleanup-manifest.json"] = "collected"
        return 2

    tenant = args.test_tenant or E2E_TEST_TENANT
    context = args.test_context or E2E_TEST_CONTEXT
    language = args.test_language or E2E_TEST_LANGUAGE
    run_id = (args.run_id or str(uuid.uuid4())).strip()
    marker = f"enterprise-memory-diagnostic-{run_id}"
    cleanup_reason = (
        "Temporary devops11 diagnostic was explicitly allowed to leave "
        "run-owned data for scheduled or manually approved cleanup."
    )
    evidence: dict[str, object] = {
        "run_id": run_id,
        "marker": marker,
        "functional_flow": "NOT_RUN",
        "cleanup": "PENDING",
    }

    # Authentication is proven with a read-only request before the first POST.
    try:
        auth_status, auth_payload = _api_json_request(
            "GET",
            E2E_STATUS_PATH.format(
                ingestion_id="00000000-0000-0000-0000-000000000000"),
            token=token,
            tenant=tenant,
            context=context,
            language=language,
            timeout=30,
        )
    except (URLError, TimeoutError, OSError) as exc:
        rpt.add(sec, CRITICAL, "Authentication preflight was unreachable",
                _safe(str(exc)))
        _write_cleanup_pending_artifacts(
            rpt, out, reason="No mutation attempted; API preflight failed.")
        return 2
    evidence["authentication_preflight"] = {
        "http_status": auth_status,
        "accepted": auth_status not in {401, 403},
        "detail": auth_payload.get("detail"),
    }
    if auth_status in {401, 403}:
        rpt.add(
            sec, CRITICAL,
            f"EM-scoped token was rejected with HTTP {auth_status}",
            _safe(str(auth_payload.get("detail", ""))),
        )
        _write_cleanup_pending_artifacts(
            rpt, out, reason="No mutation attempted; token was rejected.")
        _w(out, "enterprise-memory-e2e-evidence.json",
           json.dumps(evidence, indent=2))
        rpt.raw_files["enterprise-memory-e2e-evidence.json"] = "collected"
        return 2
    rpt.add(sec, OK, f"Authentication preflight accepted (HTTP {auth_status})")

    try:
        project_status, project_payload = _api_json_request(
            "POST",
            E2E_PROJECT_INIT_PATH,
            token=token,
            tenant=tenant,
            context=context,
            language=language,
            body={
                "project_name": (
                    f"RIAI Diagnostic {run_id.replace('-', '')[:12]}"),
                "description": (
                    f"Temporary devops11 integration test {run_id}"),
                "embedding_dimension": 1024,
            },
            timeout=90,
        )
        evidence["project_init"] = {
            "http_status": project_status,
            "project_id": project_payload.get("project_id"),
            "collection_name": project_payload.get(
                "milvus_collection_name"),
            "status": project_payload.get("status"),
            "detail": project_payload.get("detail"),
        }
        if project_status not in {200, 201}:
            raise RuntimeError(
                f"project init returned HTTP {project_status}: "
                f"{project_payload.get('detail')}")
        project_id = str(project_payload.get("project_id") or "")
        collection = str(
            project_payload.get("milvus_collection_name") or "")
        if not project_id or not collection:
            raise RuntimeError(
                "project init response omitted project_id or collection")
        _append_run_resource(rpt, "enterprise_memory_project",
                             project_id, run_id)
        _append_run_resource(rpt, "milvus_collection",
                             collection, run_id)
        _write_cleanup_pending_artifacts(
            rpt, out, reason=cleanup_reason)

        offsets_before = _capture_e2e_topic_offsets(args)
        evidence["kafka_offsets_before"] = offsets_before
        filename = f"riai-diagnostic-{run_id}.txt"
        content = (
            f"{marker}\n"
            "This temporary document verifies the Enterprise Memory API, "
            "Kafka consumer, Milvus vector storage, and semantic retrieval."
        ).encode("utf-8")
        ingestion_status, ingestion_payload = _api_multipart_ingestion(
            token=token,
            tenant=tenant,
            context=context,
            language=language,
            source_id=project_id,
            filename=filename,
            content=content,
        )
        ingestion_id = str(ingestion_payload.get("ingestion_id") or "")
        evidence["ingestion_post"] = {
            "http_status": ingestion_status,
            "ingestion_id": ingestion_id,
            "state": _ingestion_state(ingestion_payload),
            "source_id": ingestion_payload.get("source_id"),
            "collection_name": ingestion_payload.get("collection_name"),
            "documents": _document_evidence(ingestion_payload),
            "detail": ingestion_payload.get("detail"),
        }
        if ingestion_status not in {200, 201, 202} or not ingestion_id:
            raise RuntimeError(
                f"ingestion returned HTTP {ingestion_status}: "
                f"{ingestion_payload.get('detail')}")
        _append_run_resource(
            rpt, "enterprise_memory_ingestion", ingestion_id, run_id)
        _append_run_resource(
            rpt, "kafka_event", f"{args.kafka_topic}:{ingestion_id}", run_id)
        _write_cleanup_pending_artifacts(
            rpt, out, reason=cleanup_reason)

        deadline = time.monotonic() + max(1, args.write_max_wait)
        final_payload = ingestion_payload
        state = _ingestion_state(final_payload)
        while state == "PENDING" and time.monotonic() < deadline:
            time.sleep(WRITE_POLL_INTERVAL)
            poll_status, poll_payload = _api_json_request(
                "GET",
                E2E_STATUS_PATH.format(ingestion_id=ingestion_id),
                token=token,
                tenant=tenant,
                context=context,
                language=language,
                timeout=30,
            )
            if poll_status != 200:
                evidence["last_poll_error"] = {
                    "http_status": poll_status,
                    "detail": poll_payload.get("detail"),
                }
                continue
            final_payload = poll_payload
            state = _ingestion_state(final_payload)
        documents = _document_evidence(final_payload)
        evidence["ingestion_final"] = {
            "state": state,
            "completed_count": final_payload.get("completed_count"),
            "failed_count": final_payload.get("failed_count"),
            "pending_count": final_payload.get("pending_count"),
            "source_id": final_payload.get("source_id"),
            "collection_name": final_payload.get("collection_name"),
            "documents": documents,
        }
        for document in documents:
            minio_path = str(document.get("minio_path") or "")
            if minio_path:
                _append_run_resource(
                    rpt, "minio_object", minio_path, run_id)
        _write_cleanup_pending_artifacts(
            rpt, out, reason=cleanup_reason)
        if state != "COMPLETED":
            raise RuntimeError(
                f"ingestion did not complete; final state={state}")

        offsets_after = _capture_e2e_topic_offsets(args)
        evidence["kafka_offsets_after"] = offsets_after
        before_total = offsets_before.get("total")
        after_total = offsets_after.get("total")
        offset_delta = (
            int(after_total) - int(before_total)
            if isinstance(before_total, int)
            and isinstance(after_total, int)
            else None
        )
        kafka_published = any(
            bool(document.get("kafka_published"))
            for document in documents
        ) or any(
            bool(document.get("kafka_published"))
            for document in _document_evidence(ingestion_payload)
        )
        correlated_logs = ""
        for pod in get_pods(args.enterprise_memory_namespace):
            if "enterprise-memory" not in pod or "purge" in pod:
                continue
            logs = get_logs(
                args.enterprise_memory_namespace,
                pod,
                tail=max(args.tail, 500),
                since=args.since,
            )
            match = search_log_lines(
                logs, [ingestion_id, project_id], max_lines=100)
            if match:
                correlated_logs += f"=== {pod} ===\n{match}\n"
        if correlated_logs:
            _w(out, "enterprise-memory-correlated-logs.txt",
               correlated_logs)
            rpt.raw_files[
                "enterprise-memory-correlated-logs.txt"] = "collected"
        evidence["kafka"] = {
            "published_by_api": kafka_published,
            "topic_offset_delta": offset_delta,
            "consumer_log_correlation": bool(correlated_logs),
            "consumer_completed_ingestion": state == "COMPLETED",
        }
        kafka_verified = bool(
            kafka_published
            and state == "COMPLETED"
            and (
                (offset_delta is not None and offset_delta > 0)
                or bool(correlated_logs)
            )
        )
        rpt.add(
            sec,
            OK if kafka_verified else CRITICAL,
            "Kafka publish and consumer processing verified"
            if kafka_verified
            else "Kafka evidence was incomplete",
            f"published={kafka_published}; offset_delta={offset_delta}; "
            f"correlated_logs={bool(correlated_logs)}",
        )

        em_pods = [
            pod for pod in get_pods(args.enterprise_memory_namespace)
            if "enterprise-memory" in pod and "purge" not in pod
        ]
        milvus_found = False
        milvus_error = "no Enterprise Memory pod available"
        milvus_count = None
        if em_pods:
            for _ in range(6):
                milvus_found, milvus_error = milvus_search_in_pod(
                    args.milvus_namespace,
                    args.enterprise_memory_namespace,
                    em_pods[0],
                    collection,
                    ingestion_id,
                )
                milvus_count = milvus_count_in_pod(
                    args.milvus_namespace,
                    args.enterprise_memory_namespace,
                    em_pods[0],
                    collection,
                )
                if milvus_found:
                    break
                time.sleep(WRITE_POLL_INTERVAL)
        evidence["milvus"] = {
            "collection": collection,
            "ingestion_id_found": milvus_found,
            "row_count": milvus_count,
            "error": milvus_error or None,
        }
        rpt.add(
            sec,
            OK if milvus_found else CRITICAL,
            "Ingestion entities found in the dedicated Milvus collection"
            if milvus_found
            else "Ingestion entities were not found in Milvus",
            milvus_error,
        )

        retrieval_status, retrieval_payload = _api_json_request(
            "POST",
            E2E_RETRIEVAL_PATH,
            token=token,
            tenant=tenant,
            context=context,
            language=language,
            body={
                "search_query": marker,
                "ingestion_id": ingestion_id,
                "source_id": project_id,
                "chunk_limit": 10,
                "filter_criteria": {"similarity_percentage": 0},
            },
            timeout=120,
        )
        chunks = retrieval_payload.get("chunks")
        chunks = chunks if isinstance(chunks, list) else []
        matching_chunks = [
            chunk for chunk in chunks
            if isinstance(chunk, dict)
            and str(chunk.get("ingestion_id") or "") == ingestion_id
        ]
        evidence["retrieval"] = {
            "http_status": retrieval_status,
            "total_results": retrieval_payload.get("total_results"),
            "matching_ingestion_chunks": len(matching_chunks),
            "ingestion_ids": sorted({
                str(chunk.get("ingestion_id"))
                for chunk in chunks
                if isinstance(chunk, dict) and chunk.get("ingestion_id")
            }),
            "detail": retrieval_payload.get("detail"),
        }
        retrieval_verified = (
            retrieval_status == 200 and bool(matching_chunks))
        rpt.add(
            sec,
            OK if retrieval_verified else CRITICAL,
            "Enterprise Memory retrieval returned the ingested document"
            if retrieval_verified
            else "Retrieval did not return the ingested document",
            f"http_status={retrieval_status}; "
            f"matching_chunks={len(matching_chunks)}",
        )

        functional_passed = (
            state == "COMPLETED"
            and kafka_verified
            and milvus_found
            and retrieval_verified
        )
        evidence["functional_flow"] = (
            "PASSED" if functional_passed else "FAILED")
        _w(out, "enterprise-memory-e2e-evidence.json",
           json.dumps(evidence, indent=2))
        rpt.raw_files["enterprise-memory-e2e-evidence.json"] = "collected"
        _write_cleanup_pending_artifacts(
            rpt, out, reason=cleanup_reason)
        rpt.add(
            "Cleanup result", WARNING,
            "CLEANUP PENDING: run-owned Enterprise Memory data was retained",
            "See created-resource-manifest.json. Project TTL is 90 days; "
            "immediate MinIO cleanup is not verified.",
        )
        if functional_passed:
            rpt.add(
                sec, WARNING,
                "FUNCTIONAL FLOW PASSED / CLEANUP PENDING",
                f"project_id={project_id}; ingestion_id={ingestion_id}; "
                f"collection={collection}",
            )
            return 1
        rpt.add(sec, CRITICAL, "Functional flow failed")
        return 2
    except (RuntimeError, URLError, TimeoutError, OSError, ValueError) as exc:
        evidence["functional_flow"] = "FAILED"
        evidence["error"] = _safe(str(exc))
        _w(out, "enterprise-memory-e2e-evidence.json",
           json.dumps(evidence, indent=2))
        rpt.raw_files["enterprise-memory-e2e-evidence.json"] = "collected"
        _write_cleanup_pending_artifacts(
            rpt, out, reason=cleanup_reason)
        rpt.add(sec, CRITICAL, "Enterprise Memory diagnostic failed",
                _safe(str(exc)))
        rpt.add(
            "Cleanup result",
            WARNING if rpt.created_resources else NOT_APPLICABLE,
            "CLEANUP PENDING for resources created before the failure"
            if rpt.created_resources
            else "No run-owned resources were created",
        )
        return 2


def _set_internal_contract_metrics(
    rpt: ValidationReport,
    args: argparse.Namespace,
) -> None:
    """Describe exactly what the internal diagnostic covers and omits."""
    rpt.metrics["enterprise_memory_internal_test_contract"] = {
        "execution_boundary": "inside deployed Enterprise Memory app pod",
        "business_entrypoints": [
            "initialize_project",
            "create_ingestion",
            "get_ingestion_status",
            "retrieve_documents",
        ],
        "covered_flow": [
            "Enterprise Memory business logic",
            "project-scoped Milvus collection creation",
            "MinIO staging used by ingestion",
            "Kafka publish",
            "Enterprise Memory Kafka consumer processing",
            "embedding generation required by consumer",
            "Milvus entity persistence",
            "Enterprise Memory retrieval business logic",
        ],
        "external_api_authentication": "NOT_TESTED",
        "external_http_routing": "NOT_TESTED",
        "tenant": args.test_tenant or E2E_TEST_TENANT,
        "classification_context": args.test_context or E2E_TEST_CONTEXT,
        "language": args.test_language or E2E_TEST_LANGUAGE,
        "embedding_model_id": E2E_TEST_EMBEDDING_MODEL,
        "embedding_dimension": 1024,
        "required_external_token_audience": E2E_REQUIRED_AUDIENCE,
        "cleanup": "PENDING; deployed project TTL is 90 days",
    }
    rpt.metrics["external_api_blockers"] = [
        (
            "Enterprise Memory client-credentials tokens were issued with "
            "audience realm-management/account instead of "
            f"{E2E_REQUIRED_AUDIENCE}"
        ),
        (
            "The existing Integration Hub service identity could not exchange "
            "a token for the Enterprise Memory audience"
        ),
        (
            "The integration-hub-vs identity candidate could not be tested "
            "because its pod is in CrashLoopBackOff after a PostgreSQL "
            "connection timeout"
        ),
        (
            "No approved non-production CI identity for the Enterprise Memory "
            "audience is currently available to this workflow"
        ),
    ]


def run_internal_flow_if_enabled(
    rpt: ValidationReport,
    args: argparse.Namespace,
    out: Path,
) -> int:
    """Run EM business logic in-pod, then verify Kafka, Milvus and retrieval."""
    internal_sec = "Internal Enterprise Memory integration test"
    external_sec = "External Enterprise Memory API"
    _set_internal_contract_metrics(rpt, args)
    rpt.add(
        external_sec,
        WARNING,
        "NOT TESTED: external Enterprise Memory API authentication is blocked",
        "No approved workflow identity can currently obtain the required "
        f"{E2E_REQUIRED_AUDIENCE} audience. See external_api_blockers.",
    )

    if not getattr(args, "allow_cleanup_pending", False):
        rpt.add(
            internal_sec,
            CRITICAL,
            "BLOCKED before internal mutation: --allow-cleanup-pending was "
            "not supplied",
        )
        rpt.add(
            "Cleanup result",
            NOT_APPLICABLE,
            "No mutation attempted; no run-created resources require cleanup",
        )
        _w(out, "created-resource-manifest.json", "[]\n")
        _w(out, "cleanup-manifest.json", json.dumps({
            "status": "NOT_APPLICABLE",
            "reason": "mutation blocked before resource creation",
            "resources": [],
        }, indent=2))
        rpt.raw_files["created-resource-manifest.json"] = "collected"
        rpt.raw_files["cleanup-manifest.json"] = "collected"
        return 2

    run_id = (args.run_id or str(uuid.uuid4())).strip()
    marker = f"enterprise-memory-internal-diagnostic-{run_id}"
    cleanup_reason = (
        "Temporary devops11 internal diagnostic was explicitly allowed to "
        "leave run-owned data for the deployed 90-day project TTL or later "
        "manually approved cleanup."
    )
    evidence: dict[str, object] = {
        "run_id": run_id,
        "marker": marker,
        "external_api_authentication": "NOT_TESTED",
        "functional_flow": "NOT_RUN",
        "cleanup": "PENDING",
    }

    offsets_before = _capture_e2e_topic_offsets(args)
    evidence["kafka_offsets_before"] = offsets_before
    internal_payload, internal_error = _run_internal_em_business_flow(
        args, run_id=run_id, marker=marker)
    evidence["internal_business_flow"] = internal_payload

    project = internal_payload.get("project")
    project = project if isinstance(project, dict) else {}
    ingestion_initial = internal_payload.get("ingestion_initial")
    ingestion_initial = (
        ingestion_initial if isinstance(ingestion_initial, dict) else {})
    ingestion_final = internal_payload.get("ingestion_final")
    ingestion_final = (
        ingestion_final if isinstance(ingestion_final, dict)
        else ingestion_initial
    )
    retrieval = internal_payload.get("retrieval")
    retrieval = retrieval if isinstance(retrieval, dict) else {}

    project_id = str(project.get("project_id") or "")
    collection = str(project.get("milvus_collection_name") or "")
    ingestion_id = str(
        ingestion_initial.get("ingestion_id")
        or ingestion_final.get("ingestion_id")
        or ""
    )
    if project_id:
        _append_run_resource(
            rpt, "enterprise_memory_project", project_id, run_id)
    if collection:
        _append_run_resource(rpt, "milvus_collection", collection, run_id)
    if ingestion_id:
        _append_run_resource(
            rpt, "enterprise_memory_ingestion", ingestion_id, run_id)
        _append_run_resource(
            rpt, "kafka_event", f"{args.kafka_topic}:{ingestion_id}", run_id)

    documents = _document_evidence(ingestion_final)
    if not documents:
        documents = _document_evidence(ingestion_initial)
    for document in documents:
        minio_path = str(document.get("minio_path") or "")
        if minio_path:
            _append_run_resource(rpt, "minio_object", minio_path, run_id)
    _write_cleanup_pending_artifacts(rpt, out, reason=cleanup_reason)

    if internal_error or not internal_payload:
        evidence["functional_flow"] = "FAILED"
        evidence["error"] = internal_error or "no internal result returned"
        _w(out, "enterprise-memory-internal-evidence.json",
           json.dumps(evidence, indent=2))
        rpt.raw_files["enterprise-memory-internal-evidence.json"] = "collected"
        rpt.add(
            internal_sec,
            CRITICAL,
            "Internal Enterprise Memory business-flow execution failed",
            _safe(internal_error or "no structured result returned"),
        )
        rpt.add(
            "Cleanup result",
            WARNING if rpt.created_resources else NOT_APPLICABLE,
            "CLEANUP PENDING for resources created before the failure"
            if rpt.created_resources
            else "No run-owned resources were created",
        )
        return 2

    if internal_payload.get("functional_flow") != "PASSED":
        evidence["functional_flow"] = "FAILED"
        evidence["error"] = internal_payload.get(
            "error", "internal business flow failed")
        _w(out, "enterprise-memory-internal-evidence.json",
           json.dumps(evidence, indent=2))
        rpt.raw_files["enterprise-memory-internal-evidence.json"] = "collected"
        rpt.add(
            internal_sec,
            CRITICAL,
            "Internal Enterprise Memory business flow failed",
            _safe(str(evidence["error"])),
        )
        rpt.add(
            "Cleanup result",
            WARNING if rpt.created_resources else NOT_APPLICABLE,
            "CLEANUP PENDING for resources created before the failure"
            if rpt.created_resources
            else "No run-owned resources were created",
        )
        return 2

    state = _ingestion_state(ingestion_final)
    offsets_after = _capture_e2e_topic_offsets(args)
    evidence["kafka_offsets_after"] = offsets_after
    before_total = offsets_before.get("total")
    after_total = offsets_after.get("total")
    offset_delta = (
        int(after_total) - int(before_total)
        if isinstance(before_total, int) and isinstance(after_total, int)
        else None
    )
    kafka_published = any(
        bool(document.get("kafka_published"))
        for document in documents
    ) or any(
        bool(document.get("kafka_published"))
        for document in _document_evidence(ingestion_initial)
    )
    correlated_logs = ""
    for pod in get_pods(args.enterprise_memory_namespace):
        if "enterprise-memory" not in pod or "purge" in pod:
            continue
        logs = get_logs(
            args.enterprise_memory_namespace,
            pod,
            tail=max(args.tail, 500),
            since=args.since,
        )
        match = search_log_lines(
            logs, [ingestion_id, project_id], max_lines=100)
        if match:
            correlated_logs += f"=== {pod} ===\n{match}\n"
    if correlated_logs:
        _w(out, "enterprise-memory-correlated-logs.txt", correlated_logs)
        rpt.raw_files["enterprise-memory-correlated-logs.txt"] = "collected"
    kafka_verified = bool(
        kafka_published
        and state == "COMPLETED"
        and (
            (offset_delta is not None and offset_delta > 0)
            or bool(correlated_logs)
        )
    )
    evidence["kafka"] = {
        "published_by_enterprise_memory": kafka_published,
        "topic_offset_delta": offset_delta,
        "consumer_log_correlation": bool(correlated_logs),
        "consumer_completed_ingestion": state == "COMPLETED",
    }
    rpt.add(
        internal_sec,
        OK if kafka_verified else CRITICAL,
        "Kafka publish and Enterprise Memory consumer processing verified"
        if kafka_verified
        else "Kafka evidence was incomplete",
        f"published={kafka_published}; offset_delta={offset_delta}; "
        f"correlated_logs={bool(correlated_logs)}",
    )

    em_pods = [
        pod for pod in get_pods(args.enterprise_memory_namespace)
        if "enterprise-memory" in pod and "purge" not in pod
    ]
    milvus_found = False
    milvus_error = "no Enterprise Memory pod available"
    milvus_count = None
    if em_pods and collection and ingestion_id:
        for _ in range(6):
            milvus_found, milvus_error = milvus_search_in_pod(
                args.milvus_namespace,
                args.enterprise_memory_namespace,
                em_pods[0],
                collection,
                ingestion_id,
            )
            milvus_count = milvus_count_in_pod(
                args.milvus_namespace,
                args.enterprise_memory_namespace,
                em_pods[0],
                collection,
            )
            if milvus_found:
                break
            time.sleep(WRITE_POLL_INTERVAL)
    evidence["milvus"] = {
        "collection": collection,
        "ingestion_id_found": milvus_found,
        "row_count": milvus_count,
        "error": milvus_error or None,
    }
    rpt.add(
        internal_sec,
        OK if milvus_found else CRITICAL,
        "Ingestion entities found in the dedicated Milvus collection"
        if milvus_found
        else "Ingestion entities were not found in Milvus",
        milvus_error,
    )

    chunks = retrieval.get("chunks")
    chunks = chunks if isinstance(chunks, list) else []
    matching_chunks = [
        chunk for chunk in chunks
        if isinstance(chunk, dict)
        and str(chunk.get("ingestion_id") or "") == ingestion_id
    ]
    retrieval_verified = bool(matching_chunks)
    evidence["retrieval"] = {
        "total_results": retrieval.get("total_results"),
        "matching_ingestion_chunks": len(matching_chunks),
        "business_function": "retrieve_documents",
        "external_http_api_used": False,
    }
    rpt.add(
        internal_sec,
        OK if retrieval_verified else CRITICAL,
        "Internal Enterprise Memory retrieval returned the ingested document"
        if retrieval_verified
        else "Internal retrieval did not return the ingested document",
        f"matching_chunks={len(matching_chunks)}",
    )

    functional_passed = (
        state == "COMPLETED"
        and kafka_verified
        and milvus_found
        and retrieval_verified
    )
    evidence["functional_flow"] = (
        "PASSED" if functional_passed else "FAILED")
    _w(out, "enterprise-memory-internal-evidence.json",
       json.dumps(evidence, indent=2))
    rpt.raw_files["enterprise-memory-internal-evidence.json"] = "collected"
    _write_cleanup_pending_artifacts(rpt, out, reason=cleanup_reason)
    rpt.add(
        "Cleanup result",
        WARNING,
        "CLEANUP PENDING: run-owned Enterprise Memory data was retained",
        "See created-resource-manifest.json. Project TTL is 90 days; "
        "immediate complete cleanup is not verified.",
    )
    if functional_passed:
        rpt.add(
            internal_sec,
            OK,
            "INTERNAL FUNCTIONAL FLOW PASSED",
            f"project_id={project_id}; ingestion_id={ingestion_id}; "
            f"collection={collection}",
        )
        return 1
    rpt.add(internal_sec, CRITICAL, "Internal functional flow failed")
    return 2


def _obsolete_direct_kafka_write_flow_removed() -> None:
    """The unsafe direct-Kafka implementation was intentionally deleted."""
    return None

# ============================================================================
# Report Generation
# ============================================================================
REPORT_SECTION_ORDER: Final[tuple[str, ...]] = (
    "Safety and identity",
    "Component readiness",
    "Reusable component behavioral tests",
    "Isolated Kafka and Milvus infrastructure test",
    "External Enterprise Memory API",
    "Internal Enterprise Memory integration test",
    "Kafka declarative drift",
    "Observability warnings",
    "Cleanup result",
)


def finalize_report_sections(rpt: ValidationReport) -> None:
    """Populate the stable integration-report section contract."""
    readiness_sections = (
        "Kubernetes", "EM Config", "Kafka", "Milvus Runtime",
        "Milvus Pulsar", "AWS S3", "EBS Snapshots", "AWS Backup",
        "K8s Backup",
    )
    priority = {
        OK: 0, NOT_APPLICABLE: 0, NOT_CHECKED: 1, WARNING: 2, CRITICAL: 3}
    readiness = max(
        (rpt.status_summary.get(name, NOT_CHECKED)
         for name in readiness_sections),
        key=lambda value: priority.get(value, 1),
    )
    if "Component readiness" not in rpt.status_summary:
        component_test_status = rpt.status_summary.get(
            "Reusable component behavioral tests")
        if component_test_status is not None:
            rpt.add(
                "Component readiness", component_test_status,
                "Derived from the selected MinIO, Milvus, LiteLLM and Redis "
                "data-behavior tests")
        elif "mutation_identity" in rpt.metrics:
            identity = rpt.metrics.get("mutation_identity")
            identity_allowed = (
                bool(identity.get("allowed"))
                if isinstance(identity, dict) else False
            )
            rpt.add(
                "Component readiness", NOT_CHECKED,
                "Component tests were not selected for this Enterprise "
                "Memory diagnostic"
                if identity_allowed
                else "Component tests did not run because the mutation "
                "safety gate did not allow execution")
        else:
            rpt.add(
                "Component readiness", readiness,
                "Aggregated from read-only Kubernetes, Kafka, Milvus and "
                "prerequisite diagnostics")
    if "Kafka declarative drift" not in rpt.status_summary:
        rpt.add(
            "Kafka declarative drift", NOT_CHECKED,
            "Reported independently; declarative drift is not a functional "
            "integration failure")
    if "Observability warnings" not in rpt.status_summary:
        rpt.add(
            "Observability warnings", NOT_CHECKED,
            "OTEL/DNS/log warnings are reported independently and are not a "
            "functional integration failure")
    for section in REPORT_SECTION_ORDER:
        rpt.status_summary.setdefault(section, NOT_CHECKED)


def write_summary(rpt: ValidationReport,
                  args: argparse.Namespace) -> str:
    """Generate summary.md content."""
    L: list[str] = []
    L.append("# EM / Kafka / Milvus Validation Report\n")
    L.append("## Environment & Context\n")
    L.append("| Field | Value |")
    L.append("|-------|-------|")
    L.append(f"| Environment | {rpt.environment} |")
    L.append(f"| Region | {rpt.region} |")
    L.append(f"| Cluster | {rpt.cluster_name or args.cluster_name} |")
    L.append(f"| Timestamp (UTC) | {rpt.timestamp} |")
    L.append(f"| kubectl context | {rpt.kubectl_context} |")
    L.append(f"| EM Namespace | {args.enterprise_memory_namespace} |")
    L.append(f"| Milvus Namespace | {args.milvus_namespace} |")
    L.append(f"| Kafka Namespace | {args.kafka_namespace} |")
    L.append(f"| **Overall Status** | **{rpt.overall_status}** |\n")
    if getattr(args, "run_component_tests", False):
        L.append(
            "> **Safety**: COMPONENT DATA TEST. Only run-owned MinIO, "
            "Milvus and Redis test data may be created; every created resource "
            "must be deleted and verified absent.\n"
        )
    elif getattr(args, "run_internal_flow", False):
        L.append(
            "> **Safety**: TEMPORARY DEVOPS11 INTERNAL ENTERPRISE MEMORY "
            "DIAGNOSTIC. Run-owned data may remain after the functional flow. "
            "External API authentication is not tested. The report must remain "
            "WARNING until cleanup is completed and verified.\n"
        )
    else:
        L.append(
            "> **Safety**: READ-ONLY validation. "
            "No resources were modified.\n"
        )

    L.append("## Section Status Summary\n")
    L.append("| Section | Status |")
    L.append("|---------|--------|")
    for s in REPORT_SECTION_ORDER:
        st = rpt.status_summary.get(s, NOT_CHECKED)
        L.append(f"| {s} | {st} |")
    L.append("")

    L.append("## Findings\n")
    L.append("| Section | Severity | Finding |")
    L.append("|---------|----------|---------|")
    for f in rpt.findings:
        L.append(f"| {f.section} | {f.severity} | {f.message} |")
    L.append("")

    L.append("## Key Metrics\n")
    L.append("| Metric | Value |")
    L.append("|--------|-------|")
    for k, v in sorted(rpt.metrics.items()):
        if isinstance(v, (dict, list)):
            L.append(f"| {k} | `{json.dumps(v, default=str)[:200]}` |")
        else:
            L.append(f"| {k} | {v} |")
    L.append("")

    L.append("## Known Gaps\n")
    L.append("- No complete backup/restore strategy in repo")
    L.append("- No visible AWS Backup for Milvus S3/EBS (env-specific)")
    L.append("- VolumeSnapshot/Velero not installed (env-specific)")
    L.append("- Restore test required in sandbox")
    L.append("- Cross-account backup: confirm with SRE/DevOps")
    L.append(
        "- External API/JWT validation is blocked until an approved CI "
        f"identity can obtain audience `{E2E_REQUIRED_AUDIENCE}`")
    L.append(
        "- Internal diagnostic bypasses HTTP routing and auth middleware by "
        "calling deployed EM business functions inside the app pod\n")

    L.append("## Output Artifacts\n")
    for fn in sorted(rpt.raw_files.keys()):
        L.append(f"- `{fn}`")
    L.append("")
    return "\n".join(L)


def write_artifacts(rpt: ValidationReport, args: argparse.Namespace,
                    out: Path) -> None:
    """Write summary.md, summary.json, and raw_outputs.txt."""
    finalize_report_sections(rpt)
    md = write_summary(rpt, args)
    _w(out, "summary.md", md)
    _w(out, "summary.json",
       json.dumps(rpt.to_dict(), indent=2, default=str))

    # raw_outputs.txt aggregate
    raw_lines = []
    for fn in sorted(rpt.raw_files.keys()):
        fp = out / fn
        if fp.exists():
            raw_lines.append(
                f"{'='*60}\n{fn}\n{'='*60}\n"
                f"{fp.read_text(encoding='utf-8', errors='replace')}\n")
    _w(out, "raw_outputs.txt", "\n".join(raw_lines))

    print(f"\n{'='*70}")
    print(f"  OVERALL STATUS: {rpt.overall_status}")
    if rpt.overall_reason:
        print(f"  Reason: {rpt.overall_reason}")
    print(f"  Section Summary:")
    for s, st in rpt.status_summary.items():
        icon = {OK: "[ok]", WARNING: "[!!]", CRITICAL: "[XX]",
                NOT_CHECKED: "[--]", NOT_APPLICABLE: "[na]"}.get(st, "[??]")
        print(f"    {icon} {s}: {st}")
    print(f"{'='*70}")
    print(f"  Reports: {out}")
    print(f"    summary.md / summary.json / raw_outputs.txt")
    print(f"{'='*70}\n")


# ============================================================================
# CLI
# ============================================================================
def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="EM / Kafka / Milvus Validation (read-only default)",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=textwrap.dedent("""\
            Examples:
              # Read-only for devops18
              python enterprise_memory_kafka_milvus_validation.py \\
                  --env devops18 --region us-east-1

              # Internal diagnostic flow (devops11 only)
              python enterprise_memory_kafka_milvus_validation.py \\
                  --env devops11 --region us-east-1 \\
                  --run-internal-flow --allow-cleanup-pending \\
                  --confirm "I_UNDERSTAND_DEVOPS11_ENTERPRISE_MEMORY_TEST_CREATES_DATA" \\
                  --test-tenant emtenant1 --test-context sop --test-language en
        """),
    )
    p.add_argument("--env", required=True, help="Environment name")
    p.add_argument("--region", default="us-east-1")
    p.add_argument("--cluster-name", default="")
    p.add_argument("--output-dir", default="")

    p.add_argument("--enterprise-memory-namespace",
                   default="enterprise-memory")
    p.add_argument("--milvus-namespace", default="milvus")
    p.add_argument("--kafka-namespace", default="kafka")

    p.add_argument("--kafka-topic",
                   default="document.ingestion.events")
    p.add_argument("--kafka-dlq-topic",
                   default="document.ingestion.dlq")
    p.add_argument("--kafka-consumer-group",
                   default="enterprise-memory-ingestion-group")

    p.add_argument("--tail", type=int, default=DEFAULT_LOG_TAIL)
    p.add_argument("--since", default=None)
    p.add_argument("--skip-aws", action="store_true")
    p.add_argument("--skip-pulsar", action="store_true")

    # Internal integration flow
    p.add_argument(
        "--run-internal-flow", action="store_true", default=False,
        help=(
            "Invoke deployed Enterprise Memory business functions inside the "
            "app pod, then verify Kafka, Milvus and internal retrieval"
        ),
    )
    p.add_argument(
        "--allow-cleanup-pending", action="store_true", default=False,
        help=(
            "Allow the temporary devops11 functional diagnostic to leave "
            "strictly run-owned Enterprise Memory resources for later cleanup"
        ),
    )
    p.add_argument(
        "--run-component-tests", action="store_true", default=False)
    p.add_argument("--confirm", type=str, default="")
    p.add_argument("--environment-type", default="")
    p.add_argument("--allowed-write-envs", default="devops11")
    p.add_argument("--test-tenant", default=E2E_TEST_TENANT)
    p.add_argument("--test-context", default=E2E_TEST_CONTEXT)
    p.add_argument("--test-language", default=E2E_TEST_LANGUAGE)
    p.add_argument("--test-document-id", default="")
    p.add_argument("--run-id", default="")
    p.add_argument("--minio-bucket", default="")
    p.add_argument("--litellm-embedding-model", default="")
    p.add_argument("--write-max-wait", type=int, default=WRITE_MAX_WAIT)

    return p.parse_args()


def main() -> int:
    args = parse_args()
    ts = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    if args.output_dir:
        out = Path(args.output_dir)
    else:
        out = Path("reports") / "em_kafka_milvus_validation" / args.env / ts
    out.mkdir(parents=True, exist_ok=True)

    if not args.cluster_name:
        args.cluster_name = f"{args.env}-riai-eks"

    print(f"\n{'='*70}")
    print(f"  {TOOL_NAME} v{TOOL_VERSION}")
    print(f"{'='*70}")
    print(f"  Environment:      {args.env}")
    print(f"  Region:           {args.region}")
    print(f"  Cluster:          {args.cluster_name}")
    print(f"  Timestamp:        {ts}")
    print(f"  Output:           {out}")
    mode = (
        "INTERNAL-EM-FLOW" if args.run_internal_flow
        else "COMPONENT-TESTS" if args.run_component_tests
        else "READ-ONLY")
    print(f"  Mode:             {mode}")
    print(f"  EM Namespace:     {args.enterprise_memory_namespace}")
    print(f"  Milvus Namespace: {args.milvus_namespace}")
    print(f"  Kafka Namespace:  {args.kafka_namespace}")
    print(f"  Kafka Topic:      {args.kafka_topic}")
    print(f"  DLQ Topic:        {args.kafka_dlq_topic}")
    print(f"  Consumer Group:   {args.kafka_consumer_group}")
    print(f"{'='*70}")

    rpt = ValidationReport(
        environment=args.env, region=args.region, timestamp=ts,
        cluster_name=args.cluster_name,
        namespaces={"enterprise_memory": args.enterprise_memory_namespace,
                    "milvus": args.milvus_namespace,
                    "kafka": args.kafka_namespace},
    )

    if args.run_internal_flow and args.run_component_tests:
        rpt.add(
            "Safety and identity", CRITICAL,
            "--run-internal-flow and --run-component-tests are mutually "
            "exclusive")
    elif args.run_internal_flow or args.run_component_tests:
        # Component mutation tests are intentionally separate from the
        # read-only diagnostic suite. They reuse the existing component sanity
        # implementations and run only the shared fail-closed identity gate.
        if not run_mutation_safety_gate(rpt, args):
            print("\n  ERROR: mutation blocked by safety and identity gate")
        elif args.run_component_tests:
            run_reusable_component_tests(rpt, args, out)
        else:
            run_internal_flow_if_enabled(rpt, args, out)
    else:
        # Read-only diagnostics correlate the current state of EM and its
        # dependencies. They do not invoke the component mutation tests.
        reachable = run_kubernetes_checks(rpt, args, out)
        if not reachable:
            write_artifacts(rpt, args, out)
            return 2
        run_enterprise_memory_config_checks(rpt, args, out)
        run_kafka_checks(rpt, args, out)
        run_milvus_runtime_checks(rpt, args, out)
        if not args.skip_pulsar:
            run_pulsar_checks(rpt, args, out)
        if not args.skip_aws:
            run_s3_checks(rpt, args, out)
            run_ebs_snapshot_checks(rpt, args, out)
            run_aws_backup_checks(rpt, args, out)
        run_kubernetes_backup_checks(rpt, args, out)
        capture_structured_read_only_baseline(rpt, args, out)

        rpt.add("Safety and identity", OK, "Read-only mode; mutation gate not entered")
        rpt.add(
            "Reusable component behavioral tests", NOT_APPLICABLE,
            "Not requested in read-only validation")
        rpt.add(
            "Isolated Kafka and Milvus infrastructure test", NOT_APPLICABLE,
            "Executed only by the separate isolated infrastructure mode")
        rpt.add(
            "External Enterprise Memory API", NOT_APPLICABLE,
            "Not requested in read-only validation")
        rpt.add(
            "Internal Enterprise Memory integration test", NOT_APPLICABLE,
            "Not requested in read-only validation")
        rpt.add(
            "Cleanup result", NOT_APPLICABLE,
            "Read-only validation created no resources")
        _w(out, "created-resource-manifest.json", "[]\n")
        _w(out, "cleanup-manifest.json", json.dumps({
            "status": "NOT_APPLICABLE",
            "reason": "read-only validation created no resources",
            "resources": [],
        }, indent=2))
        rpt.raw_files["created-resource-manifest.json"] = "collected"
        rpt.raw_files["cleanup-manifest.json"] = "collected"

    write_artifacts(rpt, args, out)
    return {OK: 0, WARNING: 1, CRITICAL: 2}.get(rpt.overall_status, 2)


if __name__ == "__main__":
    sys.exit(main())
