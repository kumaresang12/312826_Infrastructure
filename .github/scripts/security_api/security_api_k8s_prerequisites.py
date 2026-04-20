"""Kubernetes technical prerequisites check for security-api.

This is the security-api-specific entrypoint that reuses the shared generic
Kubernetes prerequisite helper for common service checks.
"""

# ---------------------------------------------------------------------------
# sys.path setup - must happen before importing local packages (utilities.*)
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


ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

SECURITY_API_NAMESPACE: Final[str] = os.getenv("SECURITY_API_NAMESPACE", "security-api")
SECURITY_API_SERVICE_NAME: Final[str] = os.getenv("SECURITY_API_SERVICE_NAME", "security-api")
SECURITY_API_SERVICE_PORT: Final[str] = os.getenv("SECURITY_API_SERVICE_PORT", "8003")

COMPONENT_NAME: Final[str] = "security-api"

_k8sChecks = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{SECURITY_API_SERVICE_NAME}.{SECURITY_API_NAMESPACE}.svc:{SECURITY_API_SERVICE_PORT}",
)
logger = _k8sChecks.logger
results = _k8sChecks.results


def security_api_k8s_prerequisites_main() -> None:
    """Main function for the security-api Kubernetes prerequisites check."""
    _k8sChecks.context_info()

    _k8sChecks.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "SECURITY_API_NAMESPACE": SECURITY_API_NAMESPACE,
            "SECURITY_API_SERVICE_NAME": SECURITY_API_SERVICE_NAME,
            "SECURITY_API_SERVICE_PORT": SECURITY_API_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=SECURITY_API_NAMESPACE,
            service_name=SECURITY_API_SERVICE_NAME,
            service_port=SECURITY_API_SERVICE_PORT,
        ),
    )

    results.print_results()


if __name__ == "__main__":
    sys.exit(_k8sChecks.execute(security_api_k8s_prerequisites_main))
