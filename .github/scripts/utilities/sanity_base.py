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
import sys
from pathlib import Path
from typing import Callable, Final

from utilities.utility import log_file, parse_bool_env                              # noqa: E402  # pylint: disable=import-error
from utilities.test_result import TestResult                                        # noqa: E402  # pylint: disable=import-error
from utilities.k8s_command_helpers import KubernetesCommandHelpers, CloudProvider   # noqa: E402  # pylint: disable=import-error
from utilities.log_formatters import JsonLogFormatter                               # noqa: E402  # pylint: disable=import-error


class SanityBase:
    """Reusable foundation for every component sanity script."""

    UNKNOWN_REGION_NAME: Final[str] = "unknown-region"
    UNKNOWN_ENVIRONMENT_NAME: Final[str] = "unknown-environment"
    UNKNOWN_ENVIRONMENT_TYPE: Final[str] = "unknown-environment-type"
    DEFAULT_DOMAIN_NAME: Final[str] = "riai-le.accenture.com"

    REGION_NAME: str
    ENVIRONMENT_NAME: str
    ENVIRONMENT_TYPE: str
    MUTATING_LIFECYCLE_CHECKS: bool
    DOMAIN_NAME: str
    SUBDOMAIN_NAME: str

    SCRIPT_DIR: Final[Path] = Path(__file__).resolve().parent.parent

    @staticmethod
    def _configure_utf8_console_streams() -> None:
        """Prefer UTF-8 for console streams when the runtime supports reconfigure."""
        for stream in (sys.stdout, sys.stderr):
            reconfigure = getattr(stream, "reconfigure", None)
            if callable(reconfigure):
                try:
                    reconfigure(encoding="utf-8")
                except (ValueError, OSError):
                    # Keep existing encoding when UTF-8 cannot be applied.
                    continue

    def __init__(
        self,
        component_name: str,
        test_target: str,
        full_log_pattern: str = "%s_sanity_details",
        use_cloudwatch_logs: bool | None = None,
        cloud_provider: CloudProvider | None = None,
    ) -> None:

        # Resolve per instance to prevent warm-runtime reuse of stale env values.
        self.REGION_NAME: Final[str] = os.getenv("REGION_NAME", self.UNKNOWN_REGION_NAME)
        self.ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", self.UNKNOWN_ENVIRONMENT_NAME)

        environment_type = (os.getenv("ENVIRONMENT_TYPE") or "").strip()
        if not environment_type or environment_type == "None":
            environment_type = self.UNKNOWN_ENVIRONMENT_TYPE
        self.ENVIRONMENT_TYPE: Final[str] = environment_type

        self.MUTATING_LIFECYCLE_CHECKS: Final[bool] = parse_bool_env(
            "MUTATING_LIFECYCLE_CHECKS",
            default=True,
        )

        domain_name = (os.getenv("DOMAIN_NAME") or "").strip()
        if not domain_name or domain_name == "None":
            domain_name = self.DEFAULT_DOMAIN_NAME
        self.DOMAIN_NAME: Final[str] = domain_name

        subdomain_name = (os.getenv("SUBDOMAIN_NAME") or "").strip()
        if not subdomain_name or subdomain_name == "None":
            subdomain_name = self.ENVIRONMENT_NAME
        self.SUBDOMAIN_NAME: Final[str] = subdomain_name

        self.component_name: str = component_name
        self.component_name_friendly: str = component_name.upper()
        self.test_target: str = test_target
        self.use_cloudwatch_logs: bool = (
            use_cloudwatch_logs
            if use_cloudwatch_logs is not None
            else bool(os.getenv("AWS_LAMBDA_FUNCTION_NAME"))
        )

        # --- Log files ---------------------------------------------------------
        if not self.use_cloudwatch_logs:
            self.log_file = log_file(
                component_name=full_log_pattern % component_name,
                base_dir=self.SCRIPT_DIR,
            )
            self.summary_file = log_file(
                component_name=f"{component_name}_summary",
                base_dir=self.SCRIPT_DIR,
            )
        else:
            self.log_file = "CloudWatch Logs (stdout/stderr)"
            self.summary_file = "CloudWatch Logs (stdout/stderr)"

        # --- Logger setup ------------------------------------------------------
        self.logger: logging.Logger = logging.getLogger(component_name)
        self.logger.setLevel(logging.DEBUG)
        self.logger.propagate = False

        # Rebuild logger I/O handlers on each init so warm-runtime reuse cannot keep stale formatting.
        for handler in list(self.logger.handlers):
            if isinstance(handler, logging.FileHandler) or (
                isinstance(handler, logging.StreamHandler) and not isinstance(handler, logging.FileHandler)
            ):
                self.logger.removeHandler(handler)
                handler.close()

        self._configure_utf8_console_streams()

        default_formatter = logging.Formatter(
            "%(asctime)s %(name)s %(levelname)s  %(message)s",
            datefmt="%Y-%m-%d %H:%M:%S",
        )

        # Use datefmt=None to deactivate logging timestamp in JSON format;
        # else specify a datefmt to include a timestamp field in the JSON output for CloudWatch Logs (i.e. "%Y-%m-%dT%H:%M:%SZ")
        cloudwatch_formatter = JsonLogFormatter(datefmt=None)

        console_handler = logging.StreamHandler()
        console_handler.setLevel(logging.DEBUG)
        console_handler.setFormatter(cloudwatch_formatter if self.use_cloudwatch_logs else default_formatter)
        self.logger.addHandler(console_handler)

        if not self.use_cloudwatch_logs:
            full_log_handler = logging.FileHandler(self.log_file, encoding="utf-8")
            full_log_handler.setLevel(logging.DEBUG)
            full_log_handler.setFormatter(default_formatter)

            summary_handler = logging.FileHandler(self.summary_file, encoding="utf-8")
            summary_handler.setLevel(logging.INFO)
            summary_handler.setFormatter(logging.Formatter("%(message)s"))

            self.logger.addHandler(full_log_handler)
            self.logger.addHandler(summary_handler)

        self.logger.debug("Initialized logger for component '%s' (CloudWatch Logs: %s)", self.component_name_friendly, self.use_cloudwatch_logs)

        # --- Test results ------------------------------------------------------
        self.results: TestResult = TestResult(self.component_name, self.component_name_friendly, self.test_target)

        # --- Kubernetes / cloud provider helpers ------------------------------
        self.k8s: KubernetesCommandHelpers = KubernetesCommandHelpers(logger=self.logger, cloud_provider=cloud_provider)

    def has_environment_name(self) -> bool:
        """Return True if ENVIRONMENT_NAME is explicitly configured."""
        env_name = (self.ENVIRONMENT_NAME or "").strip()
        return bool(env_name) and env_name != self.UNKNOWN_ENVIRONMENT_NAME

    def is_production(self) -> bool:
        """Return True when the environment should be treated as production.

        This is a **safe-default** guard: any missing, empty, or unrecognised
        value for ENVIRONMENT_TYPE is treated as production to prevent
        accidental mutations in unknown environments.  Only an explicit,
        recognised non-production type (e.g. ``"development"``, ``"staging"``)
        will cause this method to return False.
        """
        match (self.ENVIRONMENT_TYPE or "").strip().lower():
            case "production":
                return True
            case "" | "none" | "null" | self.UNKNOWN_ENVIRONMENT_TYPE:
                return True
            case _:
                return False

    def can_run_mutating_lifecycle_checks(self) -> bool:
        """Return True only when mutating checks are globally enabled and env is non-production."""
        return self.MUTATING_LIFECYCLE_CHECKS and not self.is_production()

    def mutating_lifecycle_skip_reason(self) -> str:
        """Return a consistent, explicit reason for skipping mutating lifecycle checks."""
        if self.is_production():
            return (
                f"Skipped because ENVIRONMENT_TYPE={self.ENVIRONMENT_TYPE} "
                "is treated as production/read-only; mutating lifecycle checks are disabled"
            )
        return "Skipped because MUTATING_LIFECYCLE_CHECKS=false; mutating lifecycle checks are globally disabled"

    def context_info(self) -> None:
        """Logs contextual information about the sanity check (environment, region, component, endpoint).

        This is called at the start of each sanity script's main function to provide consistent context in logs.
        """
        cloud_provider: CloudProvider = self.k8s.get_cloud_provider()

        self.logger.info("=" * 80)
        self.logger.info("Environment: %s | Cloud: %s | Region: %s", self.ENVIRONMENT_NAME, cloud_provider.value, self.REGION_NAME)
        self.logger.info("Component: %s | Test: %s", self.component_name_friendly, self.test_target)
        self.logger.info("Domain context: subdomain=%s | domain=%s", self.SUBDOMAIN_NAME, self.DOMAIN_NAME)
        self.logger.info("=" * 80)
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