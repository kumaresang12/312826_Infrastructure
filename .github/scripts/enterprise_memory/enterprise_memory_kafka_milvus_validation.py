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

Write / E2E flow (disabled by default):
  Requires --run-write-flow plus explicit confirmation and environment allowlist.
  Validates: Kafka produce → EM consumer → Milvus insert → query verification.

STRICTLY READ-ONLY unless --run-write-flow is passed.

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
        --env devops18 --region us-east-1 \\
        --run-write-flow \\
        --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA" \\
        --test-tenant test_t1 --test-context sop --test-language en

Safety:
    - No kubectl apply/delete/patch/edit/scale/rollout restart
    - No Kafka topic create/delete, offset reset, produce (unless --run-write-flow)
    - No Milvus create/drop/insert/flush/load/release (unless --run-write-flow)
    - No terraform/helm mutations. No secret values printed.
"""

from __future__ import annotations

import argparse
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
    list_kafka_consumer_groups,
    describe_kafka_consumer_group,
    parse_consumer_lag,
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
TOOL_VERSION: Final[str] = "4.0.0"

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
WRITE_TEST_PREFIX: Final[str] = "codex_em_milvus_e2e"
WRITE_CONFIRM_PHRASE: Final[str] = "I_UNDERSTAND_THIS_CREATES_TEST_DATA"
WRITE_MAX_WAIT: Final[int] = 120
WRITE_POLL_INTERVAL: Final[int] = 5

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
        cur = self.status_summary.get(section, OK)
        if prio.get(severity, 0) > prio.get(cur, 0):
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
    pods_all, svcs_all, eps_all, pvcs_all, evts_all = [], [], [], [], []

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

        r = run_kubectl("get", "ingress", "-n", ns, "-o", "wide")
        if r.returncode == 0 and r.stdout and "No resources" not in (r.stderr or ""):
            _w(out, f"k8s_ingress_{ns}.txt", _safe(r.stdout))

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
    if pvcs_all:
        _w(out, "k8s_pvc.txt", "\n\n".join(pvcs_all))
    if evts_all:
        _w(out, "k8s_events.txt", "\n\n".join(evts_all))
        rpt.add(sec, WARNING,
                 f"Warning events in {len(evts_all)} namespace(s)")
    for k in ("k8s_pods.txt", "k8s_services.txt", "k8s_endpoints.txt"):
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
                lg = get_logs(ns, pod, tail=args.tail)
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

    # --- DLQ check (reused) ---
    dlq_raw = describe_kafka_topic(ns, broker, kc, kbin, dlq, bs)
    if "does not exist" in dlq_raw.lower() or not dlq_raw.strip():
        rpt.add(sec, WARNING, f"DLQ topic '{dlq}' not found")
        _status(sec, WARNING, "DLQ missing")
    else:
        rpt.add(sec, OK, f"DLQ topic '{dlq}' exists")
        _status(sec, OK, "DLQ present")

    # --- Consumer groups (reused) ---
    cg_list_raw = list_kafka_consumer_groups(ns, broker, kc, kbin, bs)
    _w(out, "kafka_consumer_groups.txt", _safe(cg_list_raw))
    rpt.raw_files["kafka_consumer_groups.txt"] = "collected"

    # --- Consumer lag (reused helpers: describe + parse) ---
    cg_desc_raw = describe_kafka_consumer_group(ns, broker, kc, kbin, cg, bs)
    cg_out = _safe(cg_desc_raw)
    _w(out, "kafka_lag.txt", cg_out)
    rpt.raw_files["kafka_lag.txt"] = "collected"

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
        lg = get_logs(args.enterprise_memory_namespace, pod, tail=args.tail)
        errs = search_log_lines(lg, ["error", "exception", "failed",
                                      "timeout", "dlq", "max_poll"])
        if errs:
            _w(out, f"em_consumer_errors_{sanitize_filename(pod)}.txt", errs)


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


# ============================================================================
# Write / E2E Flow
# ============================================================================
def run_write_flow_if_enabled(
    rpt: ValidationReport, args: argparse.Namespace, out: Path,
) -> int:
    """Controlled write-flow.  Returns 0 on success, 2 on failure."""
    sec = "Write Flow"
    print(f"\n{'='*60}\n  Section: {sec} (WRITE MODE)\n{'='*60}")

    ts = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S")
    test_id = f"{WRITE_TEST_PREFIX}_{ts}_{uuid.uuid4().hex[:8]}"
    doc_id = (args.test_document_id
              or f"{WRITE_TEST_PREFIX}_doc_{uuid.uuid4().hex[:8]}")
    tenant_clean = args.test_tenant.replace("-", "")
    collection = (f"_{tenant_clean}_{args.test_context}_"
                  f"{args.test_language}_embeddings")

    print(f"  test_id:    {test_id}")
    print(f"  doc_id:     {doc_id}")
    print(f"  collection: {collection}")

    # --- baseline entity count (reused helper) ---
    baseline = _milvus_count_multi_pod(args.milvus_namespace,
                                       args.enterprise_memory_namespace,
                                       collection)
    rpt.metrics["write_baseline_count"] = baseline
    print(f"  Baseline count: {baseline}")

    # --- Kafka broker discovery (reused helper) ---
    ns = args.kafka_namespace
    broker, kc = discover_kafka_broker(ns)
    if not broker:
        rpt.add(sec, CRITICAL, "No Kafka broker pod")
        return 2
    kbin = discover_kafka_bin(ns, broker, kc)

    # --- produce ---
    payload = json.dumps({
        "ingestion_id": test_id, "document_id": doc_id,
        "tenant_id": args.test_tenant,
        "classification_context": args.test_context,
        "language": args.test_language,
        "content": f"E2E validation test. Created {ts}. Safe to delete.",
        "metadata": {"source": "em_kafka_milvus_validation",
                     "test_id": test_id, "is_test_data": True},
    })
    esc = payload.replace("'", "'\\''")
    cmd = (f"echo '{esc}' | {kbin}/kafka-console-producer.sh "
           f"--bootstrap-server localhost:9092 "
           f"--topic {args.kafka_topic} 2>&1")
    r = kubectl_exec(ns, broker, cmd, container=kc, timeout=30)
    if r.returncode != 0:
        rpt.add(sec, CRITICAL, "Failed to produce Kafka message")
        return 2
    rpt.add(sec, OK, "Message produced")
    _status(sec, OK, f"Produced to {args.kafka_topic}")

    # --- poll (reused milvus_search_in_pod / milvus_count_in_pod) ---
    found = False
    elapsed = 0
    while elapsed < args.write_max_wait:
        time.sleep(WRITE_POLL_INTERVAL)
        elapsed += WRITE_POLL_INTERVAL
        em_pods = get_pods(args.enterprise_memory_namespace)
        for pod in em_pods[:3]:
            found, _ = milvus_search_in_pod(
                args.milvus_namespace,
                args.enterprise_memory_namespace, pod,
                collection, test_id)
            if found:
                break
        if found:
            break
        if elapsed % 15 == 0:
            print(f"  [{elapsed}s] Waiting...")

    post = _milvus_count_multi_pod(args.milvus_namespace,
                                   args.enterprise_memory_namespace,
                                   collection)
    rpt.metrics["write_post_count"] = post
    rpt.metrics["write_vector_found"] = found
    rpt.metrics["write_elapsed_seconds"] = elapsed

    report_data = {
        "test_id": test_id, "doc_id": doc_id, "collection": collection,
        "baseline": baseline, "post": post, "found": found,
        "elapsed": elapsed, "topic": args.kafka_topic,
    }
    _w(out, "write_flow_report.json",
       json.dumps(report_data, indent=2, default=str))

    if found:
        rpt.add(sec, OK, f"Vector found after {elapsed}s")
        _status(sec, OK, "E2E PASSED")
    else:
        rpt.add(sec, WARNING,
                 "Vector not found (expected with direct Kafka produce — "
                 "consumer requires real MinIO file)")
        _status(sec, WARNING, "Vector not found")

    # Leftover documentation
    print(f"\n  Test data (not cleaned up):")
    print(f"    collection: {collection}")
    print(f"    test_id:    {test_id}")
    print(f"    doc_id:     {doc_id}")
    if found:
        print(f"  To clean up: client.delete(collection_name=\"{collection}\","
              f" filter='ingestion_id == \"{test_id}\"')")
    else:
        print("  Vector not in Milvus (likely failed at MinIO download).")
        print("  Check Kafka DLQ for the test message.")

    return 0 if found else 2


def _milvus_count_multi_pod(milvus_ns: str, em_ns: str,
                            collection: str) -> int | None:
    """Try pymilvus entity count across multiple EM pods."""
    for pod in get_pods(em_ns)[:3]:
        cnt = milvus_count_in_pod(milvus_ns, em_ns, pod, collection)
        if cnt is not None:
            return cnt
    return None


# ============================================================================
# Report Generation
# ============================================================================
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
    if getattr(args, "run_write_flow", False):
        L.append(
            "> **Safety**: WRITE-FLOW validation was enabled. "
            "Kafka produce and potential downstream writes may have occurred.\n"
        )
    else:
        L.append(
            "> **Safety**: READ-ONLY validation. "
            "No resources were modified.\n"
        )

    L.append("## Section Status Summary\n")
    L.append("| Section | Status |")
    L.append("|---------|--------|")
    for s, st in rpt.status_summary.items():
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
    L.append("- API-based E2E test requires Keycloak + EM API\n")

    L.append("## Output Artifacts\n")
    for fn in sorted(rpt.raw_files.keys()):
        L.append(f"- `{fn}`")
    L.append("")
    return "\n".join(L)


def write_artifacts(rpt: ValidationReport, args: argparse.Namespace,
                    out: Path) -> None:
    """Write summary.md, summary.json, and raw_outputs.txt."""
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

              # Write flow (sandbox only)
              python enterprise_memory_kafka_milvus_validation.py \\
                  --env devops18 --region us-east-1 \\
                  --run-write-flow \\
                  --confirm "I_UNDERSTAND_THIS_CREATES_TEST_DATA" \\
                  --test-tenant test_t1 --test-context sop --test-language en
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

    # Write flow
    p.add_argument("--run-write-flow", action="store_true", default=False)
    p.add_argument("--confirm", type=str, default="")
    p.add_argument("--allowed-write-envs", default="devops18,sandbox")
    p.add_argument("--test-tenant", default="")
    p.add_argument("--test-context", default="")
    p.add_argument("--test-language", default="en")
    p.add_argument("--test-document-id", default="")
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
    mode = "WRITE" if args.run_write_flow else "READ-ONLY"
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

    # A. Kubernetes
    reachable = run_kubernetes_checks(rpt, args, out)
    if not reachable:
        write_artifacts(rpt, args, out)
        return 2

    # B–I Read-only checks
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

    # Write flow (if requested)
    if args.run_write_flow:
        allowed = [e.strip().lower()
                   for e in args.allowed_write_envs.split(",")]
        if args.confirm != WRITE_CONFIRM_PHRASE:
            print(f"\n  ERROR: --confirm must be \"{WRITE_CONFIRM_PHRASE}\"")
            rpt.add("Write Flow", CRITICAL, "Confirmation phrase mismatch")
        elif args.env.lower() not in allowed:
            print(f"\n  ERROR: '{args.env}' not in allowed: {allowed}")
            rpt.add("Write Flow", CRITICAL,
                     f"Env '{args.env}' not in allowlist")
        elif not args.test_tenant or not args.test_context:
            print("\n  ERROR: --test-tenant and --test-context required")
            rpt.add("Write Flow", CRITICAL, "Missing test params")
        else:
            run_write_flow_if_enabled(rpt, args, out)

    write_artifacts(rpt, args, out)
    return {OK: 0, WARNING: 1, CRITICAL: 2}.get(rpt.overall_status, 2)


if __name__ == "__main__":
    sys.exit(main())
