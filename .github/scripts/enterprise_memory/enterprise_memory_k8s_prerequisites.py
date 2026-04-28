"""Kubernetes component validation for enterprise-memory.

This is the enterprise-memory-specific entrypoint that reuses the shared
Kubernetes prerequisite helper for common and extended service checks.

Validates:
  - Namespace exists
  - Service exists
  - Expected service port (configurable; reports available ports when unset)
  - Service endpoints are populated (pods backing the service)
  - Deployment exists and replicas are ready
  - Pods are Running and Ready; high restart counts reported as WARN
  - Ingress resources (optional, validated if expected host/path configured)
  - ConfigMaps exist (optional, only key names listed — values never printed)
  - Secrets exist by name (optional; values never decoded or printed)
  - Recent pod logs collected when pods are unhealthy (optional, sensitive
    values masked)

All operations are **read-only** — no kubectl apply/delete/patch/edit.

Note: This checks Kubernetes-level resources only. The public API sanity check
(GET /) is handled separately by enterprise_memory_sanity.py.
"""

# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position

# Local imports
from utilities.k8s_prerequisite_checks import (  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
    KubernetesPrerequisiteChecks,
    ServiceCheckConfig,
)
from utilities.utility import parse_bool_env     # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# ---------------------------------------------------------------------------
# Configuration — all values are overridable via environment variables
# ---------------------------------------------------------------------------
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

# Core service identifiers
ENTERPRISE_MEMORY_NAMESPACE: Final[str] = os.getenv("ENTERPRISE_MEMORY_NAMESPACE", "enterprise-memory")
ENTERPRISE_MEMORY_SERVICE_NAME: Final[str] = os.getenv("ENTERPRISE_MEMORY_SERVICE_NAME", "enterprise-memory-app")

# Expected service port — None when env var is unset (reports available ports)
_SERVICE_PORT_RAW: Final[str | None] = os.getenv("ENTERPRISE_MEMORY_SERVICE_PORT")
ENTERPRISE_MEMORY_SERVICE_PORT: Final[str | None] = _SERVICE_PORT_RAW

# Deployment name defaults to the service name when not explicitly configured
ENTERPRISE_MEMORY_DEPLOYMENT_NAME: Final[str] = os.getenv(
    "ENTERPRISE_MEMORY_DEPLOYMENT_NAME", ENTERPRISE_MEMORY_SERVICE_NAME
)

# Ingress validation (optional — no failure when unset)
ENTERPRISE_MEMORY_EXPECTED_INGRESS_HOST: Final[str] = os.getenv("ENTERPRISE_MEMORY_EXPECTED_INGRESS_HOST", "")
ENTERPRISE_MEMORY_EXPECTED_INGRESS_PATH: Final[str] = os.getenv("ENTERPRISE_MEMORY_EXPECTED_INGRESS_PATH", "")

# ConfigMaps — comma-separated list (optional)
ENTERPRISE_MEMORY_EXPECTED_CONFIGMAPS: Final[str] = os.getenv("ENTERPRISE_MEMORY_EXPECTED_CONFIGMAPS", "")

# Secrets — comma-separated list; values are never decoded or printed (optional)
ENTERPRISE_MEMORY_EXPECTED_SECRETS: Final[str] = os.getenv("ENTERPRISE_MEMORY_EXPECTED_SECRETS", "")

# Pod health
ENTERPRISE_MEMORY_RESTART_WARN_THRESHOLD: Final[int] = int(
    os.getenv("ENTERPRISE_MEMORY_RESTART_WARN_THRESHOLD", "5")
)

# Log collection — disabled by default; enable with ENTERPRISE_MEMORY_COLLECT_LOGS=true
ENTERPRISE_MEMORY_COLLECT_LOGS: Final[bool] = parse_bool_env("ENTERPRISE_MEMORY_COLLECT_LOGS", default=False)
ENTERPRISE_MEMORY_LOG_TAIL_LINES: Final[int] = int(os.getenv("ENTERPRISE_MEMORY_LOG_TAIL_LINES", "50"))

COMPONENT_NAME: Final[str] = "enterprise-memory"

_k8sChecks = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{ENTERPRISE_MEMORY_SERVICE_NAME}.{ENTERPRISE_MEMORY_NAMESPACE}.svc"
    f":{ENTERPRISE_MEMORY_SERVICE_PORT or 'auto'}",
)
logger = _k8sChecks.logger
results = _k8sChecks.results


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _split_csv(value: str) -> list[str]:
    """Split a comma-separated string, stripping whitespace and empties."""
    return [item.strip() for item in value.split(",") if item.strip()] if value else []


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def enterprise_memory_k8s_prerequisites_main() -> None:
    """Run the full Kubernetes component validation for enterprise-memory."""
    _k8sChecks.context_info()

    # 1. Required environment variables
    required_env: dict[str, str] = {
        "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
        "REGION_NAME": REGION_NAME,
        "ENTERPRISE_MEMORY_NAMESPACE": ENTERPRISE_MEMORY_NAMESPACE,
        "ENTERPRISE_MEMORY_SERVICE_NAME": ENTERPRISE_MEMORY_SERVICE_NAME,
    }
    if ENTERPRISE_MEMORY_SERVICE_PORT:
        required_env["ENTERPRISE_MEMORY_SERVICE_PORT"] = ENTERPRISE_MEMORY_SERVICE_PORT

    if not _k8sChecks.check_required_env_vars(required_env):
        results.print_results()
        return

    # 2. Namespace
    if not _k8sChecks.check_namespace_exists(ENTERPRISE_MEMORY_NAMESPACE):
        results.print_results()
        return

    # 3. Service
    _k8sChecks.check_service_exists(ENTERPRISE_MEMORY_NAMESPACE, ENTERPRISE_MEMORY_SERVICE_NAME)

    # 4. Service port (flexible — lists available ports when env var is unset)
    _k8sChecks.check_service_port(
        ENTERPRISE_MEMORY_NAMESPACE,
        ENTERPRISE_MEMORY_SERVICE_NAME,
        ENTERPRISE_MEMORY_SERVICE_PORT,
    )

    # 5. Endpoints
    _k8sChecks.check_service_endpoints(ENTERPRISE_MEMORY_NAMESPACE, ENTERPRISE_MEMORY_SERVICE_NAME)

    # 6. Deployment
    _k8sChecks.check_deployment(ENTERPRISE_MEMORY_NAMESPACE, ENTERPRISE_MEMORY_DEPLOYMENT_NAME)

    # 7. Pod health (uses service selector to find the right pods)
    selector = _k8sChecks.get_service_selector(
        ENTERPRISE_MEMORY_NAMESPACE, ENTERPRISE_MEMORY_SERVICE_NAME,
    )
    pods_ok = _k8sChecks.check_pod_health(
        ENTERPRISE_MEMORY_NAMESPACE,
        label_selector=selector,
        restart_warn_threshold=ENTERPRISE_MEMORY_RESTART_WARN_THRESHOLD,
    )

    # 8. Ingress (optional — never hard-fails)
    _k8sChecks.check_ingress(
        ENTERPRISE_MEMORY_NAMESPACE,
        expected_host=ENTERPRISE_MEMORY_EXPECTED_INGRESS_HOST or None,
        expected_path=ENTERPRISE_MEMORY_EXPECTED_INGRESS_PATH or None,
    )

    # 9. ConfigMaps (optional)
    for cm_name in _split_csv(ENTERPRISE_MEMORY_EXPECTED_CONFIGMAPS):
        _k8sChecks.check_configmap(ENTERPRISE_MEMORY_NAMESPACE, cm_name)

    # 10. Secrets (optional — values never decoded or printed)
    secret_list = _split_csv(ENTERPRISE_MEMORY_EXPECTED_SECRETS)
    if secret_list:
        _k8sChecks.check_secrets_exist(ENTERPRISE_MEMORY_NAMESPACE, secret_list)

    # 11. Recent logs (only when pods are unhealthy and collection is enabled)
    if not pods_ok and ENTERPRISE_MEMORY_COLLECT_LOGS:
        _k8sChecks.collect_recent_logs(
            ENTERPRISE_MEMORY_NAMESPACE,
            label_selector=selector,
            tail_lines=ENTERPRISE_MEMORY_LOG_TAIL_LINES,
        )

    results.print_results()


if __name__ == "__main__":
    sys.exit(_k8sChecks.execute(enterprise_memory_k8s_prerequisites_main))
