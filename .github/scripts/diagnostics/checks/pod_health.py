"""Generic pod-health checks across target namespaces.

Detects:
  - CrashLoopBackOff pods (any namespace)
  - Pending pods with grouped scheduling failure reasons
  - Recent warning-type events (optional, gated by --include-events)
"""

from __future__ import annotations

import logging
from collections import defaultdict
from typing import TYPE_CHECKING

from diagnostics.models import Finding, Severity, Status

if TYPE_CHECKING:
    from diagnostics.runner import ReadOnlyKubectl

COMPONENT = "pod-health"
CRASHLOOP_RESTART_THRESHOLD = 3


def run_checks(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespaces: list[str],
    include_events: bool = False,
) -> list[Finding]:
    """Execute pod-health checks across the given namespaces."""
    findings: list[Finding] = []

    for ns in namespaces:
        _check_crashloop_pods(kctl, logger, ns, findings)
        _check_pending_pods(kctl, logger, ns, findings)
        if include_events:
            _check_warning_events(kctl, logger, ns, findings)

    return findings


# ---------- CrashLoopBackOff detection ----------------------------------------


def _check_crashloop_pods(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str,
    findings: list[Finding],
) -> None:
    pods_data = kctl.get_json("pods", "-n", namespace)
    if pods_data is None:
        logger.warning("Skipping CrashLoopBackOff check for namespace '%s' — unable to list pods", namespace)
        return

    items = pods_data.get("items", [])
    crashloop_pods: list[str] = []

    for pod in items:
        pod_name = pod.get("metadata", {}).get("name", "<unknown>")
        container_statuses = pod.get("status", {}).get("containerStatuses", [])
        init_statuses = pod.get("status", {}).get("initContainerStatuses", [])

        for cs in [*container_statuses, *init_statuses]:
            cname = cs.get("name", "")
            waiting = cs.get("state", {}).get("waiting", {})
            restart_count = cs.get("restartCount", 0)

            if waiting.get("reason") == "CrashLoopBackOff":
                crashloop_pods.append(f"{pod_name}/{cname} (restarts={restart_count})")

    if crashloop_pods:
        findings.append(Finding(
            id="POD-001",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.FAILING,
            summary=f"{len(crashloop_pods)} container(s) in CrashLoopBackOff in namespace '{namespace}'",
            evidence="; ".join(crashloop_pods[:20]),
            recommendation="Inspect pod logs with 'kubectl logs -n {ns} <pod> --previous'".format(ns=namespace),
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="POD-001",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"No CrashLoopBackOff containers in namespace '{namespace}'",
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- Pending pods with grouped reasons ---------------------------------


def _check_pending_pods(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str,
    findings: list[Finding],
) -> None:
    pods_data = kctl.get_json("pods", "-n", namespace, "--field-selector=status.phase=Pending")
    if pods_data is None:
        logger.warning("Skipping Pending-pod check for namespace '%s'", namespace)
        return

    items = pods_data.get("items", [])
    if not items:
        findings.append(Finding(
            id="POD-002",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"No Pending pods in namespace '{namespace}'",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    # Group pods by scheduling failure reason
    reason_groups: dict[str, list[str]] = defaultdict(list)
    for pod in items:
        pod_name = pod.get("metadata", {}).get("name", "<unknown>")
        conditions = pod.get("status", {}).get("conditions", [])
        reason = _extract_scheduling_reason(conditions)
        reason_groups[reason].append(pod_name)

    evidence_parts: list[str] = []
    for reason, pods in reason_groups.items():
        pod_preview = ", ".join(pods[:5])
        suffix = f" (+{len(pods) - 5} more)" if len(pods) > 5 else ""
        evidence_parts.append(f"{reason}: {pod_preview}{suffix}")

    findings.append(Finding(
        id="POD-002",
        component=COMPONENT,
        severity=Severity.WARN if len(items) < 5 else Severity.CRITICAL,
        status=Status.DEGRADED if len(items) < 5 else Status.FAILING,
        summary=f"{len(items)} Pending pod(s) in namespace '{namespace}'",
        evidence="; ".join(evidence_parts),
        recommendation="Check node resources, PVC availability, taints/tolerations, and affinity rules",
        commands_run=kctl.drain_commands_log(),
    ))


def _extract_scheduling_reason(conditions: list[dict]) -> str:
    """Extract the most specific scheduling failure reason from pod conditions."""
    for cond in conditions:
        if cond.get("type") == "PodScheduled" and cond.get("status") == "False":
            reason = cond.get("reason", "Unknown")
            message = cond.get("message", "")
            if "Insufficient" in message:
                return f"InsufficientResources ({_extract_resource_hint(message)})"
            if "didn't match" in message.lower() or "affinity" in message.lower():
                return "AffinityOrTopology"
            if "taints" in message.lower():
                return "Taints"
            if "persistentvolumeclaim" in message.lower() or "pvc" in message.lower():
                return "PVC"
            return reason
    return "UnknownReason"


def _extract_resource_hint(message: str) -> str:
    """Pull the resource name from scheduler messages like 'Insufficient cpu'."""
    for resource in ("cpu", "memory", "ephemeral-storage", "nvidia.com/gpu"):
        if resource in message.lower():
            return resource
    return "resource"


# ---------- Warning events summary (optional) ---------------------------------


def _check_warning_events(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str,
    findings: list[Finding],
) -> None:
    """Summarise recent Warning-type events in the namespace."""
    result = kctl.kubectl(
        "get", "events", "-n", namespace,
        "--field-selector=type=Warning",
        "--sort-by=.lastTimestamp",
        "-o", "json",
    )
    if result.returncode != 0 or not result.stdout:
        logger.warning("Could not fetch warning events for namespace '%s'", namespace)
        return

    import json
    try:
        events_data = json.loads(result.stdout)
    except json.JSONDecodeError:
        return

    items = events_data.get("items", [])
    if not items:
        findings.append(Finding(
            id="POD-003",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"No warning events in namespace '{namespace}'",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    # Group by reason
    reason_counts: dict[str, int] = defaultdict(int)
    for ev in items:
        reason = ev.get("reason", "Unknown")
        reason_counts[reason] += 1

    top_reasons = sorted(reason_counts.items(), key=lambda x: x[1], reverse=True)[:10]
    evidence = "; ".join(f"{r}: {c}" for r, c in top_reasons)

    severity = Severity.WARN if len(items) > 10 else Severity.INFO
    findings.append(Finding(
        id="POD-003",
        component=COMPONENT,
        severity=severity,
        status=Status.DEGRADED if severity == Severity.WARN else Status.OK,
        summary=f"{len(items)} warning event(s) in namespace '{namespace}'",
        evidence=evidence,
        recommendation="Review events with 'kubectl get events -n {ns} --field-selector=type=Warning --sort-by=.lastTimestamp'".format(ns=namespace),
        commands_run=kctl.drain_commands_log(),
    ))
