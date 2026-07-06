"""Kubernetes technical prerequisites check for Dynatrace.

This is the Dynatrace-specific entrypoint that reuses the shared generic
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

DYNATRACE_NAMESPACE: Final[str] = os.getenv("DYNATRACE_NAMESPACE", "dynatrace")
_DEFAULT_DYNATRACE_SERVICE_NAME: Final[str] = (
    f"{ENVIRONMENT_NAME}-riai-eks-activegate" if ENVIRONMENT_NAME else "dynatrace-activegate"
)
DYNATRACE_SERVICE_NAME: Final[str] = os.getenv("DYNATRACE_SERVICE_NAME", _DEFAULT_DYNATRACE_SERVICE_NAME)
DYNATRACE_SERVICE_PORT: Final[str] = os.getenv("DYNATRACE_SERVICE_PORT", "443")
DYNATRACE_WEBHOOK_SERVICE_NAME: Final[str] = os.getenv("DYNATRACE_WEBHOOK_SERVICE_NAME", "dynatrace-webhook")
DYNATRACE_WEBHOOK_SERVICE_PORT: Final[str] = os.getenv("DYNATRACE_WEBHOOK_SERVICE_PORT", "443")

COMPONENT_NAME: Final[str] = "dynatrace"

_k8sChecks = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{DYNATRACE_SERVICE_NAME}.{DYNATRACE_NAMESPACE}.svc:{DYNATRACE_SERVICE_PORT}",
)
logger = _k8sChecks.logger
results = _k8sChecks.results


def dynatrace_k8s_prerequisites_main() -> None:
    """Main function for the Dynatrace Kubernetes prerequisites check.

    Validates both Dynatrace services required by the workflow:
    1) ActiveGate service
    2) Webhook service
    """
    _k8sChecks.context_info()

    _k8sChecks.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "DYNATRACE_NAMESPACE": DYNATRACE_NAMESPACE,
            "DYNATRACE_SERVICE_NAME": DYNATRACE_SERVICE_NAME,
            "DYNATRACE_SERVICE_PORT": DYNATRACE_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=DYNATRACE_NAMESPACE,
            service_name=DYNATRACE_SERVICE_NAME,
            service_port=DYNATRACE_SERVICE_PORT,
        ),
        check_name_prefix="ActiveGate",
    )

    _k8sChecks.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "DYNATRACE_NAMESPACE": DYNATRACE_NAMESPACE,
            "DYNATRACE_WEBHOOK_SERVICE_NAME": DYNATRACE_WEBHOOK_SERVICE_NAME,
            "DYNATRACE_WEBHOOK_SERVICE_PORT": DYNATRACE_WEBHOOK_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=DYNATRACE_NAMESPACE,
            service_name=DYNATRACE_WEBHOOK_SERVICE_NAME,
            service_port=DYNATRACE_WEBHOOK_SERVICE_PORT,
        ),
        check_name_prefix="Webhook",
    )

    results.print_results()


if __name__ == "__main__":
    sys.exit(_k8sChecks.execute(dynatrace_k8s_prerequisites_main))
