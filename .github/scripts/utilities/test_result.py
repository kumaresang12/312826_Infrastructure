"""Minimal Temporal sanity script"""
import logging
from typing import Final


class TestResult:
    def __init__(self, component_name: str, component_name_friendly: str) -> None:
        self.__component_name: str = component_name
        self.__component_name_friendly: str = component_name_friendly
        self.__success: bool = True
        self.__results: dict = {}
        self.__logger = logging.getLogger(self.__component_name)


    def add_passed(self, check_name: str) -> None:
        self.add_result(check_name, True)


    def add_failed(self, check_name: str, error_reason: str) -> None:
        self.add_result(check_name, False, error_reason)


    def add_result(self, check_name: str, success: bool, error_reason: str | None = None) -> None:
        self.__results[check_name] = {
            "success": success,
            "error_details": error_reason
        }

        if not success:
            self.__success = False

        self.__logger.debug("Recorded result for check '%s': %s", check_name, "PASSED" if success else f"FAILED ({error_reason})")


    def print_results(self) -> None:

        self.__logger.info("%s%s%s", f"{'=' * 20}", f"{self.__component_name_friendly: ^20}", f"{'=' * 20}")

        for check, details in self.__results.items():
            if details["success"]:
                self.__logger.info("| %s -> PASSED.", f"{check:<20}")
            else:
                self.__logger.info("| %s -> FAILED: %s", f"{check:<20}", details["error_details"])

        overall_status = "PASSED" if self.__success else "FAILED"
        self.__logger.info("| Overall sanity check for component '%s': %s", self.__component_name_friendly, overall_status)

        self.__logger.info("=" * 60)

    
    def get_return_code(self) -> int:
        return 0 if self.__success else 1
