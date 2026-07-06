"""Kubernetes technical prerequisites check for Temporal.

This is the Temporal-specific entrypoint that reuses the shared generic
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

TEMPORAL_NAMESPACE: Final[str] = os.getenv("TEMPORAL_NAMESPACE", "temporal")
TEMPORAL_SERVICE_NAME: Final[str] = os.getenv("TEMPORAL_SERVICE_NAME", "temporal-frontend")
TEMPORAL_SERVICE_PORT: Final[str] = os.getenv("TEMPORAL_SERVICE_PORT", "7243")

COMPONENT_NAME: Final[str] = "temporal"

_prereq = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{TEMPORAL_SERVICE_NAME}.{TEMPORAL_NAMESPACE}.svc:{TEMPORAL_SERVICE_PORT}",
    full_log_pattern="%s_k8s_prerequisites",
)


def temporal_k8s_prerequisites_main() -> None:
    """Main function for the Temporal Kubernetes prerequisites check."""
    _prereq.context_info()

    _prereq.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "TEMPORAL_NAMESPACE": TEMPORAL_NAMESPACE,
            "TEMPORAL_SERVICE_NAME": TEMPORAL_SERVICE_NAME,
            "TEMPORAL_SERVICE_PORT": TEMPORAL_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=TEMPORAL_NAMESPACE,
            service_name=TEMPORAL_SERVICE_NAME,
            service_port=TEMPORAL_SERVICE_PORT,
        ),
    )

    _prereq.results.print_results()


if __name__ == "__main__":
    sys.exit(_prereq.execute(temporal_k8s_prerequisites_main))