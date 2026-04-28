"""Kubernetes component validation for tools-api.

This is the tools-api-specific entrypoint that reuses the shared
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
(GET /health) is handled separately by tools_api_sanity.py.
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
)
from utilities.utility import parse_bool_env     # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# ---------------------------------------------------------------------------
# Configuration — all values are overridable via environment variables
# ---------------------------------------------------------------------------
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

# Core service identifiers
TOOLS_API_NAMESPACE: Final[str] = os.getenv("TOOLS_API_NAMESPACE", "tools")
TOOLS_API_SERVICE_NAME: Final[str] = os.getenv("TOOLS_API_SERVICE_NAME", "tools-api")

# Expected service port — None when env var is unset (reports available ports)
_SERVICE_PORT_RAW: Final[str | None] = os.getenv("TOOLS_API_SERVICE_PORT")
TOOLS_API_SERVICE_PORT: Final[str | None] = _SERVICE_PORT_RAW

# Deployment name defaults to the service name when not explicitly configured
TOOLS_API_DEPLOYMENT_NAME: Final[str] = os.getenv(
    "TOOLS_API_DEPLOYMENT_NAME", TOOLS_API_SERVICE_NAME
)

# Ingress validation (optional — no failure when unset)
TOOLS_API_EXPECTED_INGRESS_HOST: Final[str] = os.getenv("TOOLS_API_EXPECTED_INGRESS_HOST", "")
TOOLS_API_EXPECTED_INGRESS_PATH: Final[str] = os.getenv("TOOLS_API_EXPECTED_INGRESS_PATH", "")

# ConfigMaps — comma-separated list (optional)
TOOLS_API_EXPECTED_CONFIGMAPS: Final[str] = os.getenv("TOOLS_API_EXPECTED_CONFIGMAPS", "")

# Secrets — comma-separated list; values are never decoded or printed (optional)
TOOLS_API_EXPECTED_SECRETS: Final[str] = os.getenv("TOOLS_API_EXPECTED_SECRETS", "")

# Pod health
TOOLS_API_RESTART_WARN_THRESHOLD: Final[int] = int(
    os.getenv("TOOLS_API_RESTART_WARN_THRESHOLD", "5")
)

# Log collection — disabled by default; enable with TOOLS_API_COLLECT_LOGS=true
TOOLS_API_COLLECT_LOGS: Final[bool] = parse_bool_env("TOOLS_API_COLLECT_LOGS", default=False)
TOOLS_API_LOG_TAIL_LINES: Final[int] = int(os.getenv("TOOLS_API_LOG_TAIL_LINES", "50"))

COMPONENT_NAME: Final[str] = "tools-api"

_k8sChecks = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{TOOLS_API_SERVICE_NAME}.{TOOLS_API_NAMESPACE}.svc"
    f":{TOOLS_API_SERVICE_PORT or 'auto'}",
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

def tools_api_k8s_prerequisites_main() -> None:
    """Run the full Kubernetes component validation for tools-api."""
    _k8sChecks.context_info()

    # 1. Required environment variables
    required_env: dict[str, str] = {
        "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
        "REGION_NAME": REGION_NAME,
        "TOOLS_API_NAMESPACE": TOOLS_API_NAMESPACE,
        "TOOLS_API_SERVICE_NAME": TOOLS_API_SERVICE_NAME,
    }
    if TOOLS_API_SERVICE_PORT:
        required_env["TOOLS_API_SERVICE_PORT"] = TOOLS_API_SERVICE_PORT

    if not _k8sChecks.check_required_env_vars(required_env):
        results.print_results()
        return

    # 2. Namespace
    if not _k8sChecks.check_namespace_exists(TOOLS_API_NAMESPACE):
        results.print_results()
        return

    # 3. Service
    _k8sChecks.check_service_exists(TOOLS_API_NAMESPACE, TOOLS_API_SERVICE_NAME)

    # 4. Service port (flexible — lists available ports when env var is unset)
    _k8sChecks.check_service_port(
        TOOLS_API_NAMESPACE,
        TOOLS_API_SERVICE_NAME,
        TOOLS_API_SERVICE_PORT,
    )

    # 5. Endpoints
    _k8sChecks.check_service_endpoints(TOOLS_API_NAMESPACE, TOOLS_API_SERVICE_NAME)

    # 6. Deployment
    _k8sChecks.check_deployment(TOOLS_API_NAMESPACE, TOOLS_API_DEPLOYMENT_NAME)

    # 7. Pod health (uses service selector to find the right pods)
    selector = _k8sChecks.get_service_selector(
        TOOLS_API_NAMESPACE, TOOLS_API_SERVICE_NAME,
    )
    pods_ok = _k8sChecks.check_pod_health(
        TOOLS_API_NAMESPACE,
        label_selector=selector,
        restart_warn_threshold=TOOLS_API_RESTART_WARN_THRESHOLD,
    )

    # 8. Ingress (optional — never hard-fails)
    _k8sChecks.check_ingress(
        TOOLS_API_NAMESPACE,
        expected_host=TOOLS_API_EXPECTED_INGRESS_HOST or None,
        expected_path=TOOLS_API_EXPECTED_INGRESS_PATH or None,
    )

    # 9. ConfigMaps (optional)
    for cm_name in _split_csv(TOOLS_API_EXPECTED_CONFIGMAPS):
        _k8sChecks.check_configmap(TOOLS_API_NAMESPACE, cm_name)

    # 10. Secrets (optional — values never decoded or printed)
    secret_list = _split_csv(TOOLS_API_EXPECTED_SECRETS)
    if secret_list:
        _k8sChecks.check_secrets_exist(TOOLS_API_NAMESPACE, secret_list)

    # 11. Recent logs (only when pods are unhealthy and collection is enabled)
    if not pods_ok and TOOLS_API_COLLECT_LOGS:
        _k8sChecks.collect_recent_logs(
            TOOLS_API_NAMESPACE,
            label_selector=selector,
            tail_lines=TOOLS_API_LOG_TAIL_LINES,
        )

    results.print_results()


if __name__ == "__main__":
    sys.exit(_k8sChecks.execute(tools_api_k8s_prerequisites_main))
