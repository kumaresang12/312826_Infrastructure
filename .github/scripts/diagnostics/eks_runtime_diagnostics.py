#!/usr/bin/env python3
"""EKS Runtime Diagnostics Tool for RIAI demo environments.

A reusable, read-only runtime diagnostics tool that inspects an EKS cluster
and immediately reports OK / WARNING / CRITICAL findings.

Designed for demo01 and demo02 environments.  All operations are strictly
read-only — no kubectl apply/delete/patch/edit/scale/rollout restart.

Usage examples:
    python .github/scripts/diagnostics/eks_runtime_diagnostics.py \\
        --env demo01 --cluster demo01-riai-eks --region us-east-1 \\
        --domain https://demo01.riai-le.accenture.com

    python .github/scripts/diagnostics/eks_runtime_diagnostics.py \\
        --env demo02 --cluster demo02-riai-eks --region us-east-1 \\
        --domain https://demo02.riai-le.accenture.com
"""

from __future__ import annotations

import argparse
import datetime
import json
import logging
import os
import re
import ssl
import subprocess
import sys
import textwrap
import time
import urllib.error
import urllib.request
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
HTTP_TIMEOUT = 15  # seconds
KUBECTL_TIMEOUT = 60
KUBECTL_TIMEOUT_SHORT = 30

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
EXPECTED_EMPTY_ENDPOINTS_ALLOWLIST = {
    "amazon-cloudwatch": [
        "cloudwatch-agent-windows",
        "dcgm-exporter-service",
        "neuron-monitor-service",
    ],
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
    domain: str = ""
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

    def to_dict(self) -> dict[str, Any]:
        checks: dict[str, list[dict[str, str]]] = {}
        for f in self.findings:
            checks.setdefault(f.section, []).append(f.to_dict())
        return {
            "timestamp": self.timestamp,
            "env": self.env,
            "cluster": self.cluster,
            "region": self.region,
            "domain": self.domain,
            "overall_status": self.overall_status,
            "critical_count": self.critical_count,
            "warning_count": self.warning_count,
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


def http_get(url: str, timeout: int = HTTP_TIMEOUT) -> tuple[int, str]:
    """Perform an HTTP GET request. Returns (status_code, body). On failure returns (-1, error_text)."""
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE
    try:
        req = urllib.request.Request(url, method="GET")
        with urllib.request.urlopen(req, timeout=timeout, context=ctx) as resp:  # noqa: S310
            body = resp.read().decode("utf-8", errors="replace")
            return resp.status, body
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read().decode("utf-8", errors="replace") if exc.fp else str(exc)
    except Exception as exc:  # noqa: BLE001
        return -1, str(exc)


def _shorten(text: str, max_len: int = 300) -> str:
    """Return truncated text for display."""
    text = text.strip()
    if len(text) <= max_len:
        return text
    return text[:max_len] + " …(truncated)"


# ---------------------------------------------------------------------------
# Check functions — each appends findings to *report*
# ---------------------------------------------------------------------------

def check_cluster_access(report: DiagnosticsReport, args: argparse.Namespace) -> None:
    """A. Context / access checks."""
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
        report.add(Finding(section, STATUS_OK, f"Context appears to match target cluster '{args.cluster}'"))

    # Verify API connectivity
    ver_result = kubectl("version", "--short", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl version --short", (ver_result.stdout or "") + (ver_result.stderr or ""))
    if ver_result.returncode != 0:
        # Try without --short (deprecated flag in newer kubectl)
        ver_result = kubectl("version", timeout=KUBECTL_TIMEOUT_SHORT)
        report.log_raw("kubectl version", (ver_result.stdout or "") + (ver_result.stderr or ""))

    if ver_result.returncode == 0:
        report.add(Finding(section, STATUS_OK, "kubectl API connectivity OK"))
    else:
        report.add(Finding(section, STATUS_CRITICAL, "kubectl cannot reach cluster API", _shorten(ver_result.stderr or "")))


def check_nodes(report: DiagnosticsReport) -> None:
    """B. Nodes / metrics checks."""
    section = "Nodes"
    logger.info("=== %s ===", section)

    # Node list
    nodes_result = kubectl("get", "nodes", "-o", "wide", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl get nodes -o wide", (nodes_result.stdout or "") + (nodes_result.stderr or ""))

    if nodes_result.returncode != 0:
        report.add(Finding(section, STATUS_CRITICAL, "Cannot list nodes", _shorten(nodes_result.stderr or "")))
        return

    report.add(Finding(section, STATUS_OK, "Node list retrieved successfully"))

    # Node conditions via JSON
    cond_result = kubectl(
        "get", "nodes", "-o",
        "jsonpath={range .items[*]}{.metadata.name}|{range .status.conditions[*]}{.type}={.status},{end}\\n{end}",
        timeout=KUBECTL_TIMEOUT_SHORT,
    )
    report.log_raw("kubectl get nodes conditions", (cond_result.stdout or "") + (cond_result.stderr or ""))

    if cond_result.returncode == 0 and cond_result.stdout:
        for line in cond_result.stdout.strip().splitlines():
            line = line.strip()
            if not line or "|" not in line:
                continue
            node_name, conditions_str = line.split("|", 1)
            conditions = dict(
                c.split("=", 1) for c in conditions_str.strip(",").split(",") if "=" in c
            )
            # Check conditions
            if conditions.get("Ready") != "True":
                report.add(Finding(section, STATUS_CRITICAL, f"Node {node_name} is NOT Ready"))
            else:
                report.add(Finding(section, STATUS_OK, f"Node {node_name} is Ready"))

            for pressure in ("MemoryPressure", "DiskPressure", "PIDPressure"):
                val = conditions.get(pressure, "")
                if val == "True":
                    report.add(Finding(section, STATUS_WARNING, f"Node {node_name} has {pressure}=True"))


def check_metrics(report: DiagnosticsReport) -> None:
    """B (cont). Metrics-server / top nodes / top pods."""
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
        report.add(Finding(section, STATUS_WARNING, "metrics-server not found in kube-system — kubectl top will be unavailable"))

    if metrics_available:
        # Top nodes
        top_nodes = kubectl("top", "nodes", "--no-headers", timeout=KUBECTL_TIMEOUT_SHORT)
        report.log_raw("kubectl top nodes", (top_nodes.stdout or "") + (top_nodes.stderr or ""))
        if top_nodes.returncode == 0 and top_nodes.stdout:
            report.add(Finding(section, STATUS_OK, "Node resource usage retrieved", _shorten(top_nodes.stdout)))
        else:
            report.add(Finding(section, STATUS_WARNING, "kubectl top nodes returned no data"))

        # Top pods sorted by CPU
        top_pods_cpu = kubectl("top", "pods", "-A", "--sort-by=cpu", "--no-headers", timeout=KUBECTL_TIMEOUT)
        report.log_raw("kubectl top pods -A --sort-by=cpu", (top_pods_cpu.stdout or "") + (top_pods_cpu.stderr or ""))
        if top_pods_cpu.returncode == 0 and top_pods_cpu.stdout:
            lines = top_pods_cpu.stdout.strip().splitlines()
            top5 = "\n".join(lines[:5])
            report.add(Finding(section, STATUS_OK, f"Top 5 pods by CPU:\n{top5}"))

        # Top pods sorted by memory
        top_pods_mem = kubectl("top", "pods", "-A", "--sort-by=memory", "--no-headers", timeout=KUBECTL_TIMEOUT)
        report.log_raw("kubectl top pods -A --sort-by=memory", (top_pods_mem.stdout or "") + (top_pods_mem.stderr or ""))
        if top_pods_mem.returncode == 0 and top_pods_mem.stdout:
            lines = top_pods_mem.stdout.strip().splitlines()
            top5 = "\n".join(lines[:5])
            report.add(Finding(section, STATUS_OK, f"Top 5 pods by memory:\n{top5}"))


def check_pods(report: DiagnosticsReport) -> None:
    """C. Pods — detect problem statuses."""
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
            waiting = cs.get("state", {}).get("waiting", {})
            reason = waiting.get("reason", "")
            if reason in PROBLEM_STATUSES:
                problem_pods.append({"namespace": ns, "pod": name, "status": reason, "message": waiting.get("message", "")})

            terminated = cs.get("state", {}).get("terminated", {})
            term_reason = terminated.get("reason", "")
            if term_reason in PROBLEM_STATUSES:
                problem_pods.append({"namespace": ns, "pod": name, "status": term_reason, "message": terminated.get("message", "")})

        # Check init container statuses
        for cs in pod.get("status", {}).get("initContainerStatuses", []):
            waiting = cs.get("state", {}).get("waiting", {})
            reason = waiting.get("reason", "")
            if reason in PROBLEM_STATUSES:
                problem_pods.append({"namespace": ns, "pod": name, "status": f"init:{reason}", "message": waiting.get("message", "")})

        # Phase-level checks
        if phase in ("Failed", "Unknown"):
            problem_pods.append({"namespace": ns, "pod": name, "status": phase, "message": ""})

    if problem_pods:
        for pp in problem_pods:
            sev = STATUS_CRITICAL if pp["status"] in ("CrashLoopBackOff", "OOMKilled", "Failed", "Error") else STATUS_WARNING
            msg = f"[{pp['namespace']}] {pp['pod']} — {pp['status']}"
            report.add(Finding(section, sev, msg, _shorten(pp.get("message", ""))))
    else:
        report.add(Finding(section, STATUS_OK, "No pods in problem states"))


def check_deployments(report: DiagnosticsReport) -> None:
    """C (cont). Deployments — detect degraded replicas."""
    section = "Deployments"
    logger.info("=== %s ===", section)

    dep_result = kubectl(
        "get", "deployments", "-A", "-o",
        "jsonpath={range .items[*]}{.metadata.namespace}|{.metadata.name}|{.spec.replicas}|{.status.readyReplicas}\\n{end}",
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
            report.add(Finding(section, STATUS_WARNING, f"Degraded deployment: {d}"))
    else:
        report.add(Finding(section, STATUS_OK, "All deployments have desired replicas ready"))


def check_events(report: DiagnosticsReport) -> None:
    """D. Recent warning events across all namespaces."""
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

    # Summarize top reasons
    reason_counts: dict[str, int] = {}
    ns_counts: dict[str, int] = {}
    for ev in items:
        reason = ev.get("reason", "Unknown")
        ns = ev.get("metadata", {}).get("namespace", "<cluster>")
        reason_counts[reason] = reason_counts.get(reason, 0) + 1
        ns_counts[ns] = ns_counts.get(ns, 0) + 1

    top_reasons = sorted(reason_counts.items(), key=lambda x: x[1], reverse=True)[:10]
    top_ns = sorted(ns_counts.items(), key=lambda x: x[1], reverse=True)[:10]

    reasons_str = ", ".join(f"{r}({c})" for r, c in top_reasons)
    ns_str = ", ".join(f"{n}({c})" for n, c in top_ns)

    report.add(Finding(section, STATUS_WARNING if len(items) > 50 else STATUS_OK,
                        f"Top warning reasons: {reasons_str}"))
    report.add(Finding(section, STATUS_OK, f"Affected namespaces: {ns_str}"))


def check_services_endpoints_ingress(report: DiagnosticsReport) -> None:
    """E. Services / endpoints / ingress."""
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
        "jsonpath={range .items[*]}{.metadata.namespace}|{.metadata.name}|{.subsets}\\n{end}",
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
                # Check allowlist
                allowlisted = name in EXPECTED_EMPTY_ENDPOINTS_ALLOWLIST.get(ns, [])
                if not allowlisted:
                    empty_eps.append(f"[{ns}] {name}")

        if empty_eps:
            detail = "\n".join(empty_eps[:20])
            if len(empty_eps) > 20:
                detail += f"\n... and {len(empty_eps) - 20} more"
            report.add(Finding(section, STATUS_WARNING, f"Empty endpoints (non-allowlisted): {len(empty_eps)}", detail))
        else:
            report.add(Finding(section, STATUS_OK, "No unexpected empty endpoints"))

    # EndpointSlices summary
    eps_result = kubectl("get", "endpointslices", "-A", "--no-headers", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl get endpointslices -A", f"returncode={eps_result.returncode}")

    if eps_result.returncode == 0 and eps_result.stdout:
        eps_count = len([l for l in eps_result.stdout.strip().splitlines() if l.strip()])
        report.add(Finding(section, STATUS_OK, f"Total EndpointSlices: {eps_count}"))

    # Ingress summary
    ing_result = kubectl("get", "ingress", "-A", "--no-headers", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("kubectl get ingress -A", (ing_result.stdout or "") + (ing_result.stderr or ""))

    if ing_result.returncode == 0 and ing_result.stdout:
        lines = [l for l in ing_result.stdout.strip().splitlines() if l.strip()]
        report.add(Finding(section, STATUS_OK, f"Total ingress resources: {len(lines)}"))
    else:
        report.add(Finding(section, STATUS_OK, "No ingress resources found or cannot list"))


def check_monitoring_stack(report: DiagnosticsReport, cluster: str, region: str) -> None:
    """F. Monitoring stack — metrics-server, CloudWatch, Dynatrace."""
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
        report.add(Finding(section, STATUS_WARNING, "dynatrace namespace does not exist"))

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
                report.add(Finding(section, STATUS_WARNING, f"No Container Insights log groups found for {log_prefix}"))
        except json.JSONDecodeError:
            report.add(Finding(section, STATUS_WARNING, "Cannot parse Container Insights log groups response"))
    else:
        report.add(Finding(section, STATUS_WARNING,
                            "Cannot query CloudWatch log groups (AWS API may be unreachable)",
                            _shorten(lg_result.stderr or "")))


def check_external_health(report: DiagnosticsReport, domain: str) -> None:
    """G. External component health checks."""
    section = "External Health"
    logger.info("=== %s ===", section)

    if not domain:
        report.add(Finding(section, STATUS_WARNING, "No domain provided, skipping external health checks"))
        return

    # Strip trailing slash
    domain = domain.rstrip("/")

    endpoints = [
        ("/riai/canvas-backend/health", "Canvas Backend"),
        ("/riai/canvas-web/health", "Canvas Web"),
        ("/riai/tools/health", "Tools API"),
        ("/riai/enterprise-memory/", "Enterprise Memory"),
        ("/riai/integration-hub/openapi.json", "Integration Hub"),
    ]

    for path, name in endpoints:
        url = f"{domain}{path}"
        logger.info("  HTTP GET %s", url)
        status_code, body = http_get(url)
        report.log_raw(f"HTTP GET {url}", f"status={status_code}\n{_shorten(body, 500)}")

        if status_code == 200:
            report.add(Finding(section, STATUS_OK, f"{name}: HTTP 200 OK"))
        elif status_code == -1:
            report.add(Finding(section, STATUS_CRITICAL, f"{name}: Connection failed", _shorten(body)))
        elif 500 <= status_code < 600:
            report.add(Finding(section, STATUS_CRITICAL, f"{name}: HTTP {status_code}", _shorten(body)))
        elif status_code in (401, 403):
            report.add(Finding(section, STATUS_OK, f"{name}: HTTP {status_code} (auth-protected but reachable)"))
        elif status_code == 404:
            report.add(Finding(section, STATUS_WARNING, f"{name}: HTTP 404 — endpoint not found"))
        else:
            report.add(Finding(section, STATUS_WARNING, f"{name}: HTTP {status_code}", _shorten(body)))


def check_aws_eks(report: DiagnosticsReport, cluster: str, region: str) -> dict[str, Any]:
    """H. AWS-only read-only checks. Returns cluster info dict for downstream use."""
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
    """I. Subnet/IP capacity — primary via describe-cluster subnets, fallback via node providerIDs."""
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
            "get", "nodes", "-o", "jsonpath={range .items[*]}{.spec.providerID}\\n{end}",
            timeout=KUBECTL_TIMEOUT_SHORT,
        )
        report.log_raw("kubectl get nodes providerID", (node_result.stdout or "") + (node_result.stderr or ""))

        instance_ids: list[str] = []
        if node_result.returncode == 0 and node_result.stdout:
            for line in node_result.stdout.strip().splitlines():
                # format: aws:///us-east-1a/i-0abc123...
                match = re.search(r"(i-[0-9a-f]+)", line)
                if match:
                    instance_ids.append(match.group(1))

        if instance_ids:
            # describe-instances to get subnets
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
    """J. Control Tower specific diagnostics."""
    section = "Control Tower"
    logger.info("=== %s ===", section)

    # Check if namespace exists
    ns_result = kubectl("get", "ns", "control-tower", timeout=KUBECTL_TIMEOUT_SHORT)
    if ns_result.returncode != 0:
        report.add(Finding(section, STATUS_OK, "control-tower namespace does not exist — skipping"))
        return

    report.add(Finding(section, STATUS_OK, "control-tower namespace exists"))

    # Get pods
    pods_result = kubectl("get", "pods", "-n", "control-tower", "--no-headers", "-o", "wide", timeout=KUBECTL_TIMEOUT_SHORT)
    report.log_raw("control-tower pods", (pods_result.stdout or "") + (pods_result.stderr or ""))

    if pods_result.returncode == 0 and pods_result.stdout:
        lines = [l.strip() for l in pods_result.stdout.strip().splitlines() if l.strip()]
        report.add(Finding(section, STATUS_OK, f"control-tower pods count: {len(lines)}"))
    else:
        report.add(Finding(section, STATUS_WARNING, "Cannot list control-tower pods"))

    # Get deployments
    dep_result = kubectl(
        "get", "deployments", "-n", "control-tower",
        "-o", "jsonpath={range .items[*]}{.metadata.name}|{.spec.replicas}|{.status.readyReplicas}|{.status.unavailableReplicas}\\n{end}",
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
                report.add(Finding(section, STATUS_CRITICAL,
                                    f"Deployment {name} degraded: {ready}/{desired} ready, {unavail} unavailable"))

    # Check for CrashLoopBackOff in known control-tower pods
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
        report.add(Finding(section, STATUS_OK, "No CrashLoopBackOff pods detected in control-tower"))
        return

    report.add(Finding(section, STATUS_CRITICAL,
                        f"CrashLoopBackOff pods in control-tower: {', '.join(crashloop_pods)}"))

    # Fetch recent logs from affected pods and search for known patterns
    prometheus_port_collision = False
    affected_deployments: list[str] = []

    for pod_name in crashloop_pods:
        # Match against known deployment prefixes
        matched_deployment = ""
        for dep in CONTROL_TOWER_DEPLOYMENTS:
            if pod_name.startswith(dep):
                matched_deployment = dep
                break

        log_result = kubectl(
            "logs", "-n", "control-tower", pod_name, "--tail=100", "--previous",
            timeout=KUBECTL_TIMEOUT_SHORT,
        )
        # If --previous fails (no previous container), try current logs
        if log_result.returncode != 0:
            log_result = kubectl(
                "logs", "-n", "control-tower", pod_name, "--tail=100",
                timeout=KUBECTL_TIMEOUT_SHORT,
            )

        log_text = (log_result.stdout or "") + (log_result.stderr or "")
        report.log_raw(f"control-tower logs: {pod_name}", _shorten(log_text, 2000))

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
            report.add(Finding(section, STATUS_CRITICAL,
                                f"Pod {pod_name}: log patterns found: {', '.join(found_patterns)}",
                                f"Indicates PROMETHEUS_PORT env var collision"))

    if prometheus_port_collision:
        report.add(Finding(section, STATUS_CRITICAL,
                            "control-tower CrashLoopBackOff caused by PROMETHEUS_PORT env collision. "
                            "App expects integer, but Kubernetes injected service URL tcp://...:9090. "
                            f"Affected deployments: {', '.join(affected_deployments) if affected_deployments else 'see pods above'}"))

        recommendations = [
            "PROMETHEUS_PORT collision fix options:",
            "  1. Add 'enableServiceLinks: false' to affected deployment pod specs",
            "  2. Rename the application setting to CONTROL_TOWER_PROMETHEUS_PORT or METRICS_PORT",
            "  3. Explicitly set PROMETHEUS_PORT=9090 in the deployment env vars (overrides the service injection)",
        ]
        for rec in recommendations:
            report.recommendations.append(rec)

        report.add(Finding(section, STATUS_CRITICAL,
                            "Suggested fix: add enableServiceLinks: false to affected deployments, "
                            "or rename the PROMETHEUS_PORT app setting, "
                            "or explicitly set PROMETHEUS_PORT=9090 in deployment env vars"))


# ---------------------------------------------------------------------------
# Report output
# ---------------------------------------------------------------------------

def print_summary(report: DiagnosticsReport) -> None:
    """Print a clear terminal summary."""
    width = 90
    print("\n" + "=" * width)
    print(f"  EKS RUNTIME DIAGNOSTICS REPORT")
    print(f"  Environment: {report.env} | Cluster: {report.cluster} | Region: {report.region}")
    print(f"  Domain: {report.domain}")
    print(f"  Timestamp: {report.timestamp}")
    print("=" * width)

    status_icon = {"OK": "[OK]", "WARNING": "[WARN]", "CRITICAL": "[CRIT]"}
    overall_icon = status_icon.get(report.overall_status, "[?]")
    print(f"\n  OVERALL STATUS: {overall_icon} {report.overall_status}")
    print(f"  Critical: {report.critical_count}  |  Warning: {report.warning_count}")
    print("-" * width)

    # Group findings by section
    sections_seen: list[str] = []
    section_findings: dict[str, list[Finding]] = {}
    for f in report.findings:
        if f.section not in section_findings:
            sections_seen.append(f.section)
            section_findings[f.section] = []
        section_findings[f.section].append(f)

    for section in sections_seen:
        findings = section_findings[section]
        # Determine section-level status
        section_status = STATUS_OK
        for f in findings:
            if SEVERITY_ORDER.get(f.status, 0) > SEVERITY_ORDER.get(section_status, 0):
                section_status = f.status

        section_icon = status_icon.get(section_status, "[?]")
        print(f"\n  {section_icon} {section}")

        for f in findings:
            icon = status_icon.get(f.status, "[ ]")
            # Indent multi-line messages
            msg_lines = f.message.split("\n")
            print(f"      {icon} {msg_lines[0]}")
            for extra_line in msg_lines[1:]:
                print(f"            {extra_line}")
            if f.details:
                detail_lines = f.details.split("\n")
                for dl in detail_lines[:5]:
                    print(f"            > {dl}")
                if len(detail_lines) > 5:
                    print(f"            > …({len(detail_lines) - 5} more lines)")

    if report.recommendations:
        print(f"\n  RECOMMENDATIONS")
        print("-" * width)
        for rec in report.recommendations:
            print(f"    - {rec}")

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
        f.write(f"# EKS Runtime Diagnostics Report\n\n")
        f.write(f"| Field | Value |\n|---|---|\n")
        f.write(f"| Environment | {report.env} |\n")
        f.write(f"| Cluster | {report.cluster} |\n")
        f.write(f"| Region | {report.region} |\n")
        f.write(f"| Domain | {report.domain} |\n")
        f.write(f"| Timestamp | {report.timestamp} |\n")
        f.write(f"| Overall Status | **{report.overall_status}** {status_icon.get(report.overall_status, '')} |\n")
        f.write(f"| Critical | {report.critical_count} |\n")
        f.write(f"| Warning | {report.warning_count} |\n\n")

        # Group by section
        sections_seen: list[str] = []
        section_findings: dict[str, list[Finding]] = {}
        for finding in report.findings:
            if finding.section not in section_findings:
                sections_seen.append(finding.section)
                section_findings[finding.section] = []
            section_findings[finding.section].append(finding)

        for section in sections_seen:
            findings = section_findings[section]
            f.write(f"## {section}\n\n")
            f.write("| Status | Finding | Details |\n|---|---|---|\n")
            for finding in findings:
                icon = status_icon.get(finding.status, "")
                # Escape pipes in message/details for markdown table
                msg = finding.message.replace("|", "\\|").replace("\n", "<br>")
                det = finding.details.replace("|", "\\|").replace("\n", "<br>") if finding.details else ""
                f.write(f"| {icon} {finding.status} | {msg} | {det} |\n")
            f.write("\n")

        if report.recommendations:
            f.write("## Recommendations\n\n")
            for rec in report.recommendations:
                f.write(f"- {rec}\n")
            f.write("\n")

    logger.info("Saved Markdown report: %s", md_path)

    # --- raw_outputs.txt ---
    raw_path = output_dir / "raw_outputs.txt"
    with open(raw_path, "w", encoding="utf-8") as f:
        f.write(f"EKS Runtime Diagnostics — Raw Command Outputs\n")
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
        description="EKS Runtime Diagnostics Tool for RIAI environments",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=textwrap.dedent("""\
            Examples:
              python eks_runtime_diagnostics.py --env demo01 --cluster demo01-riai-eks --region us-east-1 --domain https://demo01.riai-le.accenture.com
              python eks_runtime_diagnostics.py --env demo02 --cluster demo02-riai-eks --region us-east-1 --domain https://demo02.riai-le.accenture.com
        """),
    )
    parser.add_argument("--env", required=True, help="Environment name (e.g. demo01, demo02)")
    parser.add_argument("--cluster", required=True, help="EKS cluster name (e.g. demo01-riai-eks)")
    parser.add_argument("--region", required=True, help="AWS region (e.g. us-east-1)")
    parser.add_argument("--domain", default="", help="Base domain URL for external health checks")
    parser.add_argument("--output-dir", default="", help="Custom output directory for reports (default: reports/eks_runtime_diagnostics/<env>/<timestamp>)")
    parser.add_argument("--skip-aws", action="store_true", help="Skip AWS API checks (useful without AWS credentials)")
    parser.add_argument("--skip-external", action="store_true", help="Skip external HTTP health checks")
    parser.add_argument("--json-only", action="store_true", help="Only output JSON to stdout (for CI integration)")
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    timestamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")

    report = DiagnosticsReport(
        timestamp=timestamp,
        env=args.env,
        cluster=args.cluster,
        region=args.region,
        domain=args.domain,
    )

    logger.info("Starting EKS Runtime Diagnostics for %s (%s) in %s", args.env, args.cluster, args.region)

    # --- A. Cluster access ---
    try:
        check_cluster_access(report, args)
    except Exception as exc:
        report.add(Finding("Cluster Access", STATUS_CRITICAL, f"Exception during cluster access check: {exc}"))

    # --- B. Nodes ---
    try:
        check_nodes(report)
    except Exception as exc:
        report.add(Finding("Nodes", STATUS_CRITICAL, f"Exception during nodes check: {exc}"))

    # --- B (cont). Metrics ---
    try:
        check_metrics(report)
    except Exception as exc:
        report.add(Finding("Metrics", STATUS_WARNING, f"Exception during metrics check: {exc}"))

    # --- C. Pods ---
    try:
        check_pods(report)
    except Exception as exc:
        report.add(Finding("Pods", STATUS_CRITICAL, f"Exception during pods check: {exc}"))

    # --- C (cont). Deployments ---
    try:
        check_deployments(report)
    except Exception as exc:
        report.add(Finding("Deployments", STATUS_CRITICAL, f"Exception during deployments check: {exc}"))

    # --- D. Events ---
    try:
        check_events(report)
    except Exception as exc:
        report.add(Finding("Events", STATUS_WARNING, f"Exception during events check: {exc}"))

    # --- E. Services / endpoints / ingress ---
    try:
        check_services_endpoints_ingress(report)
    except Exception as exc:
        report.add(Finding("Services/Endpoints/Ingress", STATUS_WARNING, f"Exception during services check: {exc}"))

    # --- F. Monitoring stack ---
    try:
        check_monitoring_stack(report, args.cluster, args.region)
    except Exception as exc:
        report.add(Finding("Monitoring Stack", STATUS_WARNING, f"Exception during monitoring check: {exc}"))

    # --- G. External health ---
    if not args.skip_external:
        try:
            check_external_health(report, args.domain)
        except Exception as exc:
            report.add(Finding("External Health", STATUS_WARNING, f"Exception during external health check: {exc}"))
    else:
        report.add(Finding("External Health", STATUS_OK, "Skipped (--skip-external)"))

    # --- H. AWS/EKS metadata ---
    cluster_info: dict[str, Any] = {}
    if not args.skip_aws:
        try:
            cluster_info = check_aws_eks(report, args.cluster, args.region)
        except Exception as exc:
            report.add(Finding("AWS/EKS Metadata", STATUS_WARNING, f"Exception during AWS checks: {exc}"))
    else:
        report.add(Finding("AWS/EKS Metadata", STATUS_OK, "Skipped (--skip-aws)"))

    # --- I. Subnet/IP capacity ---
    if not args.skip_aws:
        try:
            check_subnet_ip_capacity(report, cluster_info, args.cluster, args.region)
        except Exception as exc:
            report.add(Finding("Subnet/IP Capacity", STATUS_WARNING, f"Exception during subnet check: {exc}"))
    else:
        report.add(Finding("Subnet/IP Capacity", STATUS_OK, "Skipped (--skip-aws)"))

    # --- J. Control Tower ---
    try:
        check_control_tower(report)
    except Exception as exc:
        report.add(Finding("Control Tower", STATUS_WARNING, f"Exception during control tower check: {exc}"))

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
