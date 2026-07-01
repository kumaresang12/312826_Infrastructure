"""Milvus Kubernetes prerequisite checks.

Reusable Kubernetes-backed prerequisite validation for the Milvus flow in the
'All AWS Check Availability Workflow'.

Why this version is lighter than the first one:
- the old Milvus flow already proved that the real sanity path works when
  port-forwarding succeeds
- the main blocking value of prerequisites is to catch obvious technical
  issues early (namespace missing, service missing, wrong ports)
- full dependency health is still validated later by milvus_sanity.py

This script therefore:
- validates namespace existence
- validates required services exist
- validates expected service ports exist
- requires ready endpoints only for the main Milvus service
"""

from __future__ import annotations

import os
import re
import sys
import subprocess
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Final

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from utilities.k8s_prerequisite_checks import KubernetesPrerequisiteChecks  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
COMPONENT_NAME: Final[str] = "milvus"

MILVUS_NAMESPACE: Final[str] = os.getenv("MILVUS_NAMESPACE", "milvus")
MILVUS_SERVICE_NAME: Final[str] = os.getenv("MILVUS_SERVICE_NAME", "milvus")
MILVUS_SERVICE_PORT: Final[str] = os.getenv("MILVUS_SERVICE_PORT", "19530")
MILVUS_HEALTH_PORT: Final[str] = os.getenv("MILVUS_HEALTH_PORT", "9091")

MILVUS_STREAMINGNODE_SERVICE_NAME: Final[str] = os.getenv("MILVUS_STREAMINGNODE_SERVICE_NAME", "milvus-streamingnode")
MILVUS_STREAMINGNODE_SERVICE_PORT: Final[str] = os.getenv("MILVUS_STREAMINGNODE_SERVICE_PORT", "9091")

MILVUS_QUERYNODE_SERVICE_NAME: Final[str] = os.getenv("MILVUS_QUERYNODE_SERVICE_NAME", "milvus-querynode")
MILVUS_QUERYNODE_SERVICE_PORT: Final[str] = os.getenv("MILVUS_QUERYNODE_SERVICE_PORT", "9091")

MILVUS_MIXCOORD_SERVICE_NAME: Final[str] = os.getenv("MILVUS_MIXCOORD_SERVICE_NAME", "milvus-mixcoord")
MILVUS_MIXCOORD_SERVICE_PORT: Final[str] = os.getenv("MILVUS_MIXCOORD_SERVICE_PORT", "9091")

MILVUS_DATANODE_SERVICE_NAME: Final[str] = os.getenv("MILVUS_DATANODE_SERVICE_NAME", "milvus-datanode")
MILVUS_DATANODE_SERVICE_PORT: Final[str] = os.getenv("MILVUS_DATANODE_SERVICE_PORT", "9091")

MILVUS_ETCD_SERVICE_NAME: Final[str] = os.getenv("MILVUS_ETCD_SERVICE_NAME", "milvus-etcd")
MILVUS_ETCD_SERVICE_PORT: Final[str] = os.getenv("MILVUS_ETCD_SERVICE_PORT", "2379")

# Pulsar service names default to regex patterns that match both the legacy naming
# (milvus-pulsar-*) and the current v3 naming (milvus-pulsarv3-*). Override via env
# var with an exact name to pin to a specific version.
MILVUS_PULSAR_ZOOKEEPER_SERVICE_NAME: Final[str] = os.getenv("MILVUS_PULSAR_ZOOKEEPER_SERVICE_NAME", r"milvus-pulsar(?:v3)?-zookeeper")
MILVUS_PULSAR_ZOOKEEPER_SERVICE_PORT: Final[str] = os.getenv("MILVUS_PULSAR_ZOOKEEPER_SERVICE_PORT", "8000")

MILVUS_PULSAR_BOOKIE_SERVICE_NAME: Final[str] = os.getenv("MILVUS_PULSAR_BOOKIE_SERVICE_NAME", r"milvus-pulsar(?:v3)?-bookie")
MILVUS_PULSAR_BOOKIE_SERVICE_PORT: Final[str] = os.getenv("MILVUS_PULSAR_BOOKIE_SERVICE_PORT", "8000")

MILVUS_PULSAR_BROKER_SERVICE_NAME: Final[str] = os.getenv("MILVUS_PULSAR_BROKER_SERVICE_NAME", r"milvus-pulsar(?:v3)?-broker")
MILVUS_PULSAR_BROKER_SERVICE_PORT: Final[str] = os.getenv("MILVUS_PULSAR_BROKER_SERVICE_PORT", "8080")

# NOTE: v2 proxy (milvus-pulsar-proxy) uses port 8080; v3 (milvus-pulsarv3-proxy) uses port 80.
# Override MILVUS_PULSAR_PROXY_SERVICE_PORT via env var when the port differs from the default.
MILVUS_PULSAR_PROXY_SERVICE_NAME: Final[str] = os.getenv("MILVUS_PULSAR_PROXY_SERVICE_NAME", r"milvus-pulsar(?:v3)?-proxy")
MILVUS_PULSAR_PROXY_SERVICE_PORT: Final[str] = os.getenv("MILVUS_PULSAR_PROXY_SERVICE_PORT", "80")

PREREQ_RETRY_ATTEMPTS: Final[int] = int(os.getenv("MILVUS_PREREQ_RETRY_ATTEMPTS", "6"))
PREREQ_RETRY_DELAY_SECONDS: Final[float] = float(os.getenv("MILVUS_PREREQ_RETRY_DELAY_SECONDS", "5"))

PRIMARY_ENDPOINT: Final[str] = f"http://{MILVUS_SERVICE_NAME}.{MILVUS_NAMESPACE}.svc.cluster.local:{MILVUS_SERVICE_PORT}"

_base = KubernetesPrerequisiteChecks(COMPONENT_NAME, PRIMARY_ENDPOINT)
logger = _base.logger
results = _base.results


@dataclass(frozen=True)
class NamedServiceCheck:
    """A named service prerequisite check item."""

    label: str
    service_name: str
    expected_port: str
    require_ready_endpoints: bool = False


SERVICE_CHECKS: Final[list[NamedServiceCheck]] = [
    # Main Milvus service: validate both ports, but require ready endpoints only once.
    NamedServiceCheck("Milvus gRPC", MILVUS_SERVICE_NAME, MILVUS_SERVICE_PORT, False),
    NamedServiceCheck("Milvus health", MILVUS_SERVICE_NAME, MILVUS_HEALTH_PORT, True),

    # Internal services needed later by the real sanity flow.
    # Here we only validate service existence + port mapping.
    NamedServiceCheck("StreamingNode", MILVUS_STREAMINGNODE_SERVICE_NAME, MILVUS_STREAMINGNODE_SERVICE_PORT, False),
    NamedServiceCheck("QueryNode", MILVUS_QUERYNODE_SERVICE_NAME, MILVUS_QUERYNODE_SERVICE_PORT, False),
    NamedServiceCheck("MixCoord", MILVUS_MIXCOORD_SERVICE_NAME, MILVUS_MIXCOORD_SERVICE_PORT, False),
    NamedServiceCheck("DataNode", MILVUS_DATANODE_SERVICE_NAME, MILVUS_DATANODE_SERVICE_PORT, False),
    NamedServiceCheck("etcd", MILVUS_ETCD_SERVICE_NAME, MILVUS_ETCD_SERVICE_PORT, False),
    NamedServiceCheck("Pulsar ZooKeeper", MILVUS_PULSAR_ZOOKEEPER_SERVICE_NAME, MILVUS_PULSAR_ZOOKEEPER_SERVICE_PORT, False),
    NamedServiceCheck("Pulsar Bookie", MILVUS_PULSAR_BOOKIE_SERVICE_NAME, MILVUS_PULSAR_BOOKIE_SERVICE_PORT, False),
    NamedServiceCheck("Pulsar Broker", MILVUS_PULSAR_BROKER_SERVICE_NAME, MILVUS_PULSAR_BROKER_SERVICE_PORT, False),
    NamedServiceCheck("Pulsar Proxy", MILVUS_PULSAR_PROXY_SERVICE_NAME, MILVUS_PULSAR_PROXY_SERVICE_PORT, False),
]


def _sleep_before_retry(kind: str, service_name: str, attempt: int) -> None:
    """Sleep before the next retry with a structured log message."""
    if attempt >= PREREQ_RETRY_ATTEMPTS:
        return

    logger.info(
        "%s for service '%s' not ready yet (attempt %d/%d). Retrying in %.1fs...",
        kind,
        service_name,
        attempt,
        PREREQ_RETRY_ATTEMPTS,
        PREREQ_RETRY_DELAY_SECONDS,
    )
    time.sleep(PREREQ_RETRY_DELAY_SECONDS)


def _get_ready_endpoints(service_name: str) -> list[str]:
    """Return ready endpoint IPs for a service."""
    result = _base.k8s.kubectl(
        "get",
        "endpoints",
        service_name,
        "-n",
        MILVUS_NAMESPACE,
        "-o",
        r"jsonpath={range .subsets[*].addresses[*]}{.ip}{'\n'}{end}",
        timeout=_base.timeout_seconds,
        check=False,
    )
    if result.returncode != 0:
        return []
    return [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]


def _get_not_ready_endpoints(service_name: str) -> list[str]:
    """Return notReady endpoint IPs for a service, if any."""
    result = _base.k8s.kubectl(
        "get",
        "endpoints",
        service_name,
        "-n",
        MILVUS_NAMESPACE,
        "-o",
        r"jsonpath={range .subsets[*].notReadyAddresses[*]}{.ip}{'\n'}{end}",
        timeout=_base.timeout_seconds,
        check=False,
    )
    if result.returncode != 0:
        return []
    return [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]


def _resolve_service_name(namespace: str, name_or_pattern: str) -> str | None:
    """Return the first service name in *namespace* matching *name_or_pattern*.

    Tries an exact-name lookup first (fast path). If that fails, lists all
    services in the namespace and returns the first whose name is a full regex
    match for *name_or_pattern*. This lets callers use patterns such as
    ``milvus-pulsar(?:v3)?-broker`` to match both v2 and v3 service names.

    Returns the resolved service name, or ``None`` if no match is found.
    """
    # Fast path: exact-name lookup avoids iterating all services
    exact = _base.k8s.kubectl(
        "get", "svc", name_or_pattern, "-n", namespace, "-o", "name",
        timeout=_base.timeout_seconds, check=False,
    )
    if exact.returncode == 0 and (exact.stdout or "").strip():
        return name_or_pattern

    # Regex path: list all services and return the first full match
    listing = _base.k8s.kubectl(
        "get", "svc", "-n", namespace, "-o", "name",
        timeout=_base.timeout_seconds, check=False,
    )
    if listing.returncode != 0:
        return None
    try:
        pattern = re.compile(name_or_pattern)
    except re.error:
        logger.warning("Invalid regex pattern for service name: '%s'", name_or_pattern)
        return None
    for line in (listing.stdout or "").splitlines():
        svc_name = line.removeprefix("service/").strip()
        if svc_name and pattern.fullmatch(svc_name):
            logger.debug("Resolved service pattern '%s' -> '%s'", name_or_pattern, svc_name)
            return svc_name
    return None


def _check_service_exists(service_label: str, service_name: str) -> bool:
    function_name = f"Service Check [{service_label}]"

    for attempt in range(1, PREREQ_RETRY_ATTEMPTS + 1):
        try:
            result = _base.k8s.kubectl(
                "get",
                "svc",
                service_name,
                "-n",
                MILVUS_NAMESPACE,
                "-o",
                "name",
                timeout=_base.timeout_seconds,
                check=False,
            )

            service_ref = (result.stdout or "").strip()
            if result.returncode == 0 and service_ref:
                results.add_passed(function_name, service_ref)
                return True

            if attempt < PREREQ_RETRY_ATTEMPTS:
                _sleep_before_retry("Service check", service_name, attempt)
                continue

            note = (result.stderr or result.stdout or "service not found").strip()
            results.add_failed(function_name, note)
            _base.dump_diagnostics(MILVUS_NAMESPACE, service_name)
            return False

        except (subprocess.TimeoutExpired, OSError) as exc:
            if attempt < PREREQ_RETRY_ATTEMPTS:
                _sleep_before_retry("Service check", service_name, attempt)
                continue

            results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            _base.dump_diagnostics(MILVUS_NAMESPACE, service_name)
            return False

    return False


def _check_service_port(service_label: str, service_name: str, expected_port: str) -> bool:
    function_name = f"Service Port Check [{service_label}]"

    for attempt in range(1, PREREQ_RETRY_ATTEMPTS + 1):
        try:
            result = _base.k8s.kubectl(
                "get",
                "svc",
                service_name,
                "-n",
                MILVUS_NAMESPACE,
                "-o",
                r"jsonpath={range .spec.ports[*]}{.port}{'\n'}{end}",
                timeout=_base.timeout_seconds,
                check=False,
            )

            if result.returncode == 0:
                ports = [item.strip() for item in (result.stdout or "").splitlines() if item.strip()]
                if expected_port in ports:
                    results.add_passed(function_name, f"expected port {expected_port} found")
                    return True

                if attempt < PREREQ_RETRY_ATTEMPTS:
                    _sleep_before_retry("Service port check", service_name, attempt)
                    continue

                results.add_failed(
                    function_name,
                    f"expected port {expected_port} not found; actual ports: {', '.join(ports) or '(none)'}",
                )
                _base.dump_diagnostics(MILVUS_NAMESPACE, service_name)
                return False

            if attempt < PREREQ_RETRY_ATTEMPTS:
                _sleep_before_retry("Service port check", service_name, attempt)
                continue

            note = (result.stderr or result.stdout or "failed to read service ports").strip()
            results.add_failed(function_name, note)
            _base.dump_diagnostics(MILVUS_NAMESPACE, service_name)
            return False

        except (subprocess.TimeoutExpired, OSError) as exc:
            if attempt < PREREQ_RETRY_ATTEMPTS:
                _sleep_before_retry("Service port check", service_name, attempt)
                continue

            results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            _base.dump_diagnostics(MILVUS_NAMESPACE, service_name)
            return False

    return False


def _check_service_endpoints(service_label: str, service_name: str) -> bool:
    function_name = f"Endpoints Check [{service_label}]"

    for attempt in range(1, PREREQ_RETRY_ATTEMPTS + 1):
        try:
            ready_endpoints = _get_ready_endpoints(service_name)
            if ready_endpoints:
                results.add_passed(function_name, f"ready endpoint count={len(ready_endpoints)}")
                return True

            if attempt < PREREQ_RETRY_ATTEMPTS:
                not_ready = _get_not_ready_endpoints(service_name)
                if not_ready:
                    logger.info(
                        "Service '%s' currently has only not-ready endpoints (%d). Waiting for ready endpoints...",
                        service_name,
                        len(not_ready),
                    )
                _sleep_before_retry("Endpoints check", service_name, attempt)
                continue

            not_ready = _get_not_ready_endpoints(service_name)
            if not_ready:
                results.add_failed(
                    function_name,
                    f"service has no ready endpoint addresses; not-ready endpoints: {len(not_ready)}",
                )
            else:
                results.add_failed(function_name, "service has no ready endpoint addresses")

            _base.dump_diagnostics(MILVUS_NAMESPACE, service_name)
            return False

        except (subprocess.TimeoutExpired, OSError) as exc:
            if attempt < PREREQ_RETRY_ATTEMPTS:
                _sleep_before_retry("Endpoints check", service_name, attempt)
                continue

            results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
            _base.dump_diagnostics(MILVUS_NAMESPACE, service_name)
            return False

    return False


def _run_service_check(service_check: NamedServiceCheck) -> None:
    """Run the selected prerequisite sequence for one service."""
    # Resolve the actual service name — the stored name may be a regex pattern
    # (e.g. ``milvus-pulsar(?:v3)?-broker``) supporting optional versioning.
    # Falls back to the original value if resolution fails; the check functions
    # will then report a clear "not found" failure with retry.
    resolved_name = _resolve_service_name(MILVUS_NAMESPACE, service_check.service_name) or service_check.service_name
    steps = [
        (
            f"Service Check [{service_check.label}]",
            lambda: _check_service_exists(service_check.label, resolved_name),
        ),
        (
            f"Service Port Check [{service_check.label}]",
            lambda: _check_service_port(service_check.label, resolved_name, service_check.expected_port),
        ),
    ]

    if service_check.require_ready_endpoints:
        steps.append(
            (
                f"Endpoints Check [{service_check.label}]",
                lambda: _check_service_endpoints(service_check.label, resolved_name),
            )
        )

    for index, (step_name, step_fn) in enumerate(steps):
        if not step_fn():
            for skip_name, _ in steps[index + 1:]:
                results.add_skipped(skip_name, f"Skipped because prerequisite step '{step_name}' failed")
            break


def milvus_k8s_prerequisites_main() -> None:
    """Main function for the Milvus Kubernetes prerequisite checks."""
    _base.context_info()

    env_values = {
        "REGION_NAME": os.getenv("REGION_NAME", ""),
        "ENVIRONMENT_NAME": os.getenv("ENVIRONMENT_NAME", ""),
        "MILVUS_NAMESPACE": MILVUS_NAMESPACE,
        "MILVUS_SERVICE_NAME": MILVUS_SERVICE_NAME,
        "MILVUS_SERVICE_PORT": MILVUS_SERVICE_PORT,
    }

    if not _base.check_required_env_vars(env_values):
        results.add_skipped("Namespace Check", "Skipped because prerequisite step 'Prerequisites' failed")
        for service_check in SERVICE_CHECKS:
            results.add_skipped(f"Service Check [{service_check.label}]", "Skipped because prerequisite step 'Prerequisites' failed")
            results.add_skipped(f"Service Port Check [{service_check.label}]", "Skipped because prerequisite step 'Prerequisites' failed")
            if service_check.require_ready_endpoints:
                results.add_skipped(f"Endpoints Check [{service_check.label}]", "Skipped because prerequisite step 'Prerequisites' failed")
        results.print_results()
        return

    if not _base.check_namespace_exists(MILVUS_NAMESPACE):
        for service_check in SERVICE_CHECKS:
            results.add_skipped(f"Service Check [{service_check.label}]", "Skipped because prerequisite step 'Namespace Check' failed")
            results.add_skipped(f"Service Port Check [{service_check.label}]", "Skipped because prerequisite step 'Namespace Check' failed")
            if service_check.require_ready_endpoints:
                results.add_skipped(f"Endpoints Check [{service_check.label}]", "Skipped because prerequisite step 'Namespace Check' failed")
        results.print_results()
        return

    for service_check in SERVICE_CHECKS:
        _run_service_check(service_check)

    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(milvus_k8s_prerequisites_main))