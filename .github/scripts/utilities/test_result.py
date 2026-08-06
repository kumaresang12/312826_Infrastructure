"""Test result tracking for component sanity scripts."""
import logging
import os
import sys
from enum import Enum
from threading import Lock
from typing import cast


class TestStatus(Enum):
    """Possible outcomes for an individual sanity check."""

    PASSED = "PASSED"
    FAILED = "FAILED"
    WARNED = "WARNED"
    SKIPPED = "SKIPPED"


class TestResult:
    _ANSI_RESET = "\033[0m"
    _ANSI_GREEN = "\033[32m"
    _ANSI_YELLOW = "\033[33m"
    _ANSI_RED = "\033[31m"

    _ICON_PASSED = "✅"
    _ICON_WARNED = "⚠️"
    _ICON_FAILED = "❌"
    _ICON_SKIPPED = "⏭️"

    def __init__(self, component_name: str, component_name_friendly: str, test: str | None = None) -> None:
        self.__component_name: str = component_name
        self.__component_name_friendly: str = component_name_friendly
        self.__test: str | None = test
        self.__results: dict[str, dict[str, TestStatus | str | int | None]] = {}
        self.__lock = Lock()
        self.__logger = logging.getLogger(self.__component_name)

    # --- Public convenience methods -------------------------------------------

    def add_passed(self, check_name: str, details: str = "", response_time_ms: int | None = None, test_case: str | None = None) -> None:
        self.add_result(check_name, TestStatus.PASSED, details, response_time_ms, test_case)

    def add_failed(self, check_name: str, details: str, response_time_ms: int | None = None, test_case: str | None = None) -> None:
        self.add_result(check_name, TestStatus.FAILED, details, response_time_ms, test_case)

    def add_skipped(self, check_name: str, details: str, response_time_ms: int | None = None, test_case: str | None = None) -> None:
        """Record a check as intentionally skipped (e.g. missing credentials)."""
        self.add_result(check_name, TestStatus.SKIPPED, details, response_time_ms, test_case)

    def add_warned(self, check_name: str, details: str, response_time_ms: int | None = None, test_case: str | None = None) -> None:
        """Record a warning — informational; does not cause overall FAILURE."""
        self.add_result(check_name, TestStatus.WARNED, details, response_time_ms, test_case)

    # --- Core recording -------------------------------------------------------

    def add_result(self, check_name: str, status: TestStatus, details: str | None = None, response_time_ms: int | None = None, test_case: str | None = None) -> None:
        with self.__lock:
            self.__results[check_name] = {
                "response_time_ms": response_time_ms,
                "status": status,
                "details": details,
                "test_case": test_case
            }

            if details:
                display = f"{status.value} [{details}]"
            else:
                display = status.value

            test_case_info = f"--> [{test_case}] :" if test_case else ""

            self.__logger.debug("%s Recorded result for check '%s': %s", test_case_info, check_name, display)

    # --- Reporting ------------------------------------------------------------

    def print_results(self) -> None:

        self.__logger.info("%s%s%s", f"{'=' * 20}", f"{self.__component_name_friendly: ^40}", f"{'=' * 20}")

        check_column_width = 30  # Default width if no checks recorded
        sorted_results = sorted(self.__results.items(), key=self.__result_sort_key)
        
        # Dynamically adjust column width based on longest rendered check label.
        # If a test_case is set, render as: "<test_case> : <check_name>" to improve readability of results with multiple test cases.
        # Else render as: "<check_name>" for simplicity when test_case is not used.
        if sorted_results:
            rendered_check_names: list[str] = []
            for check_name, result in sorted_results:
                test_case = result.get("test_case")
                test_case_value = str(test_case) if test_case is not None else ""
                if test_case_value and test_case_value != "None":
                    rendered_check_names.append(f"{test_case_value} : {check_name}")
                else:
                    rendered_check_names.append(check_name)
            check_column_width = max(len(check_name) for check_name in rendered_check_names)

        for check, result in sorted_results:
            test_case = result.get("test_case")
            test_case_value = str(test_case) if test_case is not None else ""
            status: TestStatus = result["status"]  # type: ignore[assignment]
            rendered_check = f"{test_case_value} : {check}" if test_case_value and test_case_value != "None" else check
            formatted_check = f"{rendered_check:<{check_column_width}}"
            formatted_response_time = f" [{result['response_time_ms']} ms]" if result["response_time_ms"] is not None else ""
            formatted_details = f" [{result['details']}]" if result["details"] else ""

            self.__logger.info(
                "| %s -> %s%s%s",
                formatted_check,
                self.__render_status(status.value),
                formatted_response_time,
                formatted_details,
            )

        overall = self.__derive_overall_status()
        self.__logger.info(
            "| Overall sanity check for component '%s': %s",
            self.__component_name_friendly,
            self.__render_status(overall.value),
        )

        self.__logger.info("=" * 80)

    def get_return_code(self) -> int:
        """Return code mapping: PASSED/SKIPPED=0, FAILED=1, WARNED=2."""
        overall = self.__derive_overall_status()
        if overall == TestStatus.FAILED:
            return 1
        if overall == TestStatus.WARNED:
            return 2
        return 0

    def get_overall_status(self) -> str:
        """Return overall status as a string value for integration payloads."""
        return self.__derive_overall_status().value

    def to_dict(self) -> dict[str, object]:
        """Serialize component sanity results to a JSON-safe dictionary."""
        checks: list[dict[str, str | int | None]] = []
        for check_name, result in self.__results.items():
            test_case = cast(str | None, result["test_case"])
            response_time_ms = cast(int | None, result["response_time_ms"])
            status = cast(TestStatus, result["status"])
            details = cast(str | None, result["details"])

            checks.append(
                {
                    "test_case": str(test_case) if test_case is not None else None,
                    "check_name": check_name,
                    "response_time_ms": response_time_ms,
                    "status": status.value,
                    "details": str(details) if details is not None else None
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
          2. If ANY check WARNED (and none failed) -> WARNED
          3. If at least one PASSED (and none failed/warned) -> PASSED
          4. If ONLY skipped (no passed, no failed, no warned) -> SKIPPED
          5. Empty result set -> PASSED
        """
        if not self.__results:
            return TestStatus.PASSED

        has_passed = False
        has_warned = False
        for details in self.__results.values():
            status: TestStatus = details["status"]  # type: ignore[assignment]
            if status == TestStatus.FAILED:
                return TestStatus.FAILED
            if status == TestStatus.PASSED:
                has_passed = True
            if status == TestStatus.WARNED:
                has_warned = True
        if has_warned:
            return TestStatus.WARNED
        if has_passed:
            return TestStatus.PASSED
        return TestStatus.SKIPPED

    def __result_sort_key(self, item: tuple[str, dict[str, TestStatus | str | int | None]]) -> tuple[int, str, str]:
        """Return a deterministic sort key by test_case asc, then check name asc.

        Entries without a test_case are placed after entries with a test_case.
        """
        check_name, result = item
        raw_test_case = result.get("test_case")
        test_case = str(raw_test_case).strip() if raw_test_case is not None else ""
        has_test_case = bool(test_case) and test_case != "None"
        if has_test_case:
            return (0, test_case, check_name)
        return (1, "", check_name)

    def __render_status(self, status_value: str) -> str:
        """Render status symbols with ANSI colors in interactive terminals only."""

        # Determine the appropriate icon for the given status value.
        if status_value == TestStatus.PASSED.value:
            icon = self._ICON_PASSED
        elif status_value == TestStatus.WARNED.value:
            icon = self._ICON_WARNED
        elif status_value == TestStatus.FAILED.value:
            icon = self._ICON_FAILED
        elif status_value == TestStatus.SKIPPED.value:
            icon = self._ICON_SKIPPED
        else:
            return status_value

        if os.getenv("NO_COLOR"):
            return icon
        if not getattr(sys.stdout, "isatty", lambda: False)():
            return icon

        # Render ANSI colors for interactive terminals only.
        if status_value == TestStatus.PASSED.value:
            return f"{self._ANSI_GREEN}{icon}{self._ANSI_RESET}"
        if status_value == TestStatus.WARNED.value:
            return f"{self._ANSI_YELLOW}{icon}{self._ANSI_RESET}"
        if status_value == TestStatus.FAILED.value:
            return f"{self._ANSI_RED}{icon}{self._ANSI_RESET}"
        return icon
