"""Kubernetes prerequisites validation for SecGov Audit Consumers.

Phase 1 scope:
- Kubernetes prerequisites only (no API/public endpoint checks)
- Read-only validation (kubectl get/describe style operations)

Validates:
- Required namespaces exist and are Active
- Base audit namespace passes when Active, even with no pods
- Consumer workloads exist in each required consumer namespace
  (preferred deployment name with alias fallback)
- Matched consumer workloads are ready
- Consumer pods are Running/Ready
- High restart counts are reported as WARN
- Recent Kubernetes Warning events are reported as WARN

All operations are read-only. No mutation/remediation actions are performed.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Final

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from utilities.k8s_prerequisite_checks import KubernetesPrerequisiteChecks  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error


ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

# Phase 1 is the default: missing consumer namespaces are reported as WARN,
# not FAIL. Set SECGOV_AUDIT_CONSUMERS_REQUIRED=true in the GitHub Environment
# for Phase 2 deployments where all consumer apps are expected to be running.
CONSUMERS_REQUIRED: Final[bool] = os.getenv(
    "SECGOV_AUDIT_CONSUMERS_REQUIRED", "false"
).strip().lower() not in ("false", "0", "no")

AUDIT_NAMESPACE: Final[str] = os.getenv("SECGOV_AUDIT_NAMESPACE", "audit")
AUDIT_EVENTS_NAMESPACE: Final[str] = os.getenv("SECGOV_AUDIT_EVENTS_NAMESPACE", "audit-events")
AUDIT_DOMAIN_EVENT_ROUTER_NAMESPACE: Final[str] = os.getenv(
    "SECGOV_AUDIT_DOMAIN_EVENT_ROUTER_NAMESPACE", "audit-domain-event-router"
)
DECISION_AUDIT_EVENTS_NAMESPACE: Final[str] = os.getenv(
    "SECGOV_DECISION_AUDIT_EVENTS_NAMESPACE", "decision-audit-events"
)

AUDIT_EVENTS_WORKLOAD_PREFERRED: Final[str] = os.getenv(
    "SECGOV_AUDIT_EVENTS_WORKLOAD_PREFERRED", "audit-consumer-to-audit-events"
)
AUDIT_EVENTS_WORKLOAD_ALIAS: Final[str] = os.getenv(
    "SECGOV_AUDIT_EVENTS_WORKLOAD_ALIAS", "audit-events-consumer"
)

DOMAIN_EVENT_ROUTER_WORKLOAD_PREFERRED: Final[str] = os.getenv(
    "SECGOV_DOMAIN_EVENT_ROUTER_WORKLOAD_PREFERRED", "audit-consumer-domain-event-router"
)
DOMAIN_EVENT_ROUTER_WORKLOAD_ALIAS: Final[str] = os.getenv(
    "SECGOV_DOMAIN_EVENT_ROUTER_WORKLOAD_ALIAS", "domain-event-router"
)

DECISION_AUDIT_WORKLOAD_PREFERRED: Final[str] = os.getenv(
    "SECGOV_DECISION_AUDIT_WORKLOAD_PREFERRED", "audit-consumer-to-decision-audit-events"
)
DECISION_AUDIT_WORKLOAD_ALIAS: Final[str] = os.getenv(
    "SECGOV_DECISION_AUDIT_WORKLOAD_ALIAS", "decision-audit-consumer"
)

RESTART_WARN_THRESHOLD: Final[int] = int(os.getenv("SECGOV_AUDIT_RESTART_WARN_THRESHOLD", "5"))

COMPONENT_NAME: Final[str] = "secgov-audit"

_k8s_checks = KubernetesPrerequisiteChecks(COMPONENT_NAME, "secgov-audit-k8s-prerequisites")
logger = _k8s_checks.logger
results = _k8s_checks.results


@dataclass(frozen=True)
class ConsumerWorkloadConfig:
    """Consumer workload expectation for one namespace."""

    label: str
    namespace: str
    preferred_name: str
    alias_name: str


CONSUMER_WORKLOADS: Final[list[ConsumerWorkloadConfig]] = [
    ConsumerWorkloadConfig(
        label="audit-events",
        namespace=AUDIT_EVENTS_NAMESPACE,
        preferred_name=AUDIT_EVENTS_WORKLOAD_PREFERRED,
        alias_name=AUDIT_EVENTS_WORKLOAD_ALIAS,
    ),
    ConsumerWorkloadConfig(
        label="audit-domain-event-router",
        namespace=AUDIT_DOMAIN_EVENT_ROUTER_NAMESPACE,
        preferred_name=DOMAIN_EVENT_ROUTER_WORKLOAD_PREFERRED,
        alias_name=DOMAIN_EVENT_ROUTER_WORKLOAD_ALIAS,
    ),
    ConsumerWorkloadConfig(
        label="decision-audit-events",
        namespace=DECISION_AUDIT_EVENTS_NAMESPACE,
        preferred_name=DECISION_AUDIT_WORKLOAD_PREFERRED,
        alias_name=DECISION_AUDIT_WORKLOAD_ALIAS,
    ),
]


def _namespace_prefix(namespace_label: str) -> str:
    return f"[{namespace_label}]"


def _check_namespace_active(namespace_label: str, namespace: str) -> bool:
    """Validate namespace exists and is Active."""
    prefix = _namespace_prefix(namespace_label)

    if not _k8s_checks.check_namespace_exists(namespace, check_name_prefix=prefix):
        return False

    function_name = f"{prefix} Namespace Phase Check"
    logger.info("===> Checking namespace '%s' phase is Active <===", namespace)

    try:
        result = _k8s_checks.k8s.kubectl(
            "get",
            "ns",
            namespace,
            "-o",
            "jsonpath={.status.phase}",
            timeout=_k8s_checks.timeout_seconds,
            check=False,
        )

        if result.returncode != 0:
            note = (result.stderr or result.stdout or "failed to read namespace phase").strip()
            results.add_failed(function_name, note)
            _k8s_checks.dump_diagnostics(namespace)
            return False

        phase = (result.stdout or "").strip()
        if phase == "Active":
            results.add_passed(function_name, "phase=Active")
            return True

        results.add_failed(function_name, f"phase={phase or 'Unknown'} (expected Active)")
        _k8s_checks.dump_diagnostics(namespace)
        return False

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _k8s_checks.dump_diagnostics(namespace)
        return False


def _deployment_exists(namespace: str, deployment_name: str) -> bool:
    """Return True when deployment exists."""
    result = _k8s_checks.k8s.kubectl(
        "get",
        "deployment",
        deployment_name,
        "-n",
        namespace,
        "-o",
        "name",
        timeout=_k8s_checks.timeout_seconds,
        check=False,
    )
    return result.returncode == 0 and bool((result.stdout or "").strip())


def _resolve_workload_name(config: ConsumerWorkloadConfig) -> str | None:
    """Resolve preferred deployment name with alias fallback."""
    function_name = f"[{config.label}] Workload Discovery"

    try:
        if _deployment_exists(config.namespace, config.preferred_name):
            results.add_passed(
                function_name,
                f"preferred matched: deployment/{config.preferred_name}",
            )
            return config.preferred_name

        if _deployment_exists(config.namespace, config.alias_name):
            results.add_warned(
                function_name,
                (
                    f"preferred '{config.preferred_name}' not found; "
                    f"alias matched: deployment/{config.alias_name}"
                ),
            )
            return config.alias_name

        results.add_failed(
            function_name,
            (
                f"no matching deployment found; "
                f"preferred='{config.preferred_name}', alias='{config.alias_name}'"
            ),
        )
        _k8s_checks.dump_diagnostics(config.namespace)
        return None

    except (subprocess.TimeoutExpired, OSError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _k8s_checks.dump_diagnostics(config.namespace)
        return None


def _get_deployment_selector(namespace: str, deployment_name: str) -> str | None:
    """Read deployment selector as kubectl -l compatible key=value list."""
    try:
        result = _k8s_checks.k8s.kubectl(
            "get",
            "deployment",
            deployment_name,
            "-n",
            namespace,
            "-o",
            "json",
            timeout=_k8s_checks.timeout_seconds,
            check=False,
        )
        if result.returncode != 0 or not result.stdout:
            return None

        payload = json.loads(result.stdout)
        selector = payload.get("spec", {}).get("selector", {}).get("matchLabels", {})
        if not selector:
            return None

        return ",".join(f"{key}={value}" for key, value in selector.items())

    except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError, ValueError):
        return None


def _dump_workload_diagnostics(namespace: str, deployment_name: str) -> None:
    """Log namespace diagnostics and deployment describe output."""
    _k8s_checks.dump_diagnostics(namespace)

    try:
        deployment_desc = _k8s_checks.k8s.kubectl(
            "describe",
            "deployment",
            deployment_name,
            "-n",
            namespace,
            timeout=_k8s_checks.timeout_seconds,
            check=False,
        )

        if deployment_desc.stdout:
            logger.info("=== DEPLOYMENT DESCRIPTION ===")
            logger.info("%s", deployment_desc.stdout.strip())

        if deployment_desc.stderr:
            logger.info("deployment describe stderr: %s", deployment_desc.stderr.strip())
    except (subprocess.TimeoutExpired, OSError) as exc:
        logger.info("deployment describe failed: %s: %s", type(exc).__name__, exc)


def _check_workload_readiness(namespace_label: str, namespace: str, deployment_name: str) -> bool:
    """Require matched consumer deployment to be ready."""
    function_name = f"[{namespace_label}] Workload Readiness Check"

    try:
        result = _k8s_checks.k8s.kubectl(
            "get",
            "deployment",
            deployment_name,
            "-n",
            namespace,
            "-o",
            "json",
            timeout=_k8s_checks.timeout_seconds,
            check=False,
        )

        if result.returncode != 0:
            note = (result.stderr or result.stdout or "deployment not found").strip()
            results.add_failed(function_name, note)
            _dump_workload_diagnostics(namespace, deployment_name)
            return False

        payload = json.loads(result.stdout or "{}")
        spec_replicas = int(payload.get("spec", {}).get("replicas", 0) or 0)
        status = payload.get("status", {})
        ready_replicas = int(status.get("readyReplicas", 0) or 0)
        available_replicas = int(status.get("availableReplicas", 0) or 0)

        if spec_replicas <= 0:
            results.add_failed(
                function_name,
                f"deployment '{deployment_name}' has 0 desired replicas",
            )
            _dump_workload_diagnostics(namespace, deployment_name)
            return False

        if ready_replicas >= spec_replicas and available_replicas >= spec_replicas:
            results.add_passed(
                function_name,
                (
                    f"deployment/{deployment_name}: "
                    f"ready={ready_replicas}/{spec_replicas}, "
                    f"available={available_replicas}/{spec_replicas}"
                ),
            )
            return True

        results.add_failed(
            function_name,
            (
                f"deployment/{deployment_name}: "
                f"ready={ready_replicas}/{spec_replicas}, "
                f"available={available_replicas}/{spec_replicas}"
            ),
        )
        _dump_workload_diagnostics(namespace, deployment_name)
        return False

    except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError, ValueError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        _dump_workload_diagnostics(namespace, deployment_name)
        return False


def _collect_warning_events(namespace_label: str, namespace: str) -> None:
    """Collect recent Warning events and report as WARN (informational)."""
    function_name = f"[{namespace_label}] Warning Events"

    try:
        result = _k8s_checks.k8s.kubectl(
            "get",
            "events",
            "-n",
            namespace,
            "--field-selector",
            "type=Warning",
            "-o",
            "json",
            timeout=_k8s_checks.timeout_seconds,
            check=False,
        )

        if result.returncode != 0:
            note = (result.stderr or result.stdout or "failed to list warning events").strip()
            results.add_warned(function_name, f"could not query warning events: {note}")
            return

        payload = json.loads(result.stdout or "{}")
        items = payload.get("items", [])
        if not items:
            results.add_passed(function_name, "no Warning events")
            return

        sorted_items = sorted(
            items,
            key=lambda event: str(
                event.get("eventTime")
                or event.get("lastTimestamp")
                or event.get("metadata", {}).get("creationTimestamp")
                or ""
            ),
        )
        latest = sorted_items[-1]
        latest_reason = latest.get("reason", "unknown")
        latest_message = str(latest.get("message", "")).strip()
        if len(latest_message) > 160:
            latest_message = f"{latest_message[:157]}..."

        results.add_warned(
            function_name,
            f"{len(items)} warning event(s); latest={latest_reason}: {latest_message or '(no message)'}",
        )

    except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError, ValueError) as exc:
        results.add_warned(function_name, f"could not parse warning events: {type(exc).__name__}: {exc}")


def _run_consumer_namespace_validation(config: ConsumerWorkloadConfig, *, required: bool = True) -> None:
    """Run full validation for one consumer namespace.

    When ``required=False`` (Phase 1 mode) and the namespace does not yet
    exist, all checks for that namespace are recorded as WARN/SKIPPED instead
    of FAILED, so the overall result stays at WARNING rather than FAILED.
    If the namespace does exist the full validation always runs regardless of
    the ``required`` flag.
    """
    namespace_label = config.label
    prefix = _namespace_prefix(namespace_label)

    # Phase 1 short-circuit: namespace not yet deployed → warn, do not fail.
    if not required:
        try:
            result = _k8s_checks.k8s.kubectl(
                "get", "ns", config.namespace,
                timeout=_k8s_checks.timeout_seconds,
                check=False,
            )
        except (subprocess.TimeoutExpired, OSError):
            # Real connectivity/permission error — fall through to standard
            # validation so it is reported as a proper FAIL.
            result = None

        if result is not None and result.returncode != 0:
            stderr_lower = (result.stderr or result.stdout or "").strip().lower()
            if "notfound" in stderr_lower or "not found" in stderr_lower:
                # Genuine "namespace not found" — safe to treat as Phase 1.
                # Record as SKIPPED (not WARNED) to reduce expected-noise in
                # environments where consumers are intentionally not deployed yet.
                skip_reason = "Phase 1 — consumer app not yet deployed"
                results.add_skipped(
                    f"{prefix} Namespace Check",
                    f"namespace '{config.namespace}' not found ({skip_reason})",
                )
                for check_suffix in (
                    "Namespace Phase Check",
                    "Workload Discovery",
                    "Workload Readiness Check",
                    "Pod Health Check",
                    "Pod Restart Warning",
                    "Warning Events",
                ):
                    results.add_skipped(f"{prefix} {check_suffix}", f"Skipped because {skip_reason}")
                return
            # Any other error (Forbidden, network issue, etc.) — fall through
            # to standard validation so it is reported as a proper FAIL.
        # returncode == 0 or connectivity error → fall through to full validation.

    if not _check_namespace_active(namespace_label, config.namespace):
        results.add_skipped(f"{prefix} Workload Discovery", "Skipped because namespace validation failed")
        results.add_skipped(f"[{namespace_label}] Workload Readiness Check", "Skipped because namespace validation failed")
        results.add_skipped(f"{prefix} Pod Health Check", "Skipped because namespace validation failed")
        results.add_skipped(f"{prefix} Pod Restart Warning", "Skipped because namespace validation failed")
        results.add_skipped(f"{prefix} Warning Events", "Skipped because namespace validation failed")
        return

    selected_workload = _resolve_workload_name(config)
    if not selected_workload:
        results.add_skipped(f"[{namespace_label}] Workload Readiness Check", "Skipped because workload discovery failed")
        results.add_skipped(f"{prefix} Pod Health Check", "Skipped because workload discovery failed")
        results.add_skipped(f"{prefix} Pod Restart Warning", "Skipped because workload discovery failed")
        _collect_warning_events(namespace_label, config.namespace)
        return

    if not _check_workload_readiness(namespace_label, config.namespace, selected_workload):
        results.add_skipped(f"{prefix} Pod Health Check", "Skipped because workload readiness failed")
        results.add_skipped(f"{prefix} Pod Restart Warning", "Skipped because workload readiness failed")
        _collect_warning_events(namespace_label, config.namespace)
        return

    label_selector = _get_deployment_selector(config.namespace, selected_workload)
    if not label_selector:
        results.add_failed(
            f"[{namespace_label}] Pod Selector Check",
            f"deployment/{selected_workload} has no selector.matchLabels",
        )
        _dump_workload_diagnostics(config.namespace, selected_workload)
        _collect_warning_events(namespace_label, config.namespace)
        return

    _k8s_checks.check_pod_health(
        config.namespace,
        label_selector=label_selector,
        restart_warn_threshold=RESTART_WARN_THRESHOLD,
        check_name_prefix=prefix,
    )

    _collect_warning_events(namespace_label, config.namespace)


def secgov_audit_k8s_prerequisites_main() -> None:
    """Run SecGov Audit Consumers Kubernetes prerequisites checks."""
    _k8s_checks.context_info()

    required_env = {
        "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
        "REGION_NAME": REGION_NAME,
    }

    if not _k8s_checks.check_required_env_vars(required_env):
        results.print_results()
        return

    if _check_namespace_active("audit", AUDIT_NAMESPACE):
        results.add_passed(
            "[audit] Namespace Workload Policy",
            "namespace is Active; empty namespace is allowed in Phase 1",
        )
        _collect_warning_events("audit", AUDIT_NAMESPACE)
    else:
        results.add_skipped("[audit] Namespace Workload Policy", "Skipped because namespace validation failed")
        results.add_skipped("[audit] Warning Events", "Skipped because namespace validation failed")

    for consumer in CONSUMER_WORKLOADS:
        _run_consumer_namespace_validation(consumer, required=CONSUMERS_REQUIRED)

    results.print_results()


if __name__ == "__main__":
    sys.exit(_k8s_checks.execute(secgov_audit_k8s_prerequisites_main))
