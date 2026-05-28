"""Kubernetes prerequisite checks for LiteLLM.

This script validates Kubernetes runtime prerequisites before running
`litellm_sanity.py` in the All AWS Check Availability workflow.

Validates:
  - Namespace exists
  - Expected LiteLLM service exists
  - Expected LiteLLM service port exists
  - Service endpoints are populated
  - Expected LiteLLM workload exists and is available
  - LiteLLM pods are Running and Ready
  - No critical pod states are present (CrashLoopBackOff, ImagePullBackOff,
    ErrImagePull, CreateContainerConfigError, OOMKilled)
  - Pending pods are not stuck beyond a configurable threshold
  - Kubernetes warning events are surfaced as warnings (non-blocking)

All checks are read-only.

Exit code convention:
  0 = PASS
  1 = WARNING / PASS WITH WARNINGS
  2 = FAIL
"""

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                       # noqa: E402  # pylint: disable=wrong-import-position
import os                                         # noqa: E402  # pylint: disable=wrong-import-position
import subprocess                                 # noqa: E402  # pylint: disable=wrong-import-position
from datetime import datetime, timezone           # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                          # noqa: E402  # pylint: disable=wrong-import-position

# Local imports
from utilities.k8s_prerequisite_checks import (   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
    KubernetesPrerequisiteChecks,
)


# ---------------------------------------------------------------------------
# Configuration — all values are overridable via environment variables
# ---------------------------------------------------------------------------
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

LITELLM_NAMESPACE: Final[str] = os.getenv("LITELLM_NAMESPACE", "litellm")
LITELLM_SERVICE_NAME: Final[str] = os.getenv("LITELLM_SERVICE_NAME", "litellm")
LITELLM_SERVICE_PORT: Final[str] = os.getenv("LITELLM_SERVICE_PORT", "4000")

# Supports deployment (default) and statefulset workloads.
LITELLM_WORKLOAD_KIND: Final[str] = os.getenv("LITELLM_WORKLOAD_KIND", "auto").strip().lower()
LITELLM_DEPLOYMENT_NAME: Final[str] = os.getenv("LITELLM_DEPLOYMENT_NAME", "").strip()
LITELLM_POD_LABEL_SELECTOR: Final[str] = os.getenv("LITELLM_POD_LABEL_SELECTOR", "").strip()

LITELLM_RESTART_WARN_THRESHOLD_RAW: Final[str] = os.getenv("LITELLM_RESTART_WARN_THRESHOLD", "5")
LITELLM_PENDING_TOO_LONG_MINUTES_RAW: Final[str] = os.getenv("LITELLM_PENDING_TOO_LONG_MINUTES", "15")

COMPONENT_NAME: Final[str] = "litellm"

_k8s_checks = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{LITELLM_SERVICE_NAME}.{LITELLM_NAMESPACE}.svc:{LITELLM_SERVICE_PORT}",
)
logger = _k8s_checks.logger
results = _k8s_checks.results

CRITICAL_WAITING_REASONS: Final[set[str]] = {
    "CrashLoopBackOff",
    "ImagePullBackOff",
    "ErrImagePull",
    "CreateContainerConfigError",
}


def _parse_k8s_timestamp(ts_value: str) -> datetime | None:
    """Parse Kubernetes RFC3339 timestamps safely."""
    if not ts_value:
        return None

    normalized = ts_value
    if normalized.endswith("Z"):
        normalized = normalized[:-1] + "+00:00"

    try:
        return datetime.fromisoformat(normalized)
    except ValueError:
        return None


def _list_workload_names(namespace: str, resource_kind: str, label_selector: str | None) -> list[str]:
    """List workload names (deployment/statefulset) optionally filtered by selector."""
    cmd: list[str] = [
        "get",
        resource_kind,
        "-n",
        namespace,
        "-o",
        "json",
    ]
    if label_selector:
        cmd.extend(["-l", label_selector])

    response = _k8s_checks.k8s.kubectl(*cmd, timeout=_k8s_checks.timeout_seconds, check=False)
    if response.returncode != 0:
        return []

    try:
        payload = json.loads(response.stdout or "{}")
    except json.JSONDecodeError as exc:
        results.add_failed(
            "Workload Discovery Check",
            f"failed to parse kubectl {resource_kind} JSON: {type(exc).__name__}: {exc}",
        )
        return []

    items = payload.get("items", [])
    return [item.get("metadata", {}).get("name", "") for item in items if item.get("metadata", {}).get("name")]


def _parse_int_setting(name: str, raw_value: str, *, minimum: int = 0) -> int | None:
    """Parse integer setting safely and record FAILED result on invalid values."""
    try:
        parsed = int(raw_value)
    except ValueError:
        results.add_failed(
            "Prerequisites",
            f"invalid integer value for {name}: '{raw_value}'",
        )
        return None

    if parsed < minimum:
        results.add_failed(
            "Prerequisites",
            f"invalid value for {name}: {parsed} (must be >= {minimum})",
        )
        return None

    return parsed


def _get_effective_selector(namespace: str, service_name: str) -> str | None:
    """Resolve the best selector for LiteLLM pods.

    Priority:
      1. Explicit env selector (LITELLM_POD_LABEL_SELECTOR)
      2. Service selector from Kubernetes service object
      3. Helm common label fallback by instance name
    """
    if LITELLM_POD_LABEL_SELECTOR:
        return LITELLM_POD_LABEL_SELECTOR

    service_selector = _k8s_checks.get_service_selector(namespace, service_name)
    if service_selector:
        return service_selector

    return f"app.kubernetes.io/instance={service_name}"


def _evaluate_workload(namespace: str, resource_kind: str, workload_name: str) -> tuple[bool, str, bool]:
    """Evaluate one workload candidate and return (ok, detail, warned)."""
    response = _k8s_checks.k8s.kubectl(
        "get",
        resource_kind,
        workload_name,
        "-n",
        namespace,
        "-o",
        "json",
        timeout=_k8s_checks.timeout_seconds,
        check=False,
    )

    if response.returncode != 0:
        detail = (response.stderr or response.stdout or f"{resource_kind}/{workload_name} not found").strip()
        return False, detail, False

    payload = json.loads(response.stdout or "{}")
    spec_replicas = payload.get("spec", {}).get("replicas", 0) or 0
    status = payload.get("status", {})
    ready_replicas = status.get("readyReplicas", 0) or 0
    available_replicas = status.get("availableReplicas", 0) or 0

    if spec_replicas == 0:
        return True, f"{resource_kind}/{workload_name} has 0 desired replicas", True

    if ready_replicas >= spec_replicas:
        return (
            True,
            f"{resource_kind}/{workload_name}: replicas {ready_replicas}/{spec_replicas} ready, {available_replicas} available",
            False,
        )

    return (
        False,
        f"{resource_kind}/{workload_name}: replicas {ready_replicas}/{spec_replicas} ready (expected {spec_replicas})",
        False,
    )


def _check_workload_available(
    namespace: str,
    workload_kind: str,
    workload_name: str,
    service_selector: str | None,
) -> bool:
    """Check that LiteLLM workload exists and is available.

    Supports:
      - configured explicit workload name (LITELLM_DEPLOYMENT_NAME)
      - selector-based discovery from LiteLLM service selector
      - workload kind: deployment, statefulset, auto
    """
    function_name = "Workload Check"

    if workload_kind not in {"deployment", "statefulset", "sts", "auto"}:
        results.add_failed(
            function_name,
            (
                f"unsupported LITELLM_WORKLOAD_KIND='{workload_kind}'; "
                "supported values: auto, deployment, statefulset"
            ),
        )
        return False

    kind_sequence: list[str]
    if workload_kind == "deployment":
        kind_sequence = ["deployment"]
    elif workload_kind in {"statefulset", "sts"}:
        kind_sequence = ["statefulset"]
    else:
        kind_sequence = ["deployment", "statefulset"]

    candidates: list[tuple[str, str]] = []
    seen: set[tuple[str, str]] = set()

    if workload_name:
        if workload_kind == "auto":
            explicit_kinds = ["deployment", "statefulset"]
        elif workload_kind in {"statefulset", "sts"}:
            explicit_kinds = ["statefulset"]
        else:
            explicit_kinds = ["deployment"]

        for explicit_kind in explicit_kinds:
            entry = (explicit_kind, workload_name)
            if entry not in seen:
                candidates.append(entry)
                seen.add(entry)

    if service_selector:
        for kind in kind_sequence:
            resource_kind = "deployments" if kind == "deployment" else "statefulsets"
            for discovered_name in _list_workload_names(namespace, resource_kind, service_selector):
                entry = (kind, discovered_name)
                if entry not in seen:
                    candidates.append(entry)
                    seen.add(entry)

    if not candidates and not workload_name:
        # Fallback by name pattern if selector-based discovery finds nothing.
        for kind in kind_sequence:
            resource_kind = "deployments" if kind == "deployment" else "statefulsets"
            for discovered_name in _list_workload_names(namespace, resource_kind, None):
                if LITELLM_SERVICE_NAME in discovered_name:
                    entry = (kind, discovered_name)
                    if entry not in seen:
                        candidates.append(entry)
                        seen.add(entry)

    if not candidates:
        if workload_name:
            candidates = [("deployment", workload_name)]
        else:
            details = (
                "no workload candidates found"
                if not service_selector
                else f"no workloads found for selector '{service_selector}'"
            )
            results.add_failed(function_name, details)
            return False

    failures: list[str] = []
    for kind, name in candidates:
        resource_kind = "deployment" if kind == "deployment" else "statefulset"
        try:
            is_ok, details, is_warn = _evaluate_workload(namespace, resource_kind, name)
            if is_ok:
                if is_warn:
                    results.add_warned(function_name, details)
                else:
                    results.add_passed(function_name, details)
                return True
            failures.append(details)
        except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError, ValueError) as exc:
            failures.append(f"{resource_kind}/{name}: {type(exc).__name__}: {exc}")

    results.add_failed(function_name, "; ".join(failures[:5]))
    return False


def _check_critical_pod_states(namespace: str, label_selector: str | None, pending_too_long_minutes: int) -> bool:
    """Fail when critical pod states or long-pending pods are detected."""
    function_name = "Pod Critical State Check"
    cmd: list[str] = ["get", "pods", "-n", namespace, "-o", "json"]
    if label_selector:
        cmd.extend(["-l", label_selector])

    try:
        response = _k8s_checks.k8s.kubectl(*cmd, timeout=_k8s_checks.timeout_seconds, check=False)
        if response.returncode != 0:
            results.add_failed(
                function_name,
                (response.stderr or response.stdout or "failed to list pods").strip(),
            )
            return False

        data = json.loads(response.stdout or "{}")
        pods = data.get("items", [])
        if not pods:
            selector_info = f" (selector: {label_selector})" if label_selector else ""
            results.add_failed(function_name, f"no pods found{selector_info}")
            return False

        now = datetime.now(timezone.utc)
        failures: list[str] = []

        for pod in pods:
            pod_name = pod.get("metadata", {}).get("name", "unknown")
            pod_phase = pod.get("status", {}).get("phase", "Unknown")

            status_groups = [
                pod.get("status", {}).get("initContainerStatuses", []),
                pod.get("status", {}).get("containerStatuses", []),
            ]
            for status_list in status_groups:
                for container_status in status_list:
                    container_name = container_status.get("name", "?")

                    waiting = container_status.get("state", {}).get("waiting", {})
                    waiting_reason = waiting.get("reason", "")
                    if waiting_reason in CRITICAL_WAITING_REASONS:
                        failures.append(f"{pod_name}/{container_name}: waiting={waiting_reason}")

                    terminated = container_status.get("state", {}).get("terminated", {})
                    terminated_reason = terminated.get("reason", "")
                    if terminated_reason == "OOMKilled":
                        failures.append(f"{pod_name}/{container_name}: terminated=OOMKilled")

            if pod_phase == "Pending":
                created_at_raw = pod.get("metadata", {}).get("creationTimestamp", "")
                created_at = _parse_k8s_timestamp(created_at_raw)
                if created_at is not None:
                    pending_minutes = (now - created_at).total_seconds() / 60.0
                    if pending_minutes >= pending_too_long_minutes:
                        failures.append(
                            f"{pod_name}: Pending for {int(pending_minutes)}m "
                            f"(threshold {pending_too_long_minutes}m)"
                        )

        if failures:
            details = "; ".join(failures[:8])
            if len(failures) > 8:
                details += f" (+{len(failures) - 8} more)"
            results.add_failed(function_name, details)
            return False

        results.add_passed(function_name, "no critical pod states detected")
        return True

    except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return False


def _check_warning_events(namespace: str) -> bool:
    """Surface warning events as warnings without hard-failing prerequisites."""
    function_name = "Warning Events Check"

    try:
        response = _k8s_checks.k8s.kubectl(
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

        if response.returncode != 0:
            details = (response.stderr or response.stdout or "failed to list warning events").strip()
            results.add_warned(function_name, details)
            return True

        payload = json.loads(response.stdout or "{}")
        items = payload.get("items", [])

        if not items:
            results.add_passed(function_name, "no warning events found")
            return True

        reason_counts: dict[str, int] = {}
        for event in items:
            reason = str(event.get("reason") or "Unknown")
            reason_counts[reason] = reason_counts.get(reason, 0) + 1

        top_reasons = sorted(reason_counts.items(), key=lambda entry: entry[1], reverse=True)[:5]
        summary = ", ".join(f"{reason}={count}" for reason, count in top_reasons)

        results.add_warned(
            function_name,
            f"warning events={len(items)}; top reasons: {summary}",
        )
        return True

    except (subprocess.TimeoutExpired, OSError, json.JSONDecodeError) as exc:
        results.add_warned(function_name, f"{type(exc).__name__}: {exc}")
        return True


def _derive_exit_code_from_results() -> int:
    """Return 0=PASS, 1=WARNING, 2=FAIL based on recorded check statuses."""
    results_dict = results.to_dict()
    checks = results_dict.get("checks", [])

    statuses = {
        str(item.get("status", ""))
        for item in checks
        if isinstance(item, dict)
    }

    if "FAILED" in statuses:
        return 2
    if "WARNED" in statuses:
        return 1
    return 0


def litellm_k8s_prerequisites_main() -> None:
    """Run full LiteLLM Kubernetes prerequisite checks."""
    _k8s_checks.context_info()

    required_env: dict[str, str] = {
        "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
        "REGION_NAME": REGION_NAME,
        "LITELLM_NAMESPACE": LITELLM_NAMESPACE,
        "LITELLM_SERVICE_NAME": LITELLM_SERVICE_NAME,
        "LITELLM_SERVICE_PORT": LITELLM_SERVICE_PORT,
    }

    if not _k8s_checks.check_required_env_vars(required_env):
        results.print_results()
        return

    restart_warn_threshold = _parse_int_setting(
        "LITELLM_RESTART_WARN_THRESHOLD",
        LITELLM_RESTART_WARN_THRESHOLD_RAW,
        minimum=0,
    )
    pending_too_long_minutes = _parse_int_setting(
        "LITELLM_PENDING_TOO_LONG_MINUTES",
        LITELLM_PENDING_TOO_LONG_MINUTES_RAW,
        minimum=1,
    )
    if restart_warn_threshold is None or pending_too_long_minutes is None:
        results.print_results()
        return

    if not _k8s_checks.check_namespace_exists(LITELLM_NAMESPACE):
        results.print_results()
        return

    if not _k8s_checks.check_service_exists(LITELLM_NAMESPACE, LITELLM_SERVICE_NAME):
        results.print_results()
        return

    if not _k8s_checks.check_service_port(
        LITELLM_NAMESPACE,
        LITELLM_SERVICE_NAME,
        LITELLM_SERVICE_PORT,
    ):
        results.print_results()
        return

    if not _k8s_checks.check_service_endpoints(LITELLM_NAMESPACE, LITELLM_SERVICE_NAME):
        results.print_results()
        return

    service_selector = _get_effective_selector(LITELLM_NAMESPACE, LITELLM_SERVICE_NAME)

    if not _check_workload_available(
        LITELLM_NAMESPACE,
        LITELLM_WORKLOAD_KIND,
        LITELLM_DEPLOYMENT_NAME,
        service_selector,
    ):
        results.print_results()
        return

    if not _k8s_checks.check_pod_health(
        LITELLM_NAMESPACE,
        label_selector=service_selector,
        restart_warn_threshold=restart_warn_threshold,
    ):
        results.print_results()
        return

    if not _check_critical_pod_states(
        LITELLM_NAMESPACE,
        service_selector,
        pending_too_long_minutes,
    ):
        results.print_results()
        return

    _check_warning_events(LITELLM_NAMESPACE)
    results.print_results()


if __name__ == "__main__":
    try:
        litellm_k8s_prerequisites_main()
        exit_code = _derive_exit_code_from_results()
    except Exception as exc:  # pylint: disable=broad-except
        results.add_failed("Unhandled Exception", f"{type(exc).__name__}: {exc}")
        results.print_results()
        exit_code = 2

    logger.info("'%s' Kubernetes prerequisite script completed with return code %d.", "LITELLM", exit_code)
    sys.exit(exit_code)
