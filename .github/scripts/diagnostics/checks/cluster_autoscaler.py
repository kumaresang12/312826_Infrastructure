"""Cluster Autoscaler diagnostics checks.

Detects:
  - Missing RBAC permissions (especially volumeattachments)
  - Error patterns in autoscaler logs (forbidden / Failed / Backoff)
"""

from __future__ import annotations

import logging
import re
from typing import TYPE_CHECKING

from diagnostics.models import Finding, Severity, Status

if TYPE_CHECKING:
    from diagnostics.runner import ReadOnlyKubectl

COMPONENT = "cluster-autoscaler"
DEFAULT_NAMESPACE = "kube-system"
DEFAULT_DEPLOYMENT = "cluster-autoscaler-aws-cluster-autoscaler"
DEFAULT_SERVICE_ACCOUNT = "cluster-autoscaler"


def run_checks(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str = DEFAULT_NAMESPACE,
    deployment: str = DEFAULT_DEPLOYMENT,
    service_account: str = DEFAULT_SERVICE_ACCOUNT,
) -> list[Finding]:
    """Run autoscaler RBAC + log diagnostics."""
    findings: list[Finding] = []

    # 1) Ensure deployment exists
    deploy_res = kctl.kubectl("get", "deployment", deployment, "-n", namespace)
    if deploy_res.returncode != 0:
        findings.append(Finding(
            id="AS-001",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.UNKNOWN,
            summary=f"Cluster Autoscaler deployment '{deployment}' not found in namespace '{namespace}'",
            recommendation="If autoscaler is installed with a different name, update diagnostics config",
            commands_run=kctl.drain_commands_log(),
        ))
        return findings

    # 2) RBAC check for volumeattachments list permission
    _check_volumeattachments_rbac(kctl, namespace, service_account, findings)

    # 3) Logs check for known autoscaler error patterns
    _check_autoscaler_logs(kctl, namespace, deployment, findings)

    return findings


def _check_volumeattachments_rbac(
    kctl: ReadOnlyKubectl,
    namespace: str,
    service_account: str,
    findings: list[Finding],
) -> None:
    """Validate autoscaler can list volumeattachments at cluster scope."""
    principal = f"system:serviceaccount:{namespace}:{service_account}"
    result = kctl.kubectl(
        "auth", "can-i", "list", "volumeattachments.storage.k8s.io", "--as", principal
    )

    allowed = (result.returncode == 0 and result.stdout.strip().lower() == "yes")
    if allowed:
        findings.append(Finding(
            id="AS-002",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary="Cluster Autoscaler service account can list volumeattachments.storage.k8s.io",
            evidence=f"principal={principal}",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="AS-002",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.FAILING,
            summary="Cluster Autoscaler service account lacks permission to list volumeattachments.storage.k8s.io",
            evidence=f"principal={principal}, kubectl auth can-i output='{result.stdout.strip() or 'empty'}'",
            recommendation=(
                "Grant ClusterRole permission: apiGroups=['storage.k8s.io'], resources=['volumeattachments'], verbs=['get','list','watch']"
            ),
            commands_run=kctl.drain_commands_log(),
        ))


def _check_autoscaler_logs(
    kctl: ReadOnlyKubectl,
    namespace: str,
    deployment: str,
    findings: list[Finding],
) -> None:
    """Scan recent autoscaler logs for high-signal failure patterns."""
    result = kctl.kubectl("logs", "-n", namespace, f"deployment/{deployment}", "--tail", "1500")
    if result.returncode != 0:
        findings.append(Finding(
            id="AS-003",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.UNKNOWN,
            summary="Could not fetch Cluster Autoscaler logs",
            evidence=(result.stderr or result.stdout or "kubectl logs failed").strip()[:500],
            recommendation="Verify deployment name and permissions for log access",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    log_text = result.stdout or ""
    lines = log_text.splitlines()

    forbidden_volume_lines = [
        line for line in lines if (
            "cannot list resource \"volumeattachments\"" in line.lower()
            or "volumeattachments.storage.k8s.io is forbidden" in line.lower()
        )
    ]

    failed_or_backoff_lines = [
        line for line in lines if re.search(r"\b(failed|backoff|forbidden)\b", line, re.IGNORECASE)
    ]

    scaleup_lines = [
        line for line in lines if re.search(r"\bscaleup\b", line, re.IGNORECASE)
    ]

    if forbidden_volume_lines:
        findings.append(Finding(
            id="AS-004",
            component=COMPONENT,
            severity=Severity.CRITICAL,
            status=Status.FAILING,
            summary=(
                "Cluster Autoscaler logs show forbidden access to volumeattachments (RBAC issue)"
            ),
            evidence=" | ".join(forbidden_volume_lines[:3])[:1200],
            recommendation=(
                "Update ClusterRole for autoscaler service account to allow get/list/watch on volumeattachments.storage.k8s.io"
            ),
            commands_run=kctl.drain_commands_log(),
        ))
    elif failed_or_backoff_lines:
        findings.append(Finding(
            id="AS-004",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=(
                f"Cluster Autoscaler logs contain {len(failed_or_backoff_lines)} failed/backoff/forbidden entries"
            ),
            evidence=" | ".join(failed_or_backoff_lines[:3])[:1200],
            recommendation="Review autoscaler logs and verify RBAC + cloud provider permissions",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="AS-004",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary="No high-signal error patterns found in Cluster Autoscaler logs",
            commands_run=kctl.drain_commands_log(),
        ))

    if scaleup_lines:
        findings.append(Finding(
            id="AS-005",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"Cluster Autoscaler scale-up related log lines detected: {len(scaleup_lines)}",
            evidence=" | ".join(scaleup_lines[:2])[:800],
            commands_run=kctl.drain_commands_log(),
        ))
