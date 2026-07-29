#!/usr/bin/env python3
"""EKS Runtime Diagnostics Tool for RIAI demo environments.

A reusable, read-only runtime diagnostics tool that inspects an EKS cluster
and immediately reports OK / WARNING / CRITICAL findings.

Focuses exclusively on Kubernetes/EKS runtime state. External endpoint health
checks are handled by separate component sanity scripts and are NOT included
here.

Designed for demo01 and demo02 environments.  All operations are strictly
read-only — no kubectl apply/delete/patch/edit/scale/rollout restart.

Usage examples:
    python .github/scripts/diagnostics/eks_runtime_diagnostics.py \\
        --env demo01 --cluster demo01-riai-eks --region us-east-1

    python .github/scripts/diagnostics/eks_runtime_diagnostics.py \\
        --env demo02 --cluster demo02-riai-eks --region us-east-1
"""

from __future__ import annotations

import argparse
import datetime
import json
import logging
import os
import re
import subprocess
import sys
import textwrap
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent.parent.parent  # .github/scripts/diagnostics -> repo root

STATUS_OK = "OK"
STATUS_WARNING = "WARNING"
STATUS_CRITICAL = "CRITICAL"

SEVERITY_ORDER = {STATUS_OK: 0, STATUS_WARNING: 1, STATUS_CRITICAL: 2}

AWS_CLI_MAX_RETRIES = 3
AWS_CLI_RETRY_DELAY = 5  # seconds
KUBECTL_TIMEOUT = 60
KUBECTL_TIMEOUT_SHORT = 30
DEFAULT_PROBLEM_POD_LOG_TAIL = 100
DEFAULT_MAX_PROBLEM_POD_LOG_COLLECTIONS = 8

# Hardcoded baseline namespaces expected in core demo02 RIAI runtime.
CORE_REQUIRED_NAMESPACES = {
    # None-core namespaces are not checked here, but may be added in future if needed.
    # "canvas",
    # "canvasdb",
    # "controltowerdb",
    # "enterprise-memory",
    # "enterprisememorydb",
    # "integration-hub",
    # "integrationhubdb",
    # "marketplace",
    # "tools",
    # "toolsdb",

    # Core namespaces
    "amazon-cloudwatch",
    "audit",
    "cert-manager",
    "default",
    "ingress-nginx",
    "kafka",
    "keycloak",
    "kube-node-lease",
    "kube-public",
    "kube-system",
    "litellm",
    "milvus",
    "minio",
    "opa",
    "redis",
    "security-api",
    "temporal",
    "timescaledb",
    "twistlock",
}

# Pod statuses considered severe enough to fetch logs for
SEVERE_POD_STATUSES = {
    "CrashLoopBackOff",
    "OOMKilled",
    "Failed",
    "Error",
}

# Pod statuses considered problematic
PROBLEM_STATUSES = {
    "CrashLoopBackOff",
    "ImagePullBackOff",
    "ErrImagePull",
    "Pending",
    "Failed",
    "Error",
    "OOMKilled",
    "ContainerCreating",
}

# Control-tower deployments known to be affected by PROMETHEUS_PORT collision
CONTROL_TOWER_DEPLOYMENTS = [
    "control-tower-api",
    "control-tower-scheduler",
    "canvas-consumer",
    "connectors-consumer",
    "hub-consumer",
    "marketplace-consumer",
    "memory-consumer",
    "tools-consumer",
]

# Endpoints that may legitimately have empty endpoints (e.g. Windows/GPU/Neuron exporters)
# Values are prefix-matched: an entry matches if the service name starts with it.
EXPECTED_EMPTY_ENDPOINTS_ALLOWLIST = {
    "amazon-cloudwatch": [
        "cloudwatch-agent-windows",  # Windows node exporters (no Windows nodes in Linux-only clusters)
        "dcgm-exporter-service",
        "neuron-monitor-service",
    ],
    "litellm": [
        "litellm-postgresql",  # Internal optional PostgreSQL backend (empty when using external DB)
    ],
}

# Section descriptions for the report
SECTION_DESCRIPTIONS: dict[str, str] = {
    "Cluster Access": (
        "Verifies that the pipeline is connected to the expected EKS cluster and that kubectl can reach the Kubernetes API. "
        "WARNING if the kubectl context does not match the target cluster name; CRITICAL if the Kubernetes API is unreachable."
    ),
    "Namespace Baseline": (
        "Verifies that a hardcoded minimal set of core namespaces exists in the cluster. "
        "WARNING if one or more required namespaces are missing, indicating a potentially partial or failed environment bootstrap."
    ),
    "Nodes": (
        "Checks whether EKS worker nodes are available and Ready, and detects resource pressure conditions. "
        "CRITICAL if any node is not in Ready state; WARNING if MemoryPressure, DiskPressure, or PIDPressure is True on any node."
    ),
    "Metrics": (
        "Checks whether metrics-server is available and whether CPU/memory usage data can be collected. "
        "WARNING if metrics-server has 0 ready replicas or is absent; top-5 CPU and memory consumers are reported informatively."
    ),
    "Pods": (
        "Highlights unhealthy pods across all namespaces. "
        "CRITICAL for CrashLoopBackOff, OOMKilled, Failed, and Error states; WARNING for Pending, ImagePullBackOff, ErrImagePull, and ContainerCreating."
    ),
    "Problem Pod Logs": (
        "Shows recent log snippets for pods in severe failure states (CrashLoopBackOff, OOMKilled, Failed, Error). "
        "Tries previous container logs first, then current logs; full captured output is stored in raw_outputs.txt."
    ),
    "Deployments": (
        "Checks whether Kubernetes deployments have the expected number of ready replicas. "
        "WARNING if any deployment's readyReplicas is below desiredReplicas (deployments scaled to 0 are not flagged)."
    ),
    "Events": (
        "Shows recent Kubernetes warning events that may explain runtime issues. "
        "WARNING if more than 50 warning events are found cluster-wide; up to 10 most frequent event reasons are reported."
    ),
    "Services/Endpoints/Ingress": (
        "Checks whether services have at least one backing endpoint. "
        "WARNING for any service with empty endpoints not covered by the allowlist (Windows node exporters, GPU/Neuron exporters, and the optional LiteLLM internal DB are allowlisted as expected-empty)."
    ),
    "Monitoring Stack": (
        "Checks whether AWS monitoring integration (CloudWatch, Dynatrace) appears available in the cluster. "
        "WARNING if the amazon-cloudwatch namespace is missing, has no running pods, or no Container Insights log groups are found; Dynatrace absence is treated as OK (optional component)."
    ),
    "AWS/EKS Metadata": (
        "Reads EKS cluster metadata and node group information via AWS API. "
        "WARNING if describe-cluster or list-nodegroups calls fail (e.g. missing credentials or network access)."
    ),
    "Subnet/IP Capacity": (
        "Checks available IP addresses per EKS subnet via the AWS EC2 API. "
        "OK if > 50 IPs available, WARNING if 11–50 IPs, CRITICAL if ≤ 10 IPs."
    ),
    "Control Tower": (
        "Optional check for control-tower namespace; skipped with OK if the namespace is not present. "
        "WARNING if CrashLoopBackOff pods are found or if the known PROMETHEUS_PORT env-var collision is detected in pod logs."
    ),
}

# ---------------------------------------------------------------------------
# Logging setup
# ---------------------------------------------------------------------------

logger = logging.getLogger("eks_runtime_diagnostics")
logger.setLevel(logging.DEBUG)

_console = logging.StreamHandler()
_console.setLevel(logging.INFO)
_console.setFormatter(logging.Formatter("%(asctime)s  %(levelname)-8s  %(message)s", datefmt="%H:%M:%S"))
logger.addHandler(_console)


# ---------------------------------------------------------------------------
# Data model
# ---------------------------------------------------------------------------

@dataclass
class Finding:
    """Single diagnostic finding."""
    section: str
    status: str  # OK / WARNING / CRITICAL
    message: str
    details: str = ""

    def to_dict(self) -> dict[str, str]:
        d: dict[str, str] = {"section": self.section, "status": self.status, "message": self.message}
        if self.details:
            d["details"] = self.details
        return d


@dataclass
class DiagnosticsReport:
    """Aggregate diagnostics report."""
    timestamp: str = ""
    env: str = ""
    cluster: str = ""
    region: str = ""
    overall_status: str = STATUS_OK
    findings: list[Finding] = field(default_factory=list)
    recommendations: list[str] = field(default_factory=list)
    raw_outputs: list[str] = field(default_factory=list)

    @property
    def critical_count(self) -> int:
        return sum(1 for f in self.findings if f.status == STATUS_CRITICAL)

    @property
    def warning_count(self) -> int:
        return sum(1 for f in self.findings if f.status == STATUS_WARNING)

    def add(self, finding: Finding) -> None:
        self.findings.append(finding)
        if SEVERITY_ORDER.get(finding.status, 0) > SEVERITY_ORDER.get(self.overall_status, 0):
            self.overall_status = finding.status

    def log_raw(self, label: str, output: str) -> None:
        self.raw_outputs.append(f"--- {label} ---\n{output}\n")

    def section_status(self, section: str) -> str:
        """Derive the worst status for a given section."""
        worst = STATUS_OK
        for f in self.findings:
            if f.section == section:
                if SEVERITY_ORDER.get(f.status, 0) > SEVERITY_ORDER.get(worst, 0):
                    worst = f.status
        return worst

    def section_counts(self, section: str) -> tuple[int, int]:
        """Return (critical_count, warning_count) for a section."""
        c = sum(1 for f in self.findings if f.section == section and f.status == STATUS_CRITICAL)
        w = sum(1 for f in self.findings if f.section == section and f.status == STATUS_WARNING)
        return c, w

    def to_dict(self) -> dict[str, Any]:
        checks: dict[str, list[dict[str, str]]] = {}
        for f in self.findings:
            checks.setdefault(f.section, []).append(f.to_dict())

        # Executive summary per section
        executive_summary: list[dict[str, Any]] = []
        sections_seen: list[str] = []
        for f in self.findings:
            if f.section not in sections_seen:
                sections_seen.append(f.section)
        for section in sections_seen:
            c, w = self.section_counts(section)
            executive_summary.append({
                "area": section,
                "status": self.section_status(section),
                "critical": c,
                "warning": w,
                "description": SECTION_DESCRIPTIONS.get(section, ""),
            })

        return {
            "timestamp": self.timestamp,
            "env": self.env,
            "cluster": self.cluster,
            "region": self.region,
            "overall_status": self.overall_status,
            "critical_count": self.critical_count,
            "warning_count": self.warning_count,
            "executive_summary": executive_summary,
            "checks": checks,
            "findings": [f.to_dict() for f in self.findings],
            "recommendations": self.recommendations,
        }


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def run_cmd(
    cmd: list[str],
    *,
    timeout: int = KUBECTL_TIMEOUT,
    check: bool = False,
) -> subprocess.CompletedProcess[str]:
    """Run a command and return the CompletedProcess."""
    logger.debug("CMD: %s", " ".join(cmd))
    return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=check)  # noqa: S603


def run_cmd_retry(
    cmd: list[str],
    *,
    retries: int = AWS_CLI_MAX_RETRIES,
    delay: int = AWS_CLI_RETRY_DELAY,
    timeout: int = KUBECTL_TIMEOUT,
) -> subprocess.CompletedProcess[str]:
    """Run a command with retry logic for flaky AWS API calls."""
    last_result: subprocess.CompletedProcess[str] | None = None
    for attempt in range(1, retries + 1):
        result = run_cmd(cmd, timeout=timeout)
        if result.returncode == 0:
            return result
        last_result = result
        err_text = (result.stderr or "") + (result.stdout or "")
        if "Connection was closed" in err_text or "Could not connect" in err_text:
            logger.warning("Attempt %d/%d failed (connection issue), retrying in %ds …", attempt, retries, delay)
            time.sleep(delay)
        else:
            return result
    assert last_result is not None
    return last_result


def kubectl(*args: str, timeout: int = KUBECTL_TIMEOUT, check: bool = False) -> subprocess.CompletedProcess[str]:
    return run_cmd(["kubectl", *args], timeout=timeout, check=check)


def _shorten(text: str, max_len: int = 300) -> str:
    """Return truncated text for display."""
    text = text.strip()
    if len(text) <= max_len:
        return text
    return text[:max_len] + " …(truncated)"


def _status_base(status: str) -> str:
    """Normalize status values such as init:CrashLoopBackOff -> CrashLoopBackOff."""
    return status.split(":", 1)[1] if ":" in status else status


def _collect_problem_pod_logs(
    report: DiagnosticsReport,
    section: str,
    problem_pods: list[dict[str, str]],
    *,
    tail_lines: int,
    max_collections: int,
) -> None:
    """Collect recent logs for severe pod/container failures and store in raw outputs."""
    # Select only severe pod issues and deduplicate by namespace/pod/container.
    targets: list[tuple[str, str, str, str]] = []
    seen: set[tuple[str, str, str]] = set()
    for pp in problem_pods:
        status = _status_base(pp.get("status", ""))
        if status not in SEVERE_POD_STATUSES:
            continue
        ns = pp.get("namespace", "")
        pod = pp.get("pod", "")
        container = pp.get("container", "")
        key = (ns, pod, container)
        if key in seen:
            continue
        seen.add(key)
        targets.append((ns, pod, container, status))

    if not targets:
        return

    report.add(Finding(
        section,
        STATUS_OK,
        f"Collecting up to {max_collections} failing pod logs (tail={tail_lines})",
    ))

    for ns, pod, container, status in targets[:max_collections]:
        # Prefer previous logs for CrashLoop scenarios; fallback to current container logs.
        cmd = ["logs", "-n", ns, pod, "--tail", str(tail_lines), "--timestamps", "--previous"]
        if container:
            cmd.extend(["-c", container])
        else:
            cmd.append("--all-containers=true")
        log_result = kubectl(*cmd, timeout=KUBECTL_TIMEOUT_SHORT)
        used_previous = True

        if log_result.returncode != 0:
            cmd = ["logs", "-n", ns, pod, "--tail", str(tail_lines), "--timestamps"]
            if container:
                cmd.extend(["-c", container])
            else:
                cmd.append("--all-containers=true")
            log_result = kubectl(*cmd, timeout=KUBECTL_TIMEOUT_SHORT)
            used_previous = False

        source = "previous" if used_previous else "current"
        label = f"pod logs [{ns}/{pod}] container={container or '<default>'} status={status} source={source}"
        raw_text = (log_result.stdout or "") + (log_result.stderr or "")
        report.log_raw(label, raw_text)

        if log_result.returncode == 0 and (log_result.stdout or "").strip():
            lines = [line for line in (log_result.stdout or "").splitlines() if line.strip()]
            err_lines = [
                line for line in lines
                if re.search(r"error|exception|traceback|fatal|panic|back-off", line, re.IGNORECASE)
            ]
            sample_lines = err_lines[:3] if err_lines else lines[-3:]
            detail = "\n".join(sample_lines)
            report.add(Finding(
                section,
                STATUS_CRITICAL,
                f"[{ns}] {pod} ({container or 'default'}) — log snippet captured",
                _shorten(detail, 800),
            ))
        else:
            report.add(Finding(
                section,
                STATUS_WARNING,
                f"[{ns}] {pod} ({container or 'default'}) — failed to collect logs",
                _shorten((log_result.stderr or log_result.stdout or "no output"), 500),
            ))


# ---------------------------------------------------------------------------
# Check functions — each appends findings to *report*
# ---------------------------------------------------------------------------

def check_cluster_access(report: DiagnosticsReport, args: argparse.Namespace) -> None:
    """Verifies kubectl context and Kubernetes API connectivity."""
    section = "Cluster Access"
    logger.info("=== %s ===", section)

    # Current context
    ctx_result = kubectl("config", "current-context", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl config current-context", (ctx_result.stdout or "") + (ctx_result.stderr or ""))

    if ctx_result.returncode != 0:
        report.add(Finding(section, STATUS_CRITICAL, "Cannot determine current kubectl context", ctx_result.stderr or ""))
        return

    current_ctx = (ctx_result.stdout or "").strip()
    report.add(Finding(section, STATUS_OK, f"Current kubectl context: {current_ctx}"))

    # Check if context matches target cluster
    if args.cluster and args.cluster not in current_ctx:
        report.add(Finding(
            section, STATUS_WARNING,
            f"Current context '{current_ctx}' may not match target cluster '{args.cluster}'",
            "Run: aws eks update-kubeconfig --name <cluster> --region <region> to switch context",
        ))
    else:
        report.add(Finding(section, STATUS_OK, f"Context matches target cluster '{args.cluster}'"))

    # Verify API connectivity
    ver_result = kubectl("version", "--short", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl version --short", (ver_result.stdout or "") + (ver_result.stderr or ""))
    if ver_result.returncode != 0:
        # Try without --short (deprecated flag in newer kubectl)
        ver_result = kubectl("version", timeout=KUBECTL_TIMEOUT_SHORT)
        report.log_raw("kubectl version", (ver_result.stdout or "") + (ver_result.stderr or ""))

    if ver_result.returncode == 0:
        report.add(Finding(section, STATUS_OK, "Kubernetes API connectivity OK"))
    else:
        report.add(Finding(section, STATUS_CRITICAL, "kubectl cannot reach cluster API", _shorten(ver_result.stderr or "")))


def check_namespace_baseline(report: DiagnosticsReport) -> None:
    """Checks for presence of hardcoded core namespaces."""
    section = "Namespace Baseline"
    logger.info("=== %s ===", section)

    ns_result = kubectl("get", "namespaces", "-o", "json", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl get namespaces -o json", (ns_result.stdout or "") + (ns_result.stderr or ""))

    if ns_result.returncode != 0:
        report.add(Finding(section, STATUS_CRITICAL, "Cannot list namespaces", _shorten(ns_result.stderr or "")))
        return

    try:
        data = json.loads(ns_result.stdout or "{}")
    except json.JSONDecodeError as exc:
        report.add(Finding(section, STATUS_CRITICAL, f"Failed to parse namespaces JSON: {exc}"))
        return

    items = data.get("items", [])
    existing = {
        str(ns.get("metadata", {}).get("name", "")).strip()
        for ns in items
        if str(ns.get("metadata", {}).get("name", "")).strip()
    }

    report.add(Finding(section, STATUS_OK, f"Total namespaces discovered: {len(existing)}"))

    missing = sorted(ns for ns in CORE_REQUIRED_NAMESPACES if ns not in existing)
    if missing:
        report.add(Finding(
            section,
            STATUS_WARNING,
            f"Missing required core namespaces: {', '.join(missing)}",
            "This may indicate partial bootstrap, failed component deployment, or environment drift.",
        ))
        report.recommendations.append(
            "Namespace baseline check: verify Terraform apply and Helm/component deployment status for missing core namespaces "
            f"({', '.join(missing)})."
        )
    else:
        report.add(Finding(section, STATUS_OK, "All required core namespaces are present"))


def check_nodes(report: DiagnosticsReport) -> None:
    """Checks EKS worker node availability, readiness, and pressure conditions."""
    section = "Nodes"
    logger.info("=== %s ===", section)

    # Node list
    nodes_result = kubectl("get", "nodes", "-o", "wide", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl get nodes -o wide", (nodes_result.stdout or "") + (nodes_result.stderr or ""))

    if nodes_result.returncode != 0:
        report.add(Finding(section, STATUS_CRITICAL, "Cannot list nodes", _shorten(nodes_result.stderr or "")))
        return

    # Count nodes from output
    node_lines = [l for l in (nodes_result.stdout or "").strip().splitlines()[1:] if l.strip()]
    report.add(Finding(section, STATUS_OK, f"Node count: {len(node_lines)}"))

    # Node conditions via JSON
    cond_result = kubectl(
        "get", "nodes", "-o",
        "jsonpath={range .items[*]}{.metadata.name}|{range .status.conditions[*]}{.type}={.status},{end}{\"\\n\"}{end}",
        timeout=KUBECTL_TIMEOUT_SHORT,
    )
    report.log_raw("kubectl get nodes conditions", (cond_result.stdout or "") + (cond_result.stderr or ""))

    if cond_result.returncode != 0 or not cond_result.stdout:
        report.add(Finding(section, STATUS_WARNING,
                            "Could not evaluate node conditions (kubectl jsonpath query failed)",
                            _shorten(cond_result.stderr or "")))
        return

    not_ready_nodes: list[str] = []
    pressure_issues: list[str] = []

    for line in cond_result.stdout.strip().splitlines():
        line = line.strip()
        if not line or "|" not in line:
            continue
        node_name, conditions_str = line.split("|", 1)
        conditions = dict(
            c.split("=", 1) for c in conditions_str.strip(",").split(",") if "=" in c
        )
        if conditions.get("Ready") != "True":
            not_ready_nodes.append(node_name)

        for pressure in ("MemoryPressure", "DiskPressure", "PIDPressure"):
            val = conditions.get(pressure, "")
            if val == "True":
                pressure_issues.append(f"{node_name}: {pressure}")

    if not_ready_nodes:
        for node in not_ready_nodes:
            report.add(Finding(section, STATUS_CRITICAL, f"Node {node} is NOT Ready"))
    else:
        report.add(Finding(section, STATUS_OK, "All nodes are Ready"))

    if pressure_issues:
        for issue in pressure_issues:
            report.add(Finding(section, STATUS_WARNING, issue))


def check_metrics(report: DiagnosticsReport) -> None:
    """Checks metrics-server availability and collects top resource consumers."""
    section = "Metrics"
    logger.info("=== %s ===", section)

    # Check metrics-server
    ms_result = kubectl(
        "get", "deployment", "metrics-server", "-n", "kube-system",
        "-o", "jsonpath={.status.readyReplicas}",
        timeout=KUBECTL_TIMEOUT_SHORT,
    )
    report.log_raw("metrics-server check", (ms_result.stdout or "") + (ms_result.stderr or ""))

    metrics_available = False
    if ms_result.returncode == 0 and (ms_result.stdout or "").strip():
        ready = int((ms_result.stdout or "0").strip() or "0")
        if ready > 0:
            report.add(Finding(section, STATUS_OK, f"metrics-server running ({ready} ready replicas)"))
            metrics_available = True
        else:
            report.add(Finding(section, STATUS_WARNING, "metrics-server deployment exists but 0 ready replicas"))
    else:
        report.add(Finding(section, STATUS_WARNING, "metrics-server not found in kube-system — kubectl top unavailable"))

    if not metrics_available:
        return

    # Top nodes
    top_nodes = kubectl("top", "nodes", "--no-headers", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl top nodes", (top_nodes.stdout or "") + (top_nodes.stderr or ""))
    if top_nodes.returncode == 0 and top_nodes.stdout:
        lines = top_nodes.stdout.strip().splitlines()
        top5 = "\n".join(lines[:5])
        report.add(Finding(section, STATUS_OK, f"Node resource usage (first 5 rows, unsorted):\n{top5}"))

    # Top pods sorted by CPU — limited to top 5
    top_pods_cpu = kubectl("top", "pods", "-A", "--sort-by=cpu", "--no-headers", timeout=KUBECTL_TIMEOUT)
    report.log_raw("kubectl top pods -A --sort-by=cpu", (top_pods_cpu.stdout or "") + (top_pods_cpu.stderr or ""))
    if top_pods_cpu.returncode == 0 and top_pods_cpu.stdout:
        lines = top_pods_cpu.stdout.strip().splitlines()
        top5 = "\n".join(lines[:5])
        report.add(Finding(section, STATUS_OK, f"Top 5 pods by CPU:\n{top5}"))

    # Top pods sorted by memory — limited to top 5
    top_pods_mem = kubectl("top", "pods", "-A", "--sort-by=memory", "--no-headers", timeout=KUBECTL_TIMEOUT)
    report.log_raw("kubectl top pods -A --sort-by=memory", (top_pods_mem.stdout or "") + (top_pods_mem.stderr or ""))
    if top_pods_mem.returncode == 0 and top_pods_mem.stdout:
        lines = top_pods_mem.stdout.strip().splitlines()
        top5 = "\n".join(lines[:5])
        report.add(Finding(section, STATUS_OK, f"Top 5 pods by memory:\n{top5}"))


def check_pods(report: DiagnosticsReport, args: argparse.Namespace) -> None:
    """Detects unhealthy pods across all namespaces."""
    section = "Pods"
    logger.info("=== %s ===", section)

    pods_json = kubectl(
        "get", "pods", "-A", "-o", "json",
        timeout=KUBECTL_TIMEOUT,
    )
    report.log_raw("kubectl get pods -A (summary)", f"returncode={pods_json.returncode}, len={len(pods_json.stdout or '')}")

    if pods_json.returncode != 0:
        report.add(Finding(section, STATUS_CRITICAL, "Cannot list pods across namespaces", _shorten(pods_json.stderr or "")))
        return

    try:
        data = json.loads(pods_json.stdout or "{}")
    except json.JSONDecodeError as exc:
        report.add(Finding(section, STATUS_CRITICAL, f"Failed to parse pod JSON: {exc}"))
        return

    items = data.get("items", [])
    report.add(Finding(section, STATUS_OK, f"Total pods across all namespaces: {len(items)}"))

    problem_pods: list[dict[str, str]] = []
    for pod in items:
        ns = pod.get("metadata", {}).get("namespace", "")
        name = pod.get("metadata", {}).get("name", "")
        phase = pod.get("status", {}).get("phase", "")

        # Check container statuses
        for cs in pod.get("status", {}).get("containerStatuses", []):
            container_name = cs.get("name", "")
            waiting = cs.get("state", {}).get("waiting", {})
            reason = waiting.get("reason", "")
            if reason in PROBLEM_STATUSES:
                problem_pods.append({
                    "namespace": ns,
                    "pod": name,
                    "container": container_name,
                    "status": reason,
                    "message": waiting.get("message", ""),
                })

            terminated = cs.get("state", {}).get("terminated", {})
            term_reason = terminated.get("reason", "")
            if term_reason in PROBLEM_STATUSES:
                problem_pods.append({
                    "namespace": ns,
                    "pod": name,
                    "container": container_name,
                    "status": term_reason,
                    "message": terminated.get("message", ""),
                })

        # Check init container statuses
        for cs in pod.get("status", {}).get("initContainerStatuses", []):
            container_name = cs.get("name", "")
            waiting = cs.get("state", {}).get("waiting", {})
            reason = waiting.get("reason", "")
            if reason in PROBLEM_STATUSES:
                problem_pods.append({
                    "namespace": ns,
                    "pod": name,
                    "container": container_name,
                    "status": f"init:{reason}",
                    "message": waiting.get("message", ""),
                })

        # Phase-level checks
        if phase == "Pending" and not pod.get("status", {}).get("containerStatuses"):
            # Pods stuck in Pending with no containerStatuses (e.g. unschedulable)
            conditions = pod.get("status", {}).get("conditions", [])
            reason = next((c.get("reason", "") for c in conditions if c.get("type") == "PodScheduled" and c.get("status") == "False"), "")
            msg = reason if reason else "Pending (no container statuses yet)"
            problem_pods.append({"namespace": ns, "pod": name, "container": "", "status": "Pending", "message": msg})
        elif phase in ("Failed", "Unknown"):
            problem_pods.append({"namespace": ns, "pod": name, "container": "", "status": phase, "message": ""})

    if problem_pods:
        for pp in problem_pods:
            sev = STATUS_CRITICAL if _status_base(pp["status"]) in SEVERE_POD_STATUSES else STATUS_WARNING
            msg = f"[{pp['namespace']}] {pp['pod']} — {pp['status']}"
            report.add(Finding(section, sev, msg, _shorten(pp.get("message", ""))))

        if not args.skip_problem_pod_logs:
            log_section = "Problem Pod Logs"
            report.add(Finding(
                section,
                STATUS_OK,
                "Attempting to collect logs for pods in severe problem states (see 'Problem Pod Logs' section for results)",
            ))
            _collect_problem_pod_logs(
                report,
                log_section,
                problem_pods,
                tail_lines=args.problem_pod_log_tail,
                max_collections=args.max_problem_pod_log_collections,
            )
    else:
        report.add(Finding(section, STATUS_OK, "No pods in problem states"))


def check_deployments(report: DiagnosticsReport) -> None:
    """Checks whether deployments have the expected number of ready replicas."""
    section = "Deployments"
    logger.info("=== %s ===", section)

    dep_result = kubectl(
        "get", "deployments", "-A", "-o",
        "jsonpath={range .items[*]}{.metadata.namespace}|{.metadata.name}|{.spec.replicas}|{.status.readyReplicas}{\"\\n\"}{end}",
        timeout=KUBECTL_TIMEOUT,
    )
    report.log_raw("kubectl get deployments -A", (dep_result.stdout or "") + (dep_result.stderr or ""))

    if dep_result.returncode != 0:
        report.add(Finding(section, STATUS_CRITICAL, "Cannot list deployments", _shorten(dep_result.stderr or "")))
        return

    degraded: list[str] = []
    total = 0
    for line in (dep_result.stdout or "").strip().splitlines():
        parts = line.strip().split("|")
        if len(parts) < 4:
            continue
        total += 1
        ns, name, desired_str, ready_str = parts[0], parts[1], parts[2], parts[3]
        desired = int(desired_str) if desired_str.isdigit() else 0
        ready = int(ready_str) if ready_str.isdigit() else 0
        if desired > 0 and ready < desired:
            degraded.append(f"[{ns}] {name}: {ready}/{desired} ready")

    report.add(Finding(section, STATUS_OK, f"Total deployments: {total}"))

    if degraded:
        for d in degraded:
            report.add(Finding(section, STATUS_WARNING, f"Degraded: {d}"))
    else:
        report.add(Finding(section, STATUS_OK, "All deployments have desired replicas ready"))


def check_events(report: DiagnosticsReport) -> None:
    """Shows recent Kubernetes warning events (limited to top reasons)."""
    section = "Events"
    logger.info("=== %s ===", section)

    events_result = kubectl(
        "get", "events", "-A", "--field-selector=type=Warning",
        "--sort-by=.metadata.creationTimestamp",
        "-o", "json",
        timeout=KUBECTL_TIMEOUT,
    )
    report.log_raw("kubectl get events -A Warning", f"returncode={events_result.returncode}, len={len(events_result.stdout or '')}")

    if events_result.returncode != 0:
        report.add(Finding(section, STATUS_WARNING, "Cannot list warning events", _shorten(events_result.stderr or "")))
        return

    try:
        data = json.loads(events_result.stdout or "{}")
    except json.JSONDecodeError:
        report.add(Finding(section, STATUS_WARNING, "Failed to parse events JSON"))
        return

    items = data.get("items", [])
    if not items:
        report.add(Finding(section, STATUS_OK, "No warning events found"))
        return

    report.add(Finding(section, STATUS_OK, f"Total warning events: {len(items)}"))

    # Summarize top 10 reasons
    reason_counts: dict[str, int] = {}
    ns_counts: dict[str, int] = {}
    for ev in items:
        reason = ev.get("reason", "Unknown")
        ns = ev.get("metadata", {}).get("namespace", "<cluster>")
        reason_counts[reason] = reason_counts.get(reason, 0) + 1
        ns_counts[ns] = ns_counts.get(ns, 0) + 1

    top_reasons = sorted(reason_counts.items(), key=lambda x: x[1], reverse=True)[:10]
    top_ns = sorted(ns_counts.items(), key=lambda x: x[1], reverse=True)[:5]

    reasons_str = ", ".join(f"{r}({c})" for r, c in top_reasons)
    ns_str = ", ".join(f"{n}({c})" for n, c in top_ns)

    sev = STATUS_WARNING if len(items) > 50 else STATUS_OK
    report.add(Finding(section, sev, f"Top warning reasons: {reasons_str}"))
    report.add(Finding(section, STATUS_OK, f"Most affected namespaces: {ns_str}"))


def check_services_endpoints_ingress(report: DiagnosticsReport) -> None:
    """Checks services have backing endpoints and ingress resources are present."""
    section = "Services/Endpoints/Ingress"
    logger.info("=== %s ===", section)

    # Services summary
    svc_result = kubectl("get", "svc", "-A", "--no-headers", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl get svc -A", (svc_result.stdout or "") + (svc_result.stderr or ""))
    if svc_result.returncode == 0 and svc_result.stdout:
        svc_count = len([l for l in svc_result.stdout.strip().splitlines() if l.strip()])
        report.add(Finding(section, STATUS_OK, f"Total services: {svc_count}"))
    else:
        report.add(Finding(section, STATUS_WARNING, "Cannot list services"))

    # Endpoints — find empty ones
    ep_result = kubectl(
        "get", "endpoints", "-A", "-o",
        "jsonpath={range .items[*]}{.metadata.namespace}|{.metadata.name}|{.subsets}{\"\\n\"}{end}",
        timeout=KUBECTL_TIMEOUT,
    )
    report.log_raw("kubectl get endpoints -A", f"returncode={ep_result.returncode}")

    if ep_result.returncode == 0 and ep_result.stdout:
        empty_eps: list[str] = []
        for line in ep_result.stdout.strip().splitlines():
            parts = line.strip().split("|", 2)
            if len(parts) < 3:
                continue
            ns, name, subsets = parts[0], parts[1], parts[2].strip()
            if not subsets or subsets in ("", "[]", "<none>", "<nil>"):
                # Check allowlist (prefix match: an allowlist entry matches if the service name starts with it)
                allowlisted = any(
                    name == entry or name.startswith(entry)
                    for entry in EXPECTED_EMPTY_ENDPOINTS_ALLOWLIST.get(ns, [])
                )
                if not allowlisted:
                    empty_eps.append(f"[{ns}] {name}")

        if empty_eps:
            detail = "\n".join(empty_eps[:15])
            if len(empty_eps) > 15:
                detail += f"\n... and {len(empty_eps) - 15} more"
            report.add(Finding(section, STATUS_WARNING, f"Empty endpoints (non-allowlisted): {len(empty_eps)}", detail))
        else:
            report.add(Finding(section, STATUS_OK, "No unexpected empty endpoints"))
    else:
        report.add(Finding(section, STATUS_WARNING,
                            "Cannot list endpoints (kubectl failed)",
                            _shorten(ep_result.stderr or "")))

    # Ingress summary
    ing_result = kubectl("get", "ingress", "-A", "--no-headers", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl get ingress -A", (ing_result.stdout or "") + (ing_result.stderr or ""))

    if ing_result.returncode == 0:
        lines = [l for l in (ing_result.stdout or "").strip().splitlines() if l.strip()]
        if lines:
            report.add(Finding(section, STATUS_OK, f"Total ingress resources: {len(lines)}"))
        else:
            report.add(Finding(section, STATUS_OK, "No ingress resources found"))
    else:
        error_detail = (ing_result.stderr or ing_result.stdout or "").strip()
        report.add(Finding(section, STATUS_WARNING, "Cannot list ingress resources", _shorten(error_detail)))


def check_monitoring_stack(report: DiagnosticsReport, cluster: str, region: str, *, dynatrace_expected: bool = False) -> None:
    """Checks CloudWatch and Dynatrace monitoring integration in the cluster."""
    section = "Monitoring Stack"
    logger.info("=== %s ===", section)

    # amazon-cloudwatch namespace
    cw_ns = kubectl("get", "ns", "amazon-cloudwatch", timeout=KUBECTL_TIMEOUT_SHORT)
    if cw_ns.returncode == 0:
        report.add(Finding(section, STATUS_OK, "amazon-cloudwatch namespace exists"))
        cw_pods = kubectl("get", "pods", "-n", "amazon-cloudwatch", "--no-headers", timeout=KUBECTL_TIMEOUT_SHORT)
        report.log_raw("amazon-cloudwatch pods", (cw_pods.stdout or "") + (cw_pods.stderr or ""))
        if cw_pods.returncode == 0 and cw_pods.stdout:
            pod_lines = [l for l in cw_pods.stdout.strip().splitlines() if l.strip()]
            running = sum(1 for l in pod_lines if "Running" in l)
            report.add(Finding(section, STATUS_OK if running > 0 else STATUS_WARNING,
                                f"amazon-cloudwatch pods: {running}/{len(pod_lines)} Running"))
        else:
            report.add(Finding(section, STATUS_WARNING, "No pods found in amazon-cloudwatch namespace"))
    else:
        report.add(Finding(section, STATUS_WARNING, "amazon-cloudwatch namespace does not exist"))

    # dynatrace namespace
    dt_ns = kubectl("get", "ns", "dynatrace", timeout=KUBECTL_TIMEOUT_SHORT)
    if dt_ns.returncode == 0:
        report.add(Finding(section, STATUS_OK, "dynatrace namespace exists"))
        dt_pods = kubectl("get", "pods", "-n", "dynatrace", "--no-headers", timeout=KUBECTL_TIMEOUT_SHORT)
        report.log_raw("dynatrace pods", (dt_pods.stdout or "") + (dt_pods.stderr or ""))
        if dt_pods.returncode == 0 and dt_pods.stdout:
            pod_lines = [l for l in dt_pods.stdout.strip().splitlines() if l.strip()]
            running = sum(1 for l in pod_lines if "Running" in l)
            report.add(Finding(section, STATUS_OK if running > 0 else STATUS_WARNING,
                                f"dynatrace pods: {running}/{len(pod_lines)} Running"))
        else:
            report.add(Finding(section, STATUS_WARNING, "No pods found in dynatrace namespace"))
    else:
        sev = STATUS_WARNING if dynatrace_expected else STATUS_OK
        msg = "dynatrace namespace does not exist"
        if not dynatrace_expected:
            msg += " — skipping (normal if not deployed)"
        report.add(Finding(section, sev, msg))

    # CloudWatch Container Insights log groups
    log_prefix = f"/aws/containerinsights/{cluster}"
    lg_result = run_cmd_retry(
        ["aws", "logs", "describe-log-groups", "--log-group-name-prefix", log_prefix,
         "--region", region, "--query", "logGroups[].logGroupName", "--output", "json"],
        timeout=KUBECTL_TIMEOUT,
    )
    report.log_raw("aws logs describe-log-groups", (lg_result.stdout or "") + (lg_result.stderr or ""))

    if lg_result.returncode == 0 and lg_result.stdout:
        try:
            groups = json.loads(lg_result.stdout)
            if groups:
                report.add(Finding(section, STATUS_OK, f"Container Insights log groups: {', '.join(groups)}"))
            else:
                report.add(Finding(section, STATUS_WARNING, f"No Container Insights log groups for {log_prefix}"))
        except json.JSONDecodeError:
            report.add(Finding(section, STATUS_WARNING, "Cannot parse Container Insights log groups response"))
    else:
        report.add(Finding(section, STATUS_WARNING,
                            "Cannot query CloudWatch log groups (AWS API may be unreachable)",
                            _shorten(lg_result.stderr or "")))


def check_aws_eks(report: DiagnosticsReport, cluster: str, region: str) -> dict[str, Any]:
    """Reads EKS cluster metadata and node group info via AWS API."""
    section = "AWS/EKS Metadata"
    logger.info("=== %s ===", section)

    cluster_info: dict[str, Any] = {}

    # describe-cluster
    dc_result = run_cmd_retry(
        ["aws", "eks", "describe-cluster", "--name", cluster, "--region", region, "--output", "json"],
        timeout=KUBECTL_TIMEOUT,
    )
    report.log_raw("aws eks describe-cluster", f"returncode={dc_result.returncode}, len={len(dc_result.stdout or '')}")

    if dc_result.returncode == 0 and dc_result.stdout:
        try:
            cluster_data = json.loads(dc_result.stdout)
            c = cluster_data.get("cluster", {})
            cluster_info = c
            version = c.get("version", "?")
            status = c.get("status", "?")
            platform_version = c.get("platformVersion", "?")
            report.add(Finding(section, STATUS_OK,
                                f"EKS cluster: {cluster}, version={version}, status={status}, platform={platform_version}"))
        except json.JSONDecodeError:
            report.add(Finding(section, STATUS_WARNING, "Cannot parse describe-cluster JSON"))
    else:
        report.add(Finding(section, STATUS_WARNING,
                            "aws eks describe-cluster failed (connection issue?)",
                            _shorten(dc_result.stderr or "")))

    # list-nodegroups
    ng_result = run_cmd_retry(
        ["aws", "eks", "list-nodegroups", "--cluster-name", cluster, "--region", region, "--output", "json"],
        timeout=KUBECTL_TIMEOUT,
    )
    report.log_raw("aws eks list-nodegroups", (ng_result.stdout or "") + (ng_result.stderr or ""))

    if ng_result.returncode == 0 and ng_result.stdout:
        try:
            ngs = json.loads(ng_result.stdout).get("nodegroups", [])
            report.add(Finding(section, STATUS_OK, f"EKS node groups: {', '.join(ngs) if ngs else 'none'}"))
        except json.JSONDecodeError:
            report.add(Finding(section, STATUS_WARNING, "Cannot parse list-nodegroups JSON"))
    else:
        report.add(Finding(section, STATUS_WARNING, "aws eks list-nodegroups failed", _shorten(ng_result.stderr or "")))

    return cluster_info


def check_subnet_ip_capacity(report: DiagnosticsReport, cluster_info: dict[str, Any], cluster: str, region: str) -> None:
    """Checks whether EKS subnets have enough available IP addresses."""
    section = "Subnet/IP Capacity"
    logger.info("=== %s ===", section)

    subnet_ids: list[str] = []

    # Primary: from describe-cluster
    vpc_config = cluster_info.get("resourcesVpcConfig", {})
    subnet_ids = vpc_config.get("subnetIds", [])

    # Fallback: from nodes
    if not subnet_ids:
        logger.info("  describe-cluster subnets unavailable, falling back to node providerID extraction")
        report.add(Finding(section, STATUS_WARNING, "Using fallback: extracting subnets from node providerIDs"))

        node_result = kubectl(
            "get", "nodes", "-o", "jsonpath={range .items[*]}{.spec.providerID}{\"\\n\"}{end}",
            timeout=KUBECTL_TIMEOUT_SHORT,
        )
        report.log_raw("kubectl get nodes providerID", (node_result.stdout or "") + (node_result.stderr or ""))

        instance_ids: list[str] = []
        if node_result.returncode == 0 and node_result.stdout:
            for line in node_result.stdout.strip().splitlines():
                match = re.search(r"(i-[0-9a-f]+)", line)
                if match:
                    instance_ids.append(match.group(1))

        if instance_ids:
            di_result = run_cmd_retry(
                ["aws", "ec2", "describe-instances",
                 "--instance-ids"] + instance_ids +
                ["--region", region,
                 "--query", "Reservations[].Instances[].SubnetId",
                 "--output", "json"],
                timeout=KUBECTL_TIMEOUT,
            )
            report.log_raw("aws ec2 describe-instances (subnets)", (di_result.stdout or "") + (di_result.stderr or ""))

            if di_result.returncode == 0 and di_result.stdout:
                try:
                    subnet_ids = list(set(json.loads(di_result.stdout)))
                except (json.JSONDecodeError, TypeError):
                    pass
        else:
            report.add(Finding(section, STATUS_WARNING, "No EC2 instance IDs extracted from node providerIDs"))

    if not subnet_ids:
        report.add(Finding(section, STATUS_WARNING, "Cannot determine subnets for IP capacity check"))
        return

    # describe-subnets
    ds_result = run_cmd_retry(
        ["aws", "ec2", "describe-subnets",
         "--subnet-ids"] + subnet_ids +
        ["--region", region,
         "--query", "Subnets[].{SubnetId:SubnetId,AvailableIpAddressCount:AvailableIpAddressCount,CidrBlock:CidrBlock,AvailabilityZone:AvailabilityZone}",
         "--output", "json"],
        timeout=KUBECTL_TIMEOUT,
    )
    report.log_raw("aws ec2 describe-subnets", (ds_result.stdout or "") + (ds_result.stderr or ""))

    if ds_result.returncode == 0 and ds_result.stdout:
        try:
            subnets = json.loads(ds_result.stdout)
            for sn in subnets:
                avail = sn.get("AvailableIpAddressCount", 0)
                sid = sn.get("SubnetId", "?")
                cidr = sn.get("CidrBlock", "?")
                az = sn.get("AvailabilityZone", "?")
                sev = STATUS_OK if avail > 50 else (STATUS_WARNING if avail > 10 else STATUS_CRITICAL)
                report.add(Finding(section, sev,
                                    f"Subnet {sid} ({az}, {cidr}): {avail} IPs available"))
        except json.JSONDecodeError:
            report.add(Finding(section, STATUS_WARNING, "Cannot parse describe-subnets JSON"))
    else:
        report.add(Finding(section, STATUS_WARNING, "aws ec2 describe-subnets failed", _shorten(ds_result.stderr or "")))


def check_control_tower(report: DiagnosticsReport) -> None:
    """Optional: checks control-tower namespace if it exists. Detects PROMETHEUS_PORT collision."""
    section = "Control Tower"
    logger.info("=== %s ===", section)

    # Check if namespace exists — if not, this is normal for environments without control-tower
    ns_result = kubectl("get", "ns", "control-tower", timeout=KUBECTL_TIMEOUT_SHORT)
    if ns_result.returncode != 0:
        report.add(Finding(section, STATUS_OK,
                            "control-tower namespace does not exist — skipping (normal if not deployed)"))
        return

    report.add(Finding(section, STATUS_OK, "control-tower namespace exists"))

    # Get deployments
    dep_result = kubectl(
        "get", "deployments", "-n", "control-tower",
        "-o", "jsonpath={range .items[*]}{.metadata.name}|{.spec.replicas}|{.status.readyReplicas}|{.status.unavailableReplicas}{\"\\n\"}{end}",
        timeout=KUBECTL_TIMEOUT_SHORT,
    )
    report.log_raw("control-tower deployments", (dep_result.stdout or "") + (dep_result.stderr or ""))

    if dep_result.returncode == 0 and dep_result.stdout:
        for line in dep_result.stdout.strip().splitlines():
            parts = line.strip().split("|")
            if len(parts) < 4:
                continue
            name = parts[0]
            desired = int(parts[1]) if parts[1].isdigit() else 0
            ready = int(parts[2]) if parts[2].isdigit() else 0
            unavail = int(parts[3]) if parts[3].isdigit() else 0
            if desired > 0 and ready < desired:
                report.add(Finding(section, STATUS_WARNING,
                                    f"Deployment {name} degraded: {ready}/{desired} ready, {unavail} unavailable"))

    # Check for CrashLoopBackOff
    crashloop_pods: list[str] = []
    ct_pods_json = kubectl("get", "pods", "-n", "control-tower", "-o", "json", timeout=KUBECTL_TIMEOUT_SHORT)

    if ct_pods_json.returncode == 0 and ct_pods_json.stdout:
        try:
            pod_data = json.loads(ct_pods_json.stdout)
            for pod in pod_data.get("items", []):
                pod_name = pod.get("metadata", {}).get("name", "")
                for cs in pod.get("status", {}).get("containerStatuses", []):
                    waiting = cs.get("state", {}).get("waiting", {})
                    if waiting.get("reason") == "CrashLoopBackOff":
                        crashloop_pods.append(pod_name)
                        break
        except json.JSONDecodeError:
            report.add(Finding(section, STATUS_WARNING, "Failed to parse control-tower pod JSON"))

    if not crashloop_pods:
        report.add(Finding(section, STATUS_OK, "No CrashLoopBackOff pods in control-tower"))
        return

    report.add(Finding(section, STATUS_WARNING,
                        f"CrashLoopBackOff pods: {', '.join(crashloop_pods[:10])}"))

    # Fetch recent logs and search for known PROMETHEUS_PORT collision pattern
    prometheus_port_collision = False
    affected_deployments: list[str] = []

    for pod_name in crashloop_pods[:5]:  # Limit log fetching to avoid timeout
        matched_deployment = ""
        for dep in CONTROL_TOWER_DEPLOYMENTS:
            if pod_name.startswith(dep):
                matched_deployment = dep
                break

        log_result = kubectl(
            "logs", "-n", "control-tower", pod_name, "--tail=50", "--previous",
            timeout=KUBECTL_TIMEOUT_SHORT,
        )
        if log_result.returncode != 0:
            log_result = kubectl(
                "logs", "-n", "control-tower", pod_name, "--tail=50",
                timeout=KUBECTL_TIMEOUT_SHORT,
            )

        log_text = (log_result.stdout or "") + (log_result.stderr or "")
        report.log_raw(f"control-tower logs: {pod_name}", _shorten(log_text, 1000))

        # Search for PROMETHEUS_PORT collision pattern
        patterns = ["PROMETHEUS_PORT", "int_parsing", "ValidationError", "tcp://"]
        found_patterns: list[str] = []
        for pat in patterns:
            if pat.lower() in log_text.lower():
                found_patterns.append(pat)

        if found_patterns:
            prometheus_port_collision = True
            if matched_deployment and matched_deployment not in affected_deployments:
                affected_deployments.append(matched_deployment)

    if prometheus_port_collision:
        report.add(Finding(section, STATUS_WARNING,
                            "PROMETHEUS_PORT env collision detected. "
                            "App expects integer but Kubernetes injected service URL tcp://...:9090. "
                            f"Affected: {', '.join(affected_deployments) if affected_deployments else 'see pods above'}"))

        report.recommendations.append(
            "Control Tower fix: add 'enableServiceLinks: false' to affected deployment pod specs, "
            "or rename the app setting to CONTROL_TOWER_PROMETHEUS_PORT, "
            "or explicitly set PROMETHEUS_PORT=9090 in deployment env vars."
        )


# ---------------------------------------------------------------------------
# Report output
# ---------------------------------------------------------------------------

def print_summary(report: DiagnosticsReport) -> None:
    """Print a structured terminal summary with executive overview."""
    width = 90
    print("\n" + "=" * width)
    print("  EKS RUNTIME DIAGNOSTICS REPORT")
    print(f"  Environment: {report.env} | Cluster: {report.cluster} | Region: {report.region}")
    print(f"  Timestamp: {report.timestamp}")
    print("=" * width)

    status_icon = {"OK": "[OK]", "WARNING": "[WARN]", "CRITICAL": "[CRIT]"}
    overall_icon = status_icon.get(report.overall_status, "[?]")
    print(f"\n  OVERALL STATUS: {overall_icon} {report.overall_status}")
    print(f"  Critical: {report.critical_count}  |  Warning: {report.warning_count}")

    # Executive summary table
    print("\n" + "-" * width)
    print("  EXECUTIVE SUMMARY")
    print("-" * width)
    print(f"  {'Area':<30} {'Status':<10} {'Crit':<6} {'Warn':<6} Description")
    print(f"  {'-'*28}   {'-'*8} {'-'*4}   {'-'*4}   {'-'*30}")

    sections_seen: list[str] = []
    section_findings: dict[str, list[Finding]] = {}
    for f in report.findings:
        if f.section not in section_findings:
            sections_seen.append(f.section)
            section_findings[f.section] = []
        section_findings[f.section].append(f)

    for section in sections_seen:
        sec_status = report.section_status(section)
        c, w = report.section_counts(section)
        desc = SECTION_DESCRIPTIONS.get(section, "")[:40]
        icon = status_icon.get(sec_status, "[?]")
        print(f"  {section:<30} {icon:<10} {c:<6} {w:<6} {desc}")

    # Detailed sections
    print("\n" + "=" * width)
    print("  DETAILED FINDINGS")
    print("=" * width)

    for section in sections_seen:
        findings = section_findings[section]
        sec_status = report.section_status(section)
        section_icon = status_icon.get(sec_status, "[?]")

        desc = SECTION_DESCRIPTIONS.get(section, "")
        print(f"\n  {section_icon} {section}")
        if desc:
            print(f"      {desc}")

        for f in findings:
            icon = status_icon.get(f.status, "[ ]")
            msg_lines = f.message.split("\n")
            print(f"      {icon} {msg_lines[0]}")
            for extra_line in msg_lines[1:]:
                print(f"            {extra_line}")
            if f.details:
                detail_lines = f.details.split("\n")
                for dl in detail_lines[:3]:
                    print(f"            > {dl}")
                if len(detail_lines) > 3:
                    print(f"            > …({len(detail_lines) - 3} more lines)")

    if report.recommendations:
        print(f"\n  RECOMMENDATIONS")
        print("-" * width)
        for rec in report.recommendations:
            print(f"    • {rec}")

    print("\n" + "=" * width)
    print()


def save_reports(report: DiagnosticsReport, output_dir: Path) -> None:
    """Save summary.md, summary.json, and raw_outputs.txt."""
    output_dir.mkdir(parents=True, exist_ok=True)

    # --- summary.json ---
    json_path = output_dir / "summary.json"
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(report.to_dict(), f, indent=2, ensure_ascii=False)
    logger.info("Saved JSON report: %s", json_path)

    # --- summary.md ---
    md_path = output_dir / "summary.md"
    status_icon = {"OK": ":white_check_mark:", "WARNING": ":warning:", "CRITICAL": ":x:"}
    with open(md_path, "w", encoding="utf-8") as f:
        # A. Header / Run Context
        f.write("# EKS Runtime Diagnostics Report\n\n")
        f.write("| Field | Value |\n|---|---|\n")
        f.write(f"| Environment | `{report.env}` |\n")
        f.write(f"| Cluster | `{report.cluster}` |\n")
        f.write(f"| Region | `{report.region}` |\n")
        f.write(f"| Timestamp | `{report.timestamp}` |\n")
        f.write(f"| Overall Status | **{report.overall_status}** {status_icon.get(report.overall_status, '')} |\n")
        f.write(f"| Critical | {report.critical_count} |\n")
        f.write(f"| Warning | {report.warning_count} |\n\n")

        # B. Executive Summary
        f.write("## Executive Summary\n\n")
        f.write("| Area | Status | Crit | Warn | Description |\n")
        f.write("|---|---|---|---|---|\n")

        sections_seen: list[str] = []
        section_findings: dict[str, list[Finding]] = {}
        for finding in report.findings:
            if finding.section not in section_findings:
                sections_seen.append(finding.section)
                section_findings[finding.section] = []
            section_findings[finding.section].append(finding)

        for section in sections_seen:
            sec_status = report.section_status(section)
            c, w = report.section_counts(section)
            icon = status_icon.get(sec_status, "")
            desc = SECTION_DESCRIPTIONS.get(section, "").replace("|", "\\|")
            f.write(f"| {section} | {icon} {sec_status} | {c} | {w} | {desc} |\n")
        f.write("\n")

        # C. Detailed Sections
        for section in sections_seen:
            findings = section_findings[section]
            desc = SECTION_DESCRIPTIONS.get(section, "")

            f.write(f"## {section}\n\n")
            if desc:
                f.write(f"_{desc}_\n\n")

            f.write("| Status | Finding | Details |\n|---|---|---|\n")
            for finding in findings:
                icon = status_icon.get(finding.status, "")
                msg = finding.message.replace("|", "\\|").replace("\n", "<br>")
                det = finding.details.replace("|", "\\|").replace("\n", "<br>") if finding.details else ""
                f.write(f"| {icon} {finding.status} | {msg} | {det} |\n")
            f.write("\n")

        # Recommendations
        if report.recommendations:
            f.write("## Recommendations\n\n")
            for rec in report.recommendations:
                f.write(f"- {rec}\n")
            f.write("\n")

        # Footer
        f.write("---\n\n")
        f.write("_Report generated by EKS Runtime Diagnostics. All checks are read-only._\n")

    logger.info("Saved Markdown report: %s", md_path)

    # --- raw_outputs.txt ---
    raw_path = output_dir / "raw_outputs.txt"
    with open(raw_path, "w", encoding="utf-8") as f:
        f.write("EKS Runtime Diagnostics — Raw Command Outputs\n")
        f.write(f"Generated: {report.timestamp}\n")
        f.write(f"Environment: {report.env} | Cluster: {report.cluster} | Region: {report.region}\n")
        f.write("=" * 80 + "\n\n")
        for entry in report.raw_outputs:
            f.write(entry)
            f.write("\n")
    logger.info("Saved raw outputs: %s", raw_path)


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="EKS Runtime Diagnostics Tool — Kubernetes/EKS runtime health checks (read-only)",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=textwrap.dedent("""\
            Examples:
              python eks_runtime_diagnostics.py --env demo01 --cluster demo01-riai-eks --region us-east-1
              python eks_runtime_diagnostics.py --env demo02 --cluster demo02-riai-eks --region us-east-1
        """),
    )
    parser.add_argument("--env", required=True, help="Environment name (e.g. demo01, demo02)")
    parser.add_argument("--cluster", required=True, help="EKS cluster name (e.g. demo01-riai-eks)")
    parser.add_argument("--region", required=True, help="AWS region (e.g. us-east-1)")
    parser.add_argument("--output-dir", default="", help="Custom output directory for reports")
    parser.add_argument("--skip-aws", action="store_true", help="Skip AWS API checks (useful without AWS credentials)")
    parser.add_argument("--skip-control-tower", action="store_true", help="Skip control-tower namespace check")
    parser.add_argument("--dynatrace-expected", action="store_true", help="Treat missing dynatrace namespace as WARNING instead of OK")
    parser.add_argument("--json-only", action="store_true", help="Only output JSON to stdout (for CI integration)")
    parser.add_argument(
        "--skip-problem-pod-logs",
        action="store_true",
        help="Skip fetching logs for pods in severe problem states",
    )
    parser.add_argument(
        "--problem-pod-log-tail",
        type=int,
        default=DEFAULT_PROBLEM_POD_LOG_TAIL,
        help="Number of recent log lines to fetch per problematic pod/container (default: 100)",
    )
    parser.add_argument(
        "--max-problem-pod-log-collections",
        type=int,
        default=DEFAULT_MAX_PROBLEM_POD_LOG_COLLECTIONS,
        help="Maximum number of problematic pod/container logs to fetch (default: 8)",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    timestamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")

    report = DiagnosticsReport(
        timestamp=timestamp,
        env=args.env,
        cluster=args.cluster,
        region=args.region,
    )

    logger.info("Starting EKS Runtime Diagnostics for %s (%s) in %s", args.env, args.cluster, args.region)

    if args.problem_pod_log_tail < 1:
        logger.error("--problem-pod-log-tail must be >= 1")
        return 2
    if args.max_problem_pod_log_collections < 1:
        logger.error("--max-problem-pod-log-collections must be >= 1")
        return 2

    # --- Cluster access ---
    try:
        check_cluster_access(report, args)
    except Exception as exc:
        report.add(Finding("Cluster Access", STATUS_CRITICAL, f"Exception: {exc}"))

    # --- Namespace baseline ---
    try:
        check_namespace_baseline(report)
    except Exception as exc:
        report.add(Finding("Namespace Baseline", STATUS_CRITICAL, f"Exception: {exc}"))

    # --- Nodes ---
    try:
        check_nodes(report)
    except Exception as exc:
        report.add(Finding("Nodes", STATUS_CRITICAL, f"Exception: {exc}"))

    # --- Metrics ---
    try:
        check_metrics(report)
    except Exception as exc:
        report.add(Finding("Metrics", STATUS_WARNING, f"Exception: {exc}"))

    # --- Pods ---
    try:
        check_pods(report, args)
    except Exception as exc:
        report.add(Finding("Pods", STATUS_CRITICAL, f"Exception: {exc}"))

    # --- Deployments ---
    try:
        check_deployments(report)
    except Exception as exc:
        report.add(Finding("Deployments", STATUS_CRITICAL, f"Exception: {exc}"))

    # --- Events ---
    try:
        check_events(report)
    except Exception as exc:
        report.add(Finding("Events", STATUS_WARNING, f"Exception: {exc}"))

    # --- Services / endpoints / ingress ---
    try:
        check_services_endpoints_ingress(report)
    except Exception as exc:
        report.add(Finding("Services/Endpoints/Ingress", STATUS_WARNING, f"Exception: {exc}"))

    # --- Monitoring stack ---
    try:
        check_monitoring_stack(report, args.cluster, args.region, dynatrace_expected=args.dynatrace_expected)
    except Exception as exc:
        report.add(Finding("Monitoring Stack", STATUS_WARNING, f"Exception: {exc}"))

    # --- AWS/EKS metadata ---
    cluster_info: dict[str, Any] = {}
    if not args.skip_aws:
        try:
            cluster_info = check_aws_eks(report, args.cluster, args.region)
        except Exception as exc:
            report.add(Finding("AWS/EKS Metadata", STATUS_WARNING, f"Exception: {exc}"))
    else:
        report.add(Finding("AWS/EKS Metadata", STATUS_OK, "Skipped (--skip-aws)"))

    # --- Subnet/IP capacity ---
    if not args.skip_aws:
        try:
            check_subnet_ip_capacity(report, cluster_info, args.cluster, args.region)
        except Exception as exc:
            report.add(Finding("Subnet/IP Capacity", STATUS_WARNING, f"Exception: {exc}"))
    else:
        report.add(Finding("Subnet/IP Capacity", STATUS_OK, "Skipped (--skip-aws)"))

    # --- Control Tower (optional) ---
    if not args.skip_control_tower:
        try:
            check_control_tower(report)
        except Exception as exc:
            report.add(Finding("Control Tower", STATUS_WARNING, f"Exception: {exc}"))
    else:
        report.add(Finding("Control Tower", STATUS_OK, "Skipped (--skip-control-tower)"))

    # --- Output ---
    if args.json_only:
        print(json.dumps(report.to_dict(), indent=2))
    else:
        print_summary(report)

    # Save reports
    if args.output_dir:
        output_dir = Path(args.output_dir)
    else:
        output_dir = REPO_ROOT / "reports" / "eks_runtime_diagnostics" / args.env / timestamp

    try:
        save_reports(report, output_dir)
    except Exception as exc:
        logger.error("Failed to save reports: %s", exc)

    logger.info("Diagnostics complete. Overall status: %s", report.overall_status)

    # Exit code: 0 for OK, 1 for WARNING, 2 for CRITICAL
    if report.overall_status == STATUS_CRITICAL:
        return 2
    elif report.overall_status == STATUS_WARNING:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
