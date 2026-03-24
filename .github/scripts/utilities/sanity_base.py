"""Base class for all component sanity scripts.

Centralises the common setup shared across sanity scripts:
  - Environment variable reading (REGION_NAME, ENVIRONMENT_NAME)
  - Log file creation (detail + summary)
  - Logger configuration (file, summary, console handlers)
  - TestResult instance
  - Shared Kubernetes helper instance

Subclasses only need to supply a *component_name* and optionally
override ``run_checks()`` to implement their specific sanity logic.
"""
import logging
import os
from pathlib import Path
from typing import Callable, Final

from utilities.utility import log_file                                              # noqa: E402  # pylint: disable=import-error
from utilities.test_result import TestResult                                        # noqa: E402  # pylint: disable=import-error
from utilities.k8s_command_helpers import KubernetesCommandHelpers, CloudProvider   # noqa: E402  # pylint: disable=import-error


class SanityBase:
    """Reusable foundation for every component sanity script."""

    UNKNOWN_REGION_NAME: Final[str] = "unknown-region"
    UNKNOWN_ENVIRONMENT_NAME: Final[str] = "unknown-environment"

    REGION_NAME: Final[str] = os.getenv("REGION_NAME", UNKNOWN_REGION_NAME)
    ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", UNKNOWN_ENVIRONMENT_NAME)

    SCRIPT_DIR: Final[Path] = Path(__file__).resolve().parent.parent

    def __init__(self, component_name: str, endpoint: str, full_log_pattern: str = "%s_sanity_details") -> None:
        self.component_name: str = component_name
        self.component_name_friendly: str = component_name.upper()
        self.endpoint: str = endpoint

        # --- Log files ---------------------------------------------------------
        self.log_file: str = log_file(
            component_name=full_log_pattern % component_name,
            base_dir=self.SCRIPT_DIR,
        )
        self.summary_file: str = log_file(
            component_name=f"{component_name}_summary",
            base_dir=self.SCRIPT_DIR,
        )

        # --- Logger setup ------------------------------------------------------
        self.logger: logging.Logger = logging.getLogger(component_name)
        self.logger.setLevel(logging.DEBUG)

        if not self.logger.handlers:
            full_log_handler = logging.FileHandler(self.log_file)
            full_log_handler.setLevel(logging.DEBUG)

            summary_handler = logging.FileHandler(self.summary_file)
            summary_handler.setLevel(logging.INFO)

            console_handler = logging.StreamHandler()
            console_handler.setLevel(logging.DEBUG)

            formatter = logging.Formatter(
                "%(asctime)s %(name)s %(levelname)s  %(message)s",
                datefmt="%Y-%m-%d %H:%M:%S",
            )

            full_log_handler.setFormatter(formatter)
            summary_handler.setFormatter(logging.Formatter("%(message)s"))
            console_handler.setFormatter(formatter)

            self.logger.addHandler(full_log_handler)
            self.logger.addHandler(summary_handler)
            self.logger.addHandler(console_handler)

        # --- Test results ------------------------------------------------------
        self.results: TestResult = TestResult(self.component_name, self.component_name_friendly)

        # --- Kubernetes / cloud provider helpers ------------------------------
        self.k8s: KubernetesCommandHelpers = KubernetesCommandHelpers(self.logger)

    def has_environment_name(self) -> bool:
        """Return True if ENVIRONMENT_NAME is explicitly configured."""
        env_name = (self.ENVIRONMENT_NAME or "").strip()
        return bool(env_name) and env_name != self.UNKNOWN_ENVIRONMENT_NAME

    def context_info(self) -> None:
        """Logs contextual information about the sanity check (environment, region, component, endpoint).

        This is called at the start of each sanity script's main function to provide consistent context in logs.
        """
        cloud_provider: CloudProvider = self.k8s.get_cloud_provider()

        self.logger.info("=" * 60)
        self.logger.info("Environment: %s | Cloud: %s | Region: %s", self.ENVIRONMENT_NAME, cloud_provider.value, self.REGION_NAME)
        self.logger.info("Component: %s | Endpoint: %s", self.component_name_friendly, self.endpoint)
        self.logger.info("=" * 60)
        self.logger.info("Running sanity script for '%s' ...", self.component_name_friendly)
        self.logger.debug("Logs will be written to: %s", self.log_file)

    def execute(self, sanity_main: Callable[[], None]) -> int:
        """Run the component's sanity_main function, log completion and exit."""
        sanity_main()
        return_code: int = self.results.get_return_code()

        self.logger.info(
            "'%s' sanity script completed with return code %d.",
            self.component_name_friendly,
            return_code,
        )

        return return_code