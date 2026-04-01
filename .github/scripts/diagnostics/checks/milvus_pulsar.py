"""Milvus / Pulsar broker health checks.

Detects:
  - Pulsar broker pods in CrashLoopBackOff
  - OOMKilled termination on broker pods
  - Memory mismatch between PULSAR_MEM env var and container resource limits
  - Milvus component pod readiness
"""

from __future__ import annotations

import logging
import re
from typing import TYPE_CHECKING

from diagnostics.models import Finding, Severity, Status

if TYPE_CHECKING:
    from diagnostics.runner import ReadOnlyKubectl

COMPONENT = "milvus-pulsar"
DEFAULT_NAMESPACE = "milvus"

PULSAR_BROKER_LABEL = "component=broker"
MILVUS_APP_LABEL = "app.kubernetes.io/instance=milvus"


def run_checks(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str = DEFAULT_NAMESPACE,
) -> list[Finding]:
    """Execute all Milvus / Pulsar checks, return findings."""
    findings: list[Finding] = []
    _check_pulsar_brokers(kctl, logger, namespace, findings)
    _check_milvus_pods(kctl, logger, namespace, findings)
    return findings


# ---------- Pulsar broker checks ----------------------------------------------


def _check_pulsar_brokers(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str,
    findings: list[Finding],
) -> None:
    pods_data = kctl.get_json("pods", "-n", namespace, "-l", PULSAR_BROKER_LABEL)
    if pods_data is None:
        findings.append(Finding(
            id="PULSAR-001",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.UNKNOWN,
            summary="Unable to retrieve Pulsar broker pods (label: {})".format(PULSAR_BROKER_LABEL),
            recommendation="Verify Milvus/Pulsar is deployed in namespace '{}'".format(namespace),
            commands_run=kctl.drain_commands_log(),
        ))
        return

    items = pods_data.get("items", [])
    if not items:
        findings.append(Finding(
            id="PULSAR-002",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary="No Pulsar broker pods found — Milvus may use a different message queue",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    for pod in items:
        pod_name = pod.get("metadata", {}).get("name", "<unknown>")
        _check_broker_pod(kctl, logger, namespace, pod, pod_name, findings)


def _check_broker_pod(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str,
    pod: dict,
    pod_name: str,
    findings: list[Finding],
) -> None:
    """Inspect a single Pulsar broker pod for CrashLoopBackOff / OOMKilled / memory mismatch."""
    container_statuses = pod.get("status", {}).get("containerStatuses", [])

    for cs in container_statuses:
        cname = cs.get("name", "")
        restart_count = cs.get("restartCount", 0)

        # --- CrashLoopBackOff detection ----------------------------------------
        waiting = cs.get("state", {}).get("waiting", {})
        if waiting.get("reason") == "CrashLoopBackOff":
            findings.append(Finding(
                id="PULSAR-003",
                component=COMPONENT,
                severity=Severity.CRITICAL,
                status=Status.FAILING,
                summary=f"Pulsar broker container '{cname}' in pod '{pod_name}' is CrashLoopBackOff",
                evidence=f"restartCount={restart_count}",
                recommendation="Check logs: kubectl logs -n {ns} {pod} -c {c} --previous".format(
                    ns=namespace, pod=pod_name, c=cname),
                commands_run=kctl.drain_commands_log(),
            ))

        # --- OOMKilled detection -----------------------------------------------
        last_terminated = cs.get("lastState", {}).get("terminated", {})
        if last_terminated.get("reason") == "OOMKilled":
            findings.append(Finding(
                id="PULSAR-004",
                component=COMPONENT,
                severity=Severity.CRITICAL,
                status=Status.FAILING,
                summary=f"Pulsar broker container '{cname}' in pod '{pod_name}' was OOMKilled",
                evidence=f"exitCode={last_terminated.get('exitCode', '?')}, restartCount={restart_count}",
                recommendation="Increase memory limit or tune PULSAR_MEM JVM heap settings",
                commands_run=kctl.drain_commands_log(),
            ))

    # --- Memory mismatch detection (PULSAR_MEM vs container limits) -----------
    spec_containers = pod.get("spec", {}).get("containers", [])
    for c in spec_containers:
        _check_memory_mismatch(kctl, logger, namespace, pod_name, c, findings)


def _check_memory_mismatch(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str,
    pod_name: str,
    container_spec: dict,
    findings: list[Finding],
) -> None:
    """Compare PULSAR_MEM JVM heap with container memory limit."""
    cname = container_spec.get("name", "")
    env_list = container_spec.get("env", [])

    pulsar_mem_val: str | None = None
    for e in env_list:
        if e.get("name") == "PULSAR_MEM":
            pulsar_mem_val = e.get("value", "")
            break

    if not pulsar_mem_val:
        # Try reading from the running pod (the env var may come from a configMap/secret)
        result = kctl.exec_readonly(
            namespace=namespace,
            pod=pod_name,
            container=cname,
            command="printenv PULSAR_MEM 2>/dev/null || echo ''",
        )
        if result.returncode == 0 and result.stdout.strip():
            pulsar_mem_val = result.stdout.strip()

    if not pulsar_mem_val:
        return  # Cannot determine PULSAR_MEM — skip mismatch check

    # Extract max-heap from PULSAR_MEM (e.g. "-Xmx2g -Xms2g")
    max_heap_bytes = _parse_jvm_max_heap(pulsar_mem_val)
    if max_heap_bytes is None:
        return

    # Get container memory limit
    mem_limit_str = container_spec.get("resources", {}).get("limits", {}).get("memory", "")
    if not mem_limit_str:
        findings.append(Finding(
            id="PULSAR-005",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"Pulsar broker container '{cname}' has no memory limit — JVM heap is {pulsar_mem_val}",
            recommendation="Set a container memory limit >= 1.5× the JVM max-heap",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    limit_bytes = _parse_k8s_memory(mem_limit_str)
    if limit_bytes is None:
        return

    # JVM heap should typically be ≤ 75 % of the container limit
    if max_heap_bytes > limit_bytes * 0.85:
        findings.append(Finding(
            id="PULSAR-005",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=(
                f"Pulsar broker '{pod_name}' JVM max-heap ({pulsar_mem_val}) is ≥85 % of container "
                f"memory limit ({mem_limit_str}) — high OOM risk"
            ),
            evidence=f"PULSAR_MEM={pulsar_mem_val}, limits.memory={mem_limit_str}",
            recommendation="Increase container memory limit or reduce JVM heap to ≤75 % of limit",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="PULSAR-005",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"Pulsar broker '{pod_name}' JVM/container memory ratio is healthy",
            evidence=f"PULSAR_MEM={pulsar_mem_val}, limits.memory={mem_limit_str}",
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- Milvus component pod readiness ------------------------------------


def _check_milvus_pods(
    kctl: ReadOnlyKubectl,
    logger: logging.Logger,
    namespace: str,
    findings: list[Finding],
) -> None:
    """Check overall Milvus pod readiness."""
    pods_data = kctl.get_json("pods", "-n", namespace, "-l", MILVUS_APP_LABEL)
    if pods_data is None:
        findings.append(Finding(
            id="MILVUS-001",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.UNKNOWN,
            summary="Unable to retrieve Milvus pods",
            commands_run=kctl.drain_commands_log(),
        ))
        return

    items = pods_data.get("items", [])
    not_ready = []
    for pod in items:
        pod_name = pod.get("metadata", {}).get("name", "<unknown>")
        phase = pod.get("status", {}).get("phase", "Unknown")
        if phase not in ("Running", "Succeeded"):
            not_ready.append(f"{pod_name} ({phase})")

    if not_ready:
        findings.append(Finding(
            id="MILVUS-002",
            component=COMPONENT,
            severity=Severity.WARN,
            status=Status.DEGRADED,
            summary=f"{len(not_ready)} Milvus pod(s) not in Running/Succeeded state",
            evidence="; ".join(not_ready[:10]),
            recommendation="Investigate non-ready pods with kubectl describe",
            commands_run=kctl.drain_commands_log(),
        ))
    else:
        findings.append(Finding(
            id="MILVUS-002",
            component=COMPONENT,
            severity=Severity.INFO,
            status=Status.OK,
            summary=f"All {len(items)} Milvus pod(s) are Running/Succeeded",
            commands_run=kctl.drain_commands_log(),
        ))


# ---------- Helpers -----------------------------------------------------------


def _parse_jvm_max_heap(pulsar_mem: str) -> int | None:
    """Parse -Xmx value from PULSAR_MEM string. Returns bytes or None."""
    match = re.search(r"-Xmx(\d+)([gGmMkK]?)", pulsar_mem)
    if not match:
        return None
    value = int(match.group(1))
    unit = match.group(2).lower()
    multipliers = {"g": 1024**3, "m": 1024**2, "k": 1024, "": 1}
    return value * multipliers.get(unit, 1)


def _parse_k8s_memory(mem_str: str) -> int | None:
    """Parse Kubernetes memory string (e.g. '2Gi', '512Mi') to bytes."""
    match = re.match(r"^(\d+)(Ei|Pi|Ti|Gi|Mi|Ki|E|P|T|G|M|K|e|p|t|g|m|k)?$", mem_str)
    if not match:
        return None
    value = int(match.group(1))
    unit = match.group(2) or ""
    binary = {"Ki": 2**10, "Mi": 2**20, "Gi": 2**30, "Ti": 2**40, "Pi": 2**50, "Ei": 2**60}
    decimal = {"k": 10**3, "K": 10**3, "m": 10**6, "M": 10**6, "g": 10**9, "G": 10**9,
               "t": 10**12, "T": 10**12, "p": 10**15, "P": 10**15, "e": 10**18, "E": 10**18}
    if unit in binary:
        return value * binary[unit]
    if unit in decimal:
        return value * decimal[unit]
    return value
