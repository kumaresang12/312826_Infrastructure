"""Test result tracking for component sanity scripts."""
import logging
from enum import Enum


class TestStatus(Enum):
    """Possible outcomes for an individual sanity check."""

    PASSED = "PASSED"
    FAILED = "FAILED"
    SKIPPED = "SKIPPED"


class TestResult:
    def __init__(self, component_name: str, component_name_friendly: str) -> None:
        self.__component_name: str = component_name
        self.__component_name_friendly: str = component_name_friendly
        self.__results: dict[str, dict[str, TestStatus | str | None]] = {}
        self.__logger = logging.getLogger(self.__component_name)

    # --- Public convenience methods -------------------------------------------

    def add_passed(self, check_name: str) -> None:
        self.add_result(check_name, TestStatus.PASSED)

    def add_failed(self, check_name: str, error_reason: str) -> None:
        self.add_result(check_name, TestStatus.FAILED, error_reason)

    def add_skipped(self, check_name: str, reason: str = "") -> None:
        """Record a check as intentionally skipped (e.g. missing credentials)."""
        self.add_result(check_name, TestStatus.SKIPPED, reason or None)

    # --- Core recording -------------------------------------------------------

    def add_result(self, check_name: str, status: TestStatus, reason: str | None = None) -> None:
        self.__results[check_name] = {
            "status": status,
            "reason": reason,
        }

        if status == TestStatus.PASSED:
            display = "PASSED"
        elif status == TestStatus.SKIPPED:
            display = f"SKIPPED ({reason})" if reason else " - "
        else:
            display = f"FAILED ({reason})"

        self.__logger.debug("Recorded result for check '%s': %s", check_name, display)

    # --- Reporting ------------------------------------------------------------

    def print_results(self) -> None:

        self.__logger.info("%s%s%s", f"{'=' * 20}", f"{self.__component_name_friendly: ^20}", f"{'=' * 20}")

        for check, details in self.__results.items():
            status: TestStatus = details["status"]  # type: ignore[assignment]
            if status == TestStatus.PASSED:
                self.__logger.info("| %s -> PASSED", f"{check:<30}")
            elif status == TestStatus.SKIPPED:
                reason = details["reason"]
                if reason:
                    self.__logger.info("| %s -> SKIPPED: %s", f"{check:<30}", reason)
                else:
                    self.__logger.info("| %s -> SKIPPED", f"{check:<30}")
            else:
                self.__logger.info("| %s -> FAILED: %s", f"{check:<30}", details["reason"])

        overall = self.__derive_overall_status()
        self.__logger.info("| Overall sanity check for component '%s': %s", self.__component_name_friendly, overall.value)

        self.__logger.info("=" * 60)

    def get_return_code(self) -> int:
        """Return 0 for PASSED/SKIPPED-only runs, 1 if any check FAILED."""
        overall = self.__derive_overall_status()
        return 0 if overall != TestStatus.FAILED else 1

    # --- Internal helpers -----------------------------------------------------

    def __derive_overall_status(self) -> TestStatus:
        """Derive the overall status from all recorded results.

        Rules:
          1. If ANY check FAILED  -> FAILED  (short-circuit)
          2. If at least one PASSED (regardless of skipped) -> PASSED
          3. If ONLY skipped (no passed, no failed) -> SKIPPED
          4. Empty result set -> PASSED
        """
        has_passed = False
        for details in self.__results.values():
            status: TestStatus = details["status"]  # type: ignore[assignment]
            if status == TestStatus.FAILED:
                return TestStatus.FAILED
            if status == TestStatus.PASSED:
                has_passed = True
        return TestStatus.PASSED if has_passed else TestStatus.SKIPPED
