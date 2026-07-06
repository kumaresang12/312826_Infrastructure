"""Kubernetes technical prerequisites check for OPA.

This is the OPA-specific entrypoint that reuses the shared generic Kubernetes
prerequisite helper for common service checks.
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

OPA_NAMESPACE: Final[str] = os.getenv("OPA_NAMESPACE", "opa")
OPA_SERVICE_NAME: Final[str] = os.getenv("OPA_SERVICE_NAME", "opa")
OPA_SERVICE_PORT: Final[str] = os.getenv("OPA_SERVICE_PORT", "8181")

COMPONENT_NAME: Final[str] = "opa"

_k8sChecks = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{OPA_SERVICE_NAME}.{OPA_NAMESPACE}.svc:{OPA_SERVICE_PORT}",
)
logger = _k8sChecks.logger
results = _k8sChecks.results


def opa_k8s_prerequisites_main() -> None:
    """Main function for the OPA Kubernetes prerequisites check."""
    _k8sChecks.context_info()

    _k8sChecks.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "OPA_NAMESPACE": OPA_NAMESPACE,
            "OPA_SERVICE_NAME": OPA_SERVICE_NAME,
            "OPA_SERVICE_PORT": OPA_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=OPA_NAMESPACE,
            service_name=OPA_SERVICE_NAME,
            service_port=OPA_SERVICE_PORT,
        ),
    )

    results.print_results()


if __name__ == "__main__":
    sys.exit(_k8sChecks.execute(opa_k8s_prerequisites_main))