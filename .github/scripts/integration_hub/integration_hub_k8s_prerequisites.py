"""Kubernetes technical prerequisites check for integration-hub.

This is the integration-hub-specific entrypoint that reuses the shared generic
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

INTEGRATION_HUB_NAMESPACE: Final[str] = os.getenv("INTEGRATION_HUB_NAMESPACE", "integration-hub")
INTEGRATION_HUB_SERVICE_NAME: Final[str] = os.getenv("INTEGRATION_HUB_SERVICE_NAME", "integration-hub")
INTEGRATION_HUB_SERVICE_PORT: Final[str] = os.getenv("INTEGRATION_HUB_SERVICE_PORT", "8000")

COMPONENT_NAME: Final[str] = "integration-hub"

_k8s_checks = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{INTEGRATION_HUB_SERVICE_NAME}.{INTEGRATION_HUB_NAMESPACE}.svc:{INTEGRATION_HUB_SERVICE_PORT}",
)
logger = _k8s_checks.logger
results = _k8s_checks.results


def integration_hub_k8s_prerequisites_main() -> None:
    """Main function for the Integration Hub Kubernetes prerequisites check."""
    _k8s_checks.context_info()

    _k8s_checks.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "INTEGRATION_HUB_NAMESPACE": INTEGRATION_HUB_NAMESPACE,
            "INTEGRATION_HUB_SERVICE_NAME": INTEGRATION_HUB_SERVICE_NAME,
            "INTEGRATION_HUB_SERVICE_PORT": INTEGRATION_HUB_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=INTEGRATION_HUB_NAMESPACE,
            service_name=INTEGRATION_HUB_SERVICE_NAME,
            service_port=INTEGRATION_HUB_SERVICE_PORT,
        ),
    )

    results.print_results()


if __name__ == "__main__":
    sys.exit(_k8s_checks.execute(integration_hub_k8s_prerequisites_main))
