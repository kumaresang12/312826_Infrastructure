"""Kubernetes technical prerequisites check for Keycloak.

This is the Keycloak-specific entrypoint that reuses the shared generic
Kubernetes prerequisite helper for common service checks.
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

ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "")
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "")

KEYCLOAK_NAMESPACE: Final[str] = os.getenv("KEYCLOAK_NAMESPACE", "keycloak")
KEYCLOAK_SERVICE_NAME: Final[str] = os.getenv("KEYCLOAK_SERVICE_NAME", "keycloak")
KEYCLOAK_SERVICE_PORT: Final[str] = os.getenv("KEYCLOAK_SERVICE_PORT", "8080")

COMPONENT_NAME: Final[str] = "keycloak"

_prereq = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{KEYCLOAK_SERVICE_NAME}.{KEYCLOAK_NAMESPACE}.svc:{KEYCLOAK_SERVICE_PORT}",
    full_log_pattern="%s_k8s_prerequisites",
)


def keycloak_k8s_prerequisites_main() -> None:
    """Main function for the Keycloak Kubernetes prerequisites check."""
    _prereq.context_info()

    _prereq.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "KEYCLOAK_NAMESPACE": KEYCLOAK_NAMESPACE,
            "KEYCLOAK_SERVICE_NAME": KEYCLOAK_SERVICE_NAME,
            "KEYCLOAK_SERVICE_PORT": KEYCLOAK_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=KEYCLOAK_NAMESPACE,
            service_name=KEYCLOAK_SERVICE_NAME,
            service_port=KEYCLOAK_SERVICE_PORT,
        ),
    )

    _prereq.results.print_results()


if __name__ == "__main__":
    sys.exit(_prereq.execute(keycloak_k8s_prerequisites_main))