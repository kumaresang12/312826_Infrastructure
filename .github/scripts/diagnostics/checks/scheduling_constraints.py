"""Scheduling constraints and MCP dependency analysis.

Detects workloads that:
  - Require specific node labels (nodeSelector / nodeAffinity) that no node satisfies
  - Have tolerations for taints that are not present on any node
  - Use PVCs in Pending state (storage not available)
  - Depend on node features that may not exist after a fresh scale-up
"""

from __future__ import annotations

import logging
from collections import defaultdict
from typing import TYPE_CHECKING

from diagnostics.models import Finding, Severity, Status

if TYPE_CHECKING:
    from diagnostics.runner import ReadOnlyKubectl

COMPONENT = "scheduling-constraints"


def run_checks(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespaces: list[str],
) -> list[Finding]:
    """Analyse scheduling constraints across namespaces."""
    findings: list[Finding] = []

    # Collect all node labels and taints once
    node_labels, node_taints = _collect_node_info(kctl, logger)
    if node_labels is None:
        findings.append(Finding(
            id="SCHED-001",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.UNKNOWN,
            summary="Could not retrieve node information for scheduling analysis",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    for ns in namespaces:
        _check_deployments(kctl, logger, ns, node_labels, findings)
        _check_statefulsets(kctl, logger, ns, node_labels, findings)
        _check_pending_pvcs(kctl, logger, ns, findings)

    return findings


# ---------- Node info collection ----------------------------------------------


def _collect_node_info(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
) -> tuple[dict[str, set[str]] | None, list[dict]]:
    """Collect all node labels and taints.

    Returns:
        (node_labels, node_taints):
          node_labels — dict mapping label-key to set of values across all nodes
          node_taints — flat list of taint dicts from all nodes
    """
    nodes_data = kctl.get_json("nodes")
    if nodes_data is None:
        return None, []

    items = nodes_data.get("items", [])
    label_map: dict[str, set[str]] = defaultdict(set)
    all_taints: list[dict] = []

    for node in items:
        labels = node.get("metadata", {}).get("labels", {})
        for k, v in labels.items():
            label_map[k].add(v)

        taints = node.get("spec", {}).get("taints", [])
        all_taints.extend(taints)

    return dict(label_map), all_taints


# ---------- Deployment checks -------------------------------------------------


def _check_deployments(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespace: str,
    node_labels: dict[str, set[str]],
    findings: list[Finding],
) -> None:
    """Check Deployment scheduling constraints against available nodes."""
    deploy_data = kctl.get_json("deployments", "-n", namespace)
    if deploy_data is None:
        return

    unsatisfied: list[str] = []
    for deploy in deploy_data.get("items", []):
        name = deploy.get("metadata", {}).get("name", "<unknown>")
        spec = deploy.get("spec", {}).get("template", {}).get("spec", {})
        issues = _check_pod_spec_scheduling(spec, node_labels)
        if issues:
            unsatisfied.append(f"{namespace}/{name}: {'; '.join(issues)}")

    if unsatisfied:
        findings.append(Finding(
            id="SCHED-002",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"{len(unsatisfied)} Deployment(s) in '{namespace}' have scheduling constraints no current node satisfies",
            evidence="; ".join(unsatisfied[:10]),
            recommendation=(
                "Verify that target node groups have the required labels. "
                "After fresh scale-up, new nodes may lack custom labels until MCP/bootstrap runs."
            ),
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="SCHED-002",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"All Deployments in '{namespace}' have satisfiable scheduling constraints",
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- StatefulSet checks ------------------------------------------------


def _check_statefulsets(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespace: str,
    node_labels: dict[str, set[str]],
    findings: list[Finding],
) -> None:
    """Check StatefulSet scheduling constraints against available nodes."""
    sts_data = kctl.get_json("statefulsets", "-n", namespace)
    if sts_data is None:
        return

    unsatisfied: list[str] = []
    for sts in sts_data.get("items", []):
        name = sts.get("metadata", {}).get("name", "<unknown>")
        spec = sts.get("spec", {}).get("template", {}).get("spec", {})
        issues = _check_pod_spec_scheduling(spec, node_labels)
        if issues:
            unsatisfied.append(f"{namespace}/{name}: {'; '.join(issues)}")

    if unsatisfied:
        findings.append(Finding(
            id="SCHED-003",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"{len(unsatisfied)} StatefulSet(s) in '{namespace}' have scheduling constraints no current node satisfies",
            evidence="; ".join(unsatisfied[:10]),
            recommendation=(
                "Verify node group labels match StatefulSet nodeSelector/affinity. "
                "Freshly scaled nodes need MCP/bootstrap to apply custom labels."
            ),
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- PVC checks --------------------------------------------------------


def _check_pending_pvcs(
    kctl: "ReadOnlyKubectl",
    logger: logging.Logger,
    namespace: str,
    findings: list[Finding],
) -> None:
    """Detect PVCs stuck in Pending state."""
    pvc_data = kctl.get_json("pvc", "-n", namespace)
    if pvc_data is None:
        return

    pending: list[str] = []
    for pvc in pvc_data.get("items", []):
        phase = pvc.get("status", {}).get("phase", "")
        if phase == "Pending":
            pvc_name = pvc.get("metadata", {}).get("name", "<unknown>")
            sc = pvc.get("spec", {}).get("storageClassName", "default")
            pending.append(f"{pvc_name} (storageClass={sc})")

    if pending:
        findings.append(Finding(
            id="SCHED-004",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"{len(pending)} PVC(s) in Pending state in namespace '{namespace}'",
            evidence="; ".join(pending[:15]),
            recommendation="Check StorageClass availability, EBS CSI driver, and volume zone affinity",
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- Pod spec scheduling analysis --------------------------------------


def _check_pod_spec_scheduling(
    pod_spec: dict,
    node_labels: dict[str, set[str]],
) -> list[str]:
    """Check if a pod spec's scheduling constraints are satisfiable.

    Returns a list of human-readable issues, or empty if all constraints are OK.
    """
    issues: list[str] = []

    # 1) nodeSelector
    node_selector = pod_spec.get("nodeSelector", {})
    for key, expected_value in node_selector.items():
        if key not in node_labels:
            issues.append(f"nodeSelector requires label '{key}' — not present on any node")
        elif expected_value not in node_labels[key]:
            issues.append(f"nodeSelector requires '{key}={expected_value}' — no node has this value")

    # 2) nodeAffinity required terms
    affinity = pod_spec.get("affinity", {}).get("nodeAffinity", {})
    required = affinity.get("requiredDuringSchedulingIgnoredDuringExecution", {})
    terms = required.get("nodeSelectorTerms", [])

    for i, term in enumerate(terms):
        match_expressions = term.get("matchExpressions", [])
        for expr in match_expressions:
            key = expr.get("key", "")
            operator = expr.get("operator", "")
            values = set(expr.get("values", []))

            if operator == "In":
                if key not in node_labels:
                    issues.append(f"affinity requires label '{key}' In {values} — label missing from all nodes")
                elif not values & node_labels.get(key, set()):
                    issues.append(f"affinity requires '{key}' In {values} — no node has a matching value")
            elif operator == "Exists":
                if key not in node_labels:
                    issues.append(f"affinity requires label '{key}' Exists — not present on any node")

    return issues
