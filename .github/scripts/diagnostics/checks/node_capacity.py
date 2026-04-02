"""Node capacity, conditions, and pod distribution checks.

Detects:
  - Nodes with MemoryPressure / DiskPressure / PIDPressure
  - Nodes not in Ready condition
  - High CPU or memory utilisation (allocatable vs requested)
  - Pod distribution skew across nodes
  - Unschedulable (cordoned) nodes
"""

from __future__ import annotations

import logging
from collections import Counter
from typing import TYPE_CHECKING

from diagnostics.models import Finding, Severity, Status

if TYPE_CHECKING:
    from diagnostics.runner import ReadOnlyKubectl

COMPONENT = "node-capacity"

# Utilisation thresholds (requested / allocatable)
CPU_UTIL_WARN = 0.80
CPU_UTIL_CRITICAL = 0.95
MEM_UTIL_WARN = 0.80
MEM_UTIL_CRITICAL = 0.95

# Pod skew: ratio between most-loaded and least-loaded node
POD_SKEW_WARN = 2.0
POD_SKEW_CRITICAL = 4.0


def run_checks(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespaces: list[str],
) -> list[Finding]:
    """Execute node capacity and distribution checks."""
    findings: list[Finding] = []

    nodes_data = kctl.get_json("nodes")
    if nodes_data is None:
        findings.append(Finding(
            id="NODE-001",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.UNKNOWN,
            summary="Unable to retrieve cluster nodes",
            recommendation="Verify kubectl access and RBAC permissions",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    items = nodes_data.get("items", [])
    if not items:
        findings.append(Finding(
            id="NODE-001",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.FAILING,
            summary="No nodes found in the cluster",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    _check_node_conditions(kctl, logger, items, findings)
    _check_node_resources(kctl, logger, items, namespaces, findings)
    _check_pod_distribution(kctl, logger, items, namespaces, findings)

    return findings


# ---------- Node conditions ---------------------------------------------------


def _check_node_conditions(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    nodes: list[dict],
    findings: list[Finding],
) -> None:
    """Check all nodes for adverse conditions."""
    not_ready: list[str] = []
    pressure_issues: list[str] = []
    cordoned: list[str] = []

    for node in nodes:
        node_name = node.get("metadata", {}).get("name", "<unknown>")
        spec = node.get("spec", {})

        # Cordoned / unschedulable
        if spec.get("unschedulable", False):
            cordoned.append(node_name)

        conditions = node.get("status", {}).get("conditions", [])
        for cond in conditions:
            cond_type = cond.get("type", "")
            cond_status = cond.get("status", "")

            if cond_type == "Ready" and cond_status != "True":
                not_ready.append(f"{node_name} (status={cond_status})")

            if cond_type in ("MemoryPressure", "DiskPressure", "PIDPressure"):
                if cond_status == "True":
                    pressure_issues.append(f"{node_name}: {cond_type}")

    # Not-Ready nodes
    if not_ready:
        findings.append(Finding(
            id="NODE-001",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.FAILING,
            summary=f"{len(not_ready)} node(s) not in Ready state",
            evidence="; ".join(not_ready[:10]),
            recommendation="Investigate node health with 'kubectl describe node <name>'",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="NODE-001",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"All {len(nodes)} node(s) are Ready",
            commands_run=kctl.drain_commands_log(),
        ))

    # Pressure conditions
    if pressure_issues:
        findings.append(Finding(
            id="NODE-002",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.FAILING,
            summary=f"{len(pressure_issues)} node pressure condition(s) detected",
            evidence="; ".join(pressure_issues[:10]),
            recommendation="Check node resource usage with 'kubectl top node' — consider adding nodes or evicting workloads",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="NODE-002",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary="No node pressure conditions (Memory/Disk/PID) detected",
            commands_run=kctl.drain_commands_log(),
        ))

    # Cordoned nodes
    if cordoned:
        findings.append(Finding(
            id="NODE-003",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"{len(cordoned)} node(s) are cordoned (unschedulable)",
            evidence="; ".join(cordoned[:10]),
            recommendation="Review whether cordoned nodes should be uncordoned or replaced",
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- Resource utilisation ----------------------------------------------


def _check_node_resources(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    nodes: list[dict],
    namespaces: list[str],
    findings: list[Finding],
) -> None:
    """Compare total requested resources vs total allocatable across the cluster."""
    total_alloc_cpu_m = 0
    total_alloc_mem_bytes = 0

    for node in nodes:
        allocatable = node.get("status", {}).get("allocatable", {})
        total_alloc_cpu_m += _parse_cpu(allocatable.get("cpu", "0"))
        total_alloc_mem_bytes += _parse_memory(allocatable.get("memory", "0"))

    # Sum requested resources from pods across target namespaces
    total_req_cpu_m = 0
    total_req_mem_bytes = 0

    for ns in namespaces:
        pods_data = kctl.get_json("pods", "-n", ns, "--field-selector=status.phase=Running")
        if pods_data is None:
            continue
        for pod in pods_data.get("items", []):
            for container in pod.get("spec", {}).get("containers", []):
                requests = container.get("resources", {}).get("requests", {})
                total_req_cpu_m += _parse_cpu(requests.get("cpu", "0"))
                total_req_mem_bytes += _parse_memory(requests.get("memory", "0"))

    # CPU utilisation
    if total_alloc_cpu_m > 0:
        cpu_ratio = total_req_cpu_m / total_alloc_cpu_m
        _emit_utilisation_finding(
            findings, kctl,
            resource="CPU",
            ratio=cpu_ratio,
            requested=f"{total_req_cpu_m}m",
            allocatable=f"{total_alloc_cpu_m}m",
            finding_id="NODE-004",
            warn_threshold=CPU_UTIL_WARN,
            critical_threshold=CPU_UTIL_CRITICAL,
        )

    # Memory utilisation
    if total_alloc_mem_bytes > 0:
        mem_ratio = total_req_mem_bytes / total_alloc_mem_bytes
        _emit_utilisation_finding(
            findings, kctl,
            resource="memory",
            ratio=mem_ratio,
            requested=_format_bytes(total_req_mem_bytes),
            allocatable=_format_bytes(total_alloc_mem_bytes),
            finding_id="NODE-005",
            warn_threshold=MEM_UTIL_WARN,
            critical_threshold=MEM_UTIL_CRITICAL,
        )


def _emit_utilisation_finding(
    findings: list[Finding],
    kctl: "ReadOnlyKubectl",
    *,
    resource: str,
    ratio: float,
    requested: str,
    allocatable: str,
    finding_id: str,
    warn_threshold: float,
    critical_threshold: float,
) -> None:
    pct = ratio * 100
    if ratio >= critical_threshold:
        findings.append(Finding(
            id=finding_id,
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.FAILING,
            summary=f"Cluster {resource} requested/allocatable = {pct:.0f}% (critical ≥{critical_threshold*100:.0f}%)",
            evidence=f"requested={requested}, allocatable={allocatable}",
            recommendation=f"Add nodes or reduce {resource} requests — cluster may not be able to schedule new pods",
            commands_run=kctl.drain_commands_log(),
        ))
    elif ratio >= warn_threshold:
        findings.append(Finding(
            id=finding_id,
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"Cluster {resource} requested/allocatable = {pct:.0f}% (warn ≥{warn_threshold*100:.0f}%)",
            evidence=f"requested={requested}, allocatable={allocatable}",
            recommendation=f"Consider adding nodes — {resource} headroom is limited",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id=finding_id,
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"Cluster {resource} utilisation = {pct:.0f}% (requested={requested}, allocatable={allocatable})",
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- Pod distribution skew ---------------------------------------------


def _check_pod_distribution(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    nodes: list[dict],
    namespaces: list[str],
    findings: list[Finding],
) -> None:
    """Check whether running pods are distributed evenly across nodes."""
    node_pod_count: Counter[str] = Counter()

    for ns in namespaces:
        pods_data = kctl.get_json("pods", "-n", ns, "--field-selector=status.phase=Running")
        if pods_data is None:
            continue
        for pod in pods_data.get("items", []):
            node_name = pod.get("spec", {}).get("nodeName", "<unassigned>")
            if node_name != "<unassigned>":
                node_pod_count[node_name] += 1

    if len(node_pod_count) < 2:
        return  # Cannot assess skew with fewer than 2 nodes

    counts = list(node_pod_count.values())
    max_pods = max(counts)
    min_pods = min(counts) if min(counts) > 0 else 1
    skew_ratio = max_pods / min_pods

    evidence_parts = [f"{name}: {cnt} pods" for name, cnt in node_pod_count.most_common(5)]

    if skew_ratio >= POD_SKEW_CRITICAL:
        findings.append(Finding(
            id="NODE-006",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"Pod distribution skew ratio = {skew_ratio:.1f}x (most-loaded / least-loaded node)",
            evidence="; ".join(evidence_parts),
            recommendation="Consider topology spread constraints or pod anti-affinity to balance load",
            commands_run=kctl.drain_commands_log(),
        ))
    elif skew_ratio >= POD_SKEW_WARN:
        findings.append(Finding(
            id="NODE-006",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"Pod distribution skew ratio = {skew_ratio:.1f}x — moderate",
            evidence="; ".join(evidence_parts),
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="NODE-006",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"Pod distribution is balanced (skew ratio = {skew_ratio:.1f}x)",
            evidence="; ".join(evidence_parts),
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- Parsing helpers ---------------------------------------------------


def _parse_cpu(value: str) -> int:
    """Parse Kubernetes CPU values to millicores (int)."""
    value = value.strip()
    if not value or value == "0":
        return 0
    if value.endswith("m"):
        try:
            return int(value[:-1])
        except ValueError:
            return 0
    try:
        return int(float(value) * 1000)
    except ValueError:
        return 0


def _parse_memory(value: str) -> int:
    """Parse Kubernetes memory values to bytes (int)."""
    value = value.strip()
    if not value or value == "0":
        return 0

    multipliers = {
        "Ki": 1024,
        "Mi": 1024 ** 2,
        "Gi": 1024 ** 3,
        "Ti": 1024 ** 4,
        "K": 1000,
        "M": 1000 ** 2,
        "G": 1000 ** 3,
        "T": 1000 ** 4,
    }
    for suffix, mult in multipliers.items():
        if value.endswith(suffix):
            try:
                return int(float(value[: -len(suffix)]) * mult)
            except ValueError:
                return 0
    try:
        return int(value)
    except ValueError:
        return 0


def _format_bytes(b: int) -> str:
    """Format bytes to a human-readable string."""
    if b >= 1024 ** 3:
        return f"{b / 1024**3:.1f}Gi"
    if b >= 1024 ** 2:
        return f"{b / 1024**2:.0f}Mi"
    return f"{b}B"
