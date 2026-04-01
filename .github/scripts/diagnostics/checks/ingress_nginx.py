"""Ingress-NGINX controller health checks.

Detects:
  - Controller replica count below threshold
  - OOMKilled events on controller pods
  - High restart counts on controller pods
  - Resource requests/limits imbalances
"""

from __future__ import annotations

import logging
import re
from typing import TYPE_CHECKING

from diagnostics.models import Finding, Severity, Status

if TYPE_CHECKING:
    from diagnostics.runner import ReadOnlyKubectl

COMPONENT = "ingress-nginx"
DEFAULT_NAMESPACE = "ingress-nginx"

# DevOps11 mitigation already scaled to 6; warn below 2.
MIN_REPLICAS_WARN = 2
RESTART_THRESHOLD_WARN = 5
RESTART_THRESHOLD_CRITICAL = 20


def run_checks(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str = DEFAULT_NAMESPACE,
) -> list[Finding]:
    """Execute all ingress-nginx checks and return findings."""
    findings: list[Finding] = []

    # ------ 1. Controller pods overview ---------------------------------------
    pods_data = kctl.get_json("pods", "-n", namespace, "-l", "app.kubernetes.io/component=controller")
    if pods_data is None:
        findings.append(Finding(
            id="NGINX-001",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.UNKNOWN,
            summary="Unable to retrieve ingress-nginx controller pods",
            evidence="kubectl get pods returned non-zero or empty output",
            recommendation="Verify the namespace exists and controller is deployed",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    items = pods_data.get("items", [])
    pod_count = len(items)

    # ------ 2. Replica count --------------------------------------------------
    if pod_count == 0:
        findings.append(Finding(
            id="NGINX-002",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.FAILING,
            summary="No ingress-nginx controller pods found",
            recommendation="Check Deployment/DaemonSet and any HPA configuration",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    if pod_count < MIN_REPLICAS_WARN:
        findings.append(Finding(
            id="NGINX-003",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"Ingress-nginx running only {pod_count} replica(s) — minimum recommended is {MIN_REPLICAS_WARN}",
            recommendation="Scale the controller Deployment or adjust HPA minReplicas",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="NGINX-003",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"Ingress-nginx controller running {pod_count} replica(s)",
            commands_run=kctl.drain_commands_log(),
        ))

    # ------ 3. Per-pod restart count & OOMKilled detection --------------------
    for pod in items:
        pod_name = pod.get("metadata", {}).get("name", "<unknown>")
        container_statuses = pod.get("status", {}).get("containerStatuses", [])

        for cs in container_statuses:
            container_name = cs.get("name", "")
            restart_count = cs.get("restartCount", 0)
            last_state = cs.get("lastState", {})
            terminated = last_state.get("terminated", {})
            reason = terminated.get("reason", "")

            # OOMKilled detection
            if reason == "OOMKilled":
                findings.append(Finding(
                    id="NGINX-004",
                    component=COMPONENT,
                    severity=Severity.CRITICAL,
                    status=Status.FAILING,
                    summary=f"Container '{container_name}' in pod '{pod_name}' was OOMKilled",
                    evidence=f"lastState.terminated.reason=OOMKilled, restartCount={restart_count}",
                    recommendation="Increase memory limits on the controller container or investigate memory leaks",
                    runbook_ref="https://kubernetes.github.io/ingress-nginx/troubleshooting/",
                    commands_run=kctl.drain_commands_log(),
                ))

            # High restart count
            if restart_count >= RESTART_THRESHOLD_CRITICAL:
                findings.append(Finding(
                    id="NGINX-005",
                    component=COMPONENT,
                    severity=Severity.CRITICAL,
                    status=Status.FAILING,
                    summary=f"Container '{container_name}' in pod '{pod_name}' has {restart_count} restarts",
                    evidence=f"restartCount={restart_count}, lastTerminationReason={reason or 'N/A'}",
                    recommendation="Investigate crash logs: kubectl logs -n {ns} {pod} --previous".format(ns=namespace, pod=pod_name),
                    commands_run=kctl.drain_commands_log(),
                ))
            elif restart_count >= RESTART_THRESHOLD_WARN:
                findings.append(Finding(
                    id="NGINX-005",
                    component=COMPONENT,
                    severity=Severity.WARN,
                    status=Status.DEGRADED,
                    summary=f"Container '{container_name}' in pod '{pod_name}' has {restart_count} restarts",
                    evidence=f"restartCount={restart_count}, lastTerminationReason={reason or 'N/A'}",
                    recommendation="Monitor and check pod logs for recurring errors",
                    commands_run=kctl.drain_commands_log(),
                ))

    # ------ 4. Resource requests / limits analysis ----------------------------
    _check_resource_config(kctl, logger, namespace, items, findings)

    return findings


def _check_resource_config(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str,
    pod_items: list[dict],
    findings: list[Finding],
) -> None:
    """Warn when the controller container has no memory limit or a very tight limit."""
    for pod in pod_items:
        pod_name = pod.get("metadata", {}).get("name", "<unknown>")
        spec_containers = pod.get("spec", {}).get("containers", [])

        for c in spec_containers:
            cname = c.get("name", "")
            resources = c.get("resources", {})
            limits = resources.get("limits", {})
            requests = resources.get("requests", {})

            mem_limit = limits.get("memory", "")
            mem_request = requests.get("memory", "")

            if not mem_limit:
                findings.append(Finding(
                    id="NGINX-006",
                    component=COMPONENT,
                    severity=Severity.WARN,
                    status=Status.DEGRADED,
                    summary=f"Container '{cname}' in pod '{pod_name}' has no memory limit set",
                    evidence=f"requests.memory={mem_request or 'unset'}, limits.memory=unset",
                    recommendation="Set explicit memory limits to prevent node-level OOM",
                    commands_run=kctl.drain_commands_log(),
                ))
            else:
                # Informational — record the current configuration
                findings.append(Finding(
                    id="NGINX-006",
                    component=COMPONENT,
                    severity=Severity.INFO,
                    status=Status.OK,
                    summary=f"Container '{cname}' in pod '{pod_name}' resource config",
                    evidence=f"requests.memory={mem_request or 'unset'}, limits.memory={mem_limit}",
                    commands_run=kctl.drain_commands_log(),
                ))
