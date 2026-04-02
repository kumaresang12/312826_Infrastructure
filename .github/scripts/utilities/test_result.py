"""Test result tracking for component sanity scripts."""
import logging
from enum import Enum


class TestStatus(Enum):
    """Possible outcomes for an individual sanity check."""

    PASSED = "PASSED"
    FAILED = "FAILED"
    SKIPPED = "SKIPPED"


class TestResult:
    def __init__(self, component_name: str, component_name_friendly: str, test: str | None = None) -> None:
        self.__component_name: str = component_name
        self.__component_name_friendly: str = component_name_friendly
        self.__test: str | None = test
        self.__results: dict[str, dict[str, TestStatus | str | None]] = {}
        self.__logger = logging.getLogger(self.__component_name)

    # --- Public convenience methods -------------------------------------------

    def add_passed(self, check_name: str, details: str = "") -> None:
        self.add_result(check_name, TestStatus.PASSED, details)

    def add_failed(self, check_name: str, details: str) -> None:
        self.add_result(check_name, TestStatus.FAILED, details)

    def add_skipped(self, check_name: str, details: str) -> None:
        """Record a check as intentionally skipped (e.g. missing credentials)."""
        self.add_result(check_name, TestStatus.SKIPPED, details or None)

    # --- Core recording -------------------------------------------------------

    def add_result(self, check_name: str, status: TestStatus, details: str | None = None) -> None:
        self.__results[check_name] = {
            "status": status,
            "details": details,
        }

        if details:
            display = f"{status.value} [{details}]"
        else:           
            display = status.value

        self.__logger.debug("Recorded result for check '%s': %s", check_name, display)

    # --- Reporting ------------------------------------------------------------

    def print_results(self) -> None:

        self.__logger.info("%s%s%s", f"{'=' * 20}", f"{self.__component_name_friendly: ^40}", f"{'=' * 20}")

        check_column_width = 30  # Default width if no checks recorded
        
        # Dynamically adjust column width based on longest check name
        if self.__results:
            check_column_width = max(len(check_name) for check_name in self.__results)

        for check, result in self.__results.items():
           
            status: TestStatus = result["status"]  # type: ignore[assignment]
            formatted_check = f"{check:<{check_column_width}}"

            if status == TestStatus.PASSED:
                details = result["details"]
                if details:
                    self.__logger.info("| %s -> %s [%s]", formatted_check, status.value, details)
                else:
                    self.__logger.info("| %s -> %s", formatted_check, status.value)
            else:
                self.__logger.info("| %s -> %s [%s]", formatted_check, status.value, result["details"])

        overall = self.__derive_overall_status()
        self.__logger.info("| Overall sanity check for component '%s': %s", self.__component_name_friendly, overall.value)

        self.__logger.info("=" * 80)

    def get_return_code(self) -> int:
        """Return 0 for PASSED/SKIPPED-only runs, 1 if any check FAILED."""
        overall = self.__derive_overall_status()
        return 0 if overall != TestStatus.FAILED else 1

    def get_overall_status(self) -> str:
        """Return overall status as a string value for integration payloads."""
        return self.__derive_overall_status().value

    def to_dict(self) -> dict[str, object]:
        """Serialize component sanity results to a JSON-safe dictionary."""
        checks: list[dict[str, str | None]] = []
        for check_name, result in self.__results.items():
            status: TestStatus = result["status"]  # type: ignore[assignment]
            details = result["details"]
            checks.append(
                {
                    "check_name": check_name,
                    "status": status.value,
                    "details": str(details) if details is not None else None,
                }
            )

        return {
            "component_name": self.__component_name,
            "component_name_friendly": self.__component_name_friendly,
            "test": self.__test,
            "overall_status": self.__derive_overall_status().value,
            "return_code": self.get_return_code(),
            "checks": checks,
        }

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
