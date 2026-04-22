"""Kubernetes technical prerequisites check for TimescaleDB.

This is the TimescaleDB-specific entrypoint that reuses the shared generic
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

TIMESCALEDB_NAMESPACE: Final[str] = os.getenv("TIMESCALEDB_NAMESPACE", "timescaledb")
TIMESCALEDB_SERVICE_NAME: Final[str] = os.getenv("TIMESCALEDB_SERVICE_NAME", "timescaledb")
TIMESCALEDB_SERVICE_PORT: Final[str] = os.getenv("TIMESCALEDB_SERVICE_PORT", "5432")

COMPONENT_NAME: Final[str] = "timescaledb"

_prereq = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{TIMESCALEDB_SERVICE_NAME}.{TIMESCALEDB_NAMESPACE}.svc:{TIMESCALEDB_SERVICE_PORT}",
    full_log_pattern="%s_k8s_prerequisites",
)


def timescaledb_k8s_prerequisites_main() -> None:
    """Main function for the TimescaleDB Kubernetes prerequisites check."""
    _prereq.context_info()

    _prereq.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "TIMESCALEDB_NAMESPACE": TIMESCALEDB_NAMESPACE,
            "TIMESCALEDB_SERVICE_NAME": TIMESCALEDB_SERVICE_NAME,
            "TIMESCALEDB_SERVICE_PORT": TIMESCALEDB_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=TIMESCALEDB_NAMESPACE,
            service_name=TIMESCALEDB_SERVICE_NAME,
            service_port=TIMESCALEDB_SERVICE_PORT,
        ),
    )

    _prereq.results.print_results()


if __name__ == "__main__":
    sys.exit(_prereq.execute(timescaledb_k8s_prerequisites_main))
