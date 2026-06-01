"""Kubernetes prerequisite validation for Marketplace.

Read-only checks for Marketplace workloads and routing prerequisites.
This script is designed for the All AWS Check Availability workflow.

Exit code convention:
  0 = OK/PASS
  1 = WARNING (no failures, but warnings present)
  2 = CRITICAL/FAIL (one or more failed checks)
"""

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                      # noqa: E402  # pylint: disable=wrong-import-position
import os                                        # noqa: E402  # pylint: disable=wrong-import-position
from datetime import datetime, timezone          # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                         # noqa: E402  # pylint: disable=wrong-import-position

# Local imports
from utilities.k8s_prerequisite_checks import (  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
    KubernetesPrerequisiteChecks,
)

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

MARKETPLACE_NAMESPACE: Final[str] = os.getenv("MARKETPLACE_NAMESPACE", "marketplace")

MARKETPLACE_EXPECTED_DEPLOYMENTS_CSV: Final[str] = os.getenv(
    "MARKETPLACE_EXPECTED_DEPLOYMENTS",
    (
        "a2avalidator,codecompliance,codestructure,databasemcp-mcp-server,"
        "helmgen-stream,imagegen,mcpscm,milvus-mcp,neumpapi,neumpmcp,neumpui,"
        "objectstoremcp,rai-agent,secretstoremcp,security-agent"
    ),
)

MARKETPLACE_EXPECTED_SERVICES_CSV: Final[str] = os.getenv(
    "MARKETPLACE_EXPECTED_SERVICES",
    (
        "a2avalidator,codecompliance,codestructure,databasemcp-mcp-server,"
        "helmgen-stream,imagegen,mcpscm,milvus-mcp,neumpapi,neumpmcp,neumpui,"
        "objectstoremcp,rai-agent,secretstoremcp,security-agent"
    ),
)

MARKETPLACE_EXPECTED_ENDPOINT_SERVICES_CSV: Final[str] = os.getenv(
    "MARKETPLACE_EXPECTED_ENDPOINT_SERVICES",
    MARKETPLACE_EXPECTED_SERVICES_CSV,
)

MARKETPLACE_EXPECTED_INGRESS_OBJECTS_CSV: Final[str] = os.getenv(
    "MARKETPLACE_EXPECTED_INGRESS_OBJECTS",
    "imagegen,neumpapi,neumpmcp,neumpui",
)

MARKETPLACE_RESTART_WARN_THRESHOLD: Final[int] = int(os.getenv("MARKETPLACE_RESTART_WARN_THRESHOLD", "5"))
MARKETPLACE_PENDING_TOO_LONG_SECONDS: Final[int] = int(os.getenv("MARKETPLACE_PENDING_TOO_LONG_SECONDS", "900"))
MARKETPLACE_WARNING_EVENTS_LIMIT: Final[int] = int(os.getenv("MARKETPLACE_WARNING_EVENTS_LIMIT", "25"))

COMPONENT_NAME: Final[str] = "marketplace"

CRITICAL_WAITING_REASONS: Final[set[str]] = {
    "CrashLoopBackOff",
    "ImagePullBackOff",
    "ErrImagePull",
    "CreateContainerConfigError",
}

CRITICAL_EVENT_REASON_HINTS: Final[set[str]] = {
    "BackOff",
    "Failed",
    "FailedMount",
    "FailedCreate",
    "FailedScheduling",
    "ErrImagePull",
    "ImagePullBackOff",
    "OOMKilled",
}

CRITICAL_EVENT_MESSAGE_HINTS: Final[set[str]] = {
    "crashloopbackoff",
    "imagepullbackoff",
    "errimagepull",
    "oomkilled",
    "createcontainerconfigerror",
}

NON_BLOCKING_WHEN_HEALTHY_REASONS: Final[set[str]] = {
    "FailedToRetrieveImagePullSecret",
}

_k8sChecks = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{MARKETPLACE_NAMESPACE}.svc",
)
logger = _k8sChecks.logger
results = _k8sChecks.results


def _split_csv(value: str) -> list[str]:
    return [item.strip() for item in value.split(",") if item.strip()] if value else []


def _parse_k8s_time(value: str | None) -> datetime | None:
    if not value:
        return None
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None


def _run_kubectl_json(*args: str) -> tuple[dict, str | None]:
    result = _k8sChecks.k8s.kubectl(*args, timeout=_k8sChecks.timeout_seconds, check=False)
    if result.returncode != 0:
        return {}, (result.stderr or result.stdout or "kubectl command failed").strip()
    try:
        return json.loads(result.stdout or "{}"), None
    except json.JSONDecodeError as exc:
        return {}, f"JSONDecodeError: {exc}"


def _check_deployments() -> None:
    function_name = "Deployment Check"
    expected = _split_csv(MARKETPLACE_EXPECTED_DEPLOYMENTS_CSV)

    data, err = _run_kubectl_json("get", "deployments", "-n", MARKETPLACE_NAMESPACE, "-o", "json")
    if err:
        results.add_failed(function_name, err)
        return

    items = data.get("items", [])
    by_name = {item.get("metadata", {}).get("name", ""): item for item in items}

    missing = [name for name in expected if name not in by_name]
    if missing:
        results.add_failed(function_name, f"missing deployments: {', '.join(missing)}")
        return

    issues: list[str] = []
    zero_replica_warns: list[str] = []

    for name in expected:
        item = by_name[name]
        spec_replicas = int(item.get("spec", {}).get("replicas", 0) or 0)
        status = item.get("status", {})
        ready = int(status.get("readyReplicas", 0) or 0)
        available = int(status.get("availableReplicas", 0) or 0)

        if spec_replicas == 0:
            zero_replica_warns.append(name)
            continue

        if ready < spec_replicas or available < spec_replicas:
            issues.append(f"{name}: ready={ready}, available={available}, desired={spec_replicas}")

    if zero_replica_warns:
        results.add_warned("Deployment Replica Warning", f"0 desired replicas: {', '.join(zero_replica_warns)}")

    if issues:
        results.add_failed(function_name, "; ".join(issues[:8]) + ("; ..." if len(issues) > 8 else ""))
        return

    results.add_passed(function_name, f"all expected deployments present and available ({len(expected)})")


def _check_services() -> None:
    function_name = "Service Check"
    expected = _split_csv(MARKETPLACE_EXPECTED_SERVICES_CSV)

    data, err = _run_kubectl_json("get", "services", "-n", MARKETPLACE_NAMESPACE, "-o", "json")
    if err:
        results.add_failed(function_name, err)
        return

    service_names = {item.get("metadata", {}).get("name", "") for item in data.get("items", [])}
    missing = [name for name in expected if name not in service_names]

    if missing:
        results.add_failed(function_name, f"missing services: {', '.join(missing)}")
        return

    results.add_passed(function_name, f"all expected services exist ({len(expected)})")


def _check_endpoints() -> None:
    function_name = "Endpoints Check"
    expected = _split_csv(MARKETPLACE_EXPECTED_ENDPOINT_SERVICES_CSV)

    ep_data, ep_err = _run_kubectl_json("get", "endpoints", "-n", MARKETPLACE_NAMESPACE, "-o", "json")
    if ep_err:
        results.add_failed(function_name, ep_err)
        return

    svc_data, svc_err = _run_kubectl_json("get", "services", "-n", MARKETPLACE_NAMESPACE, "-o", "json")
    if svc_err:
        results.add_failed(function_name, svc_err)
        return

    ep_by_name = {item.get("metadata", {}).get("name", ""): item for item in ep_data.get("items", [])}
    svc_by_name = {item.get("metadata", {}).get("name", ""): item for item in svc_data.get("items", [])}

    missing_or_empty: list[str] = []
    external_name_warn: list[str] = []

    for service_name in expected:
        service_item = svc_by_name.get(service_name, {})
        service_type = str(service_item.get("spec", {}).get("type", ""))

        if service_type == "ExternalName":
            external_name_warn.append(service_name)
            continue

        endpoint_item = ep_by_name.get(service_name)
        if not endpoint_item:
            missing_or_empty.append(f"{service_name}: endpoint object missing")
            continue

        subsets = endpoint_item.get("subsets", []) or []
        address_count = 0
        for subset in subsets:
            address_count += len(subset.get("addresses", []) or [])

        if address_count <= 0:
            missing_or_empty.append(f"{service_name}: no endpoint addresses")

    if external_name_warn:
        results.add_warned("Endpoints ExternalName Warning", f"skipped endpoint population check for ExternalName services: {', '.join(external_name_warn)}")

    if missing_or_empty:
        results.add_failed(function_name, "; ".join(missing_or_empty[:10]) + ("; ..." if len(missing_or_empty) > 10 else ""))
        return

    results.add_passed(function_name, f"all expected service endpoints populated ({len(expected)})")


def _check_ingress_objects() -> None:
    function_name = "Ingress Objects Check"
    expected = _split_csv(MARKETPLACE_EXPECTED_INGRESS_OBJECTS_CSV)

    data, err = _run_kubectl_json("get", "ingress", "-n", MARKETPLACE_NAMESPACE, "-o", "json")
    if err:
        results.add_failed(function_name, err)
        return

    names = {item.get("metadata", {}).get("name", "") for item in data.get("items", [])}

    if not names:
        results.add_failed(function_name, "no ingress objects found")
        return

    missing = [name for name in expected if name not in names]
    if missing:
        results.add_failed(function_name, f"missing ingress objects: {', '.join(missing)}")
        return

    results.add_passed(function_name, f"all expected ingress objects exist ({len(expected)})")


def _check_pod_critical_states() -> None:
    function_name = "Critical Pod States Check"

    data, err = _run_kubectl_json("get", "pods", "-n", MARKETPLACE_NAMESPACE, "-o", "json")
    if err:
        results.add_failed(function_name, err)
        return

    items = data.get("items", [])
    if not items:
        results.add_failed(function_name, "no pods found in marketplace namespace")
        return

    now = datetime.now(timezone.utc)
    critical_issues: list[str] = []

    for pod in items:
        pod_name = pod.get("metadata", {}).get("name", "unknown")
        phase = str(pod.get("status", {}).get("phase", "Unknown"))

        if phase == "Failed":
            critical_issues.append(f"{pod_name}: phase=Failed")

        if phase == "Pending":
            created_at = _parse_k8s_time(pod.get("metadata", {}).get("creationTimestamp"))
            if created_at is not None:
                pending_seconds = int((now - created_at).total_seconds())
                if pending_seconds >= MARKETPLACE_PENDING_TOO_LONG_SECONDS:
                    critical_issues.append(
                        f"{pod_name}: Pending for {pending_seconds}s (threshold={MARKETPLACE_PENDING_TOO_LONG_SECONDS}s)"
                    )

        status = pod.get("status", {})
        all_container_statuses = (status.get("initContainerStatuses", []) or []) + (status.get("containerStatuses", []) or [])

        for cs in all_container_statuses:
            container_name = cs.get("name", "?")
            waiting_reason = str(cs.get("state", {}).get("waiting", {}).get("reason", ""))
            terminated_reason = str(cs.get("state", {}).get("terminated", {}).get("reason", ""))

            if waiting_reason in CRITICAL_WAITING_REASONS:
                critical_issues.append(f"{pod_name}/{container_name}: waiting={waiting_reason}")

            # Active OOMKilled in current state is critical.
            # Historical OOMKilled in lastState can be stale and non-blocking,
            # so it is intentionally NOT treated as a hard failure here.
            if terminated_reason == "OOMKilled":
                critical_issues.append(f"{pod_name}/{container_name}: OOMKilled")

    if critical_issues:
        results.add_failed(
            function_name,
            "; ".join(critical_issues[:12]) + ("; ..." if len(critical_issues) > 12 else ""),
        )
        return

    results.add_passed(function_name, "no critical pod states detected")


def _check_warning_events() -> None:
    function_name = "Warning Events Check"

    data, err = _run_kubectl_json(
        "get", "events", "-n", MARKETPLACE_NAMESPACE,
        "--field-selector", "type=Warning",
        "-o", "json",
    )
    if err:
        results.add_warned(function_name, f"could not query warning events: {err}")
        return

    items = data.get("items", [])
    if not items:
        results.add_passed(function_name, "no warning events found")
        return

    pods_data, pods_err = _run_kubectl_json("get", "pods", "-n", MARKETPLACE_NAMESPACE, "-o", "json")
    pod_health: dict[str, bool] = {}
    if not pods_err:
        for pod in pods_data.get("items", []):
            pod_name = str(pod.get("metadata", {}).get("name", ""))
            phase = str(pod.get("status", {}).get("phase", "Unknown"))
            container_statuses = pod.get("status", {}).get("containerStatuses", []) or []
            all_ready = bool(container_statuses) and all(bool(cs.get("ready", False)) for cs in container_statuses)
            pod_health[pod_name] = phase == "Running" and all_ready

    dep_data, dep_err = _run_kubectl_json("get", "deployments", "-n", MARKETPLACE_NAMESPACE, "-o", "json")
    deployment_health: dict[str, bool] = {}
    if not dep_err:
        for dep in dep_data.get("items", []):
            dep_name = str(dep.get("metadata", {}).get("name", ""))
            desired = int(dep.get("spec", {}).get("replicas", 0) or 0)
            ready = int(dep.get("status", {}).get("readyReplicas", 0) or 0)
            deployment_health[dep_name] = desired == 0 or ready >= desired

    sorted_items = sorted(
        items,
        key=lambda item: item.get("lastTimestamp") or item.get("eventTime") or item.get("metadata", {}).get("creationTimestamp") or "",
        reverse=True,
    )
    recent = sorted_items[:MARKETPLACE_WARNING_EVENTS_LIMIT]

    critical_events: list[str] = []
    warning_events: list[str] = []

    for event in recent:
        reason = str(event.get("reason", ""))
        message = str(event.get("message", "")).strip().replace("\n", " ")
        involved = event.get("involvedObject", {})
        obj_name = involved.get("name", "unknown")
        obj_kind = involved.get("kind", "Object")

        compact = f"{obj_kind}/{obj_name}: {reason} - {message[:180]}"

        message_lower = message.lower()
        looks_critical = (
            reason in CRITICAL_EVENT_REASON_HINTS
            or any(token in message_lower for token in CRITICAL_EVENT_MESSAGE_HINTS)
        )

        correlated_unhealthy_runtime = False

        if obj_kind == "Pod":
            is_pod_healthy = pod_health.get(obj_name)
            correlated_unhealthy_runtime = is_pod_healthy is False

        elif obj_kind == "Deployment":
            is_dep_healthy = deployment_health.get(obj_name)
            correlated_unhealthy_runtime = is_dep_healthy is False

        elif obj_kind == "ReplicaSet":
            if "-" in obj_name:
                possible_deployment = obj_name.rsplit("-", 1)[0]
                is_dep_healthy = deployment_health.get(possible_deployment)
                correlated_unhealthy_runtime = is_dep_healthy is False

        if reason in NON_BLOCKING_WHEN_HEALTHY_REASONS and not correlated_unhealthy_runtime:
            warning_events.append(compact)
            continue

        if looks_critical and correlated_unhealthy_runtime:
            critical_events.append(compact)
        else:
            warning_events.append(compact)

    if critical_events:
        results.add_failed(
            "Critical Warning Events",
            "; ".join(critical_events[:6]) + ("; ..." if len(critical_events) > 6 else ""),
        )

    if warning_events:
        results.add_warned(
            function_name,
            f"warning events detected ({len(warning_events)} of {len(items)} reviewed): "
            + "; ".join(warning_events[:6])
            + ("; ..." if len(warning_events) > 6 else ""),
        )
    elif not critical_events:
        results.add_passed(function_name, f"warning events reviewed ({len(items)}); no non-critical warnings")


def _derive_exit_code() -> int:
    payload = results.to_dict()
    checks = payload.get("checks", [])
    statuses = [str(check.get("status", "")) for check in checks if isinstance(check, dict)]

    if any(status == "FAILED" for status in statuses):
        return 2
    if any(status == "WARNED" for status in statuses):
        return 1
    return 0


def marketplace_k8s_prerequisites_main() -> None:
    _k8sChecks.context_info()

    required_env: dict[str, str] = {
        "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
        "REGION_NAME": REGION_NAME,
        "MARKETPLACE_NAMESPACE": MARKETPLACE_NAMESPACE,
    }

    if not _k8sChecks.check_required_env_vars(required_env):
        results.print_results()
        return

    if not _k8sChecks.check_namespace_exists(MARKETPLACE_NAMESPACE):
        results.print_results()
        return

    _check_deployments()
    _check_services()
    _check_endpoints()
    _check_ingress_objects()

    _k8sChecks.check_pod_health(
        MARKETPLACE_NAMESPACE,
        restart_warn_threshold=MARKETPLACE_RESTART_WARN_THRESHOLD,
    )

    _check_pod_critical_states()
    _check_warning_events()

    results.print_results()


if __name__ == "__main__":
    try:
        marketplace_k8s_prerequisites_main()
        exit_code = _derive_exit_code()
        if exit_code == 1:
            logger.info("| Overall sanity check for component '%s': PASSED WITH WARNINGS", COMPONENT_NAME.upper())
        logger.info("'%s' k8s prerequisite script completed with return code %d.", COMPONENT_NAME.upper(), exit_code)
        sys.exit(exit_code)
    except (OSError, ValueError, RuntimeError) as exc:
        logger.error("Unhandled error in Marketplace k8s prerequisites: %s: %s", type(exc).__name__, exc)
        logger.debug("Traceback details:", exc_info=True)
        sys.exit(2)
