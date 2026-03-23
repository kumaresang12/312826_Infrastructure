"""Kubernetes technical prerequisites check for Redis.

This is the Redis-specific entrypoint that reuses the shared generic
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

REDIS_NAMESPACE: Final[str] = os.getenv("REDIS_NAMESPACE", "redis")
REDIS_SERVICE_NAME: Final[str] = os.getenv("REDIS_SERVICE_NAME", "redis")
REDIS_SERVICE_PORT: Final[str] = os.getenv("REDIS_SERVICE_PORT", "6379")

COMPONENT_NAME: Final[str] = "redis"

_prereq = KubernetesPrerequisiteChecks(
    COMPONENT_NAME,
    f"{REDIS_SERVICE_NAME}.{REDIS_NAMESPACE}.svc:{REDIS_SERVICE_PORT}",
    full_log_pattern="%s_k8s_prerequisites",
)


def redis_k8s_prerequisites_main() -> None:
    """Main function for the Redis Kubernetes prerequisites check."""
    _prereq.context_info()

    _prereq.run_standard_service_prerequisites(
        env_values={
            "ENVIRONMENT_NAME": ENVIRONMENT_NAME,
            "REGION_NAME": REGION_NAME,
            "REDIS_NAMESPACE": REDIS_NAMESPACE,
            "REDIS_SERVICE_NAME": REDIS_SERVICE_NAME,
            "REDIS_SERVICE_PORT": REDIS_SERVICE_PORT,
        },
        config=ServiceCheckConfig(
            namespace=REDIS_NAMESPACE,
            service_name=REDIS_SERVICE_NAME,
            service_port=REDIS_SERVICE_PORT,
        ),
    )

    _prereq.results.print_results()


if __name__ == "__main__":
    sys.exit(_prereq.execute(redis_k8s_prerequisites_main))