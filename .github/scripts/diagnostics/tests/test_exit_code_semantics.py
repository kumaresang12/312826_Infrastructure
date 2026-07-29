"""Unit tests for sanity exit code semantics.

These tests lock the CI contract for TestResult return codes:
- PASSED -> 0
- WARNED -> 2
- FAILED -> 1

Run with:
  python -m pytest .github/scripts/diagnostics/tests/test_exit_code_semantics.py -v
"""

from __future__ import annotations

import sys
from pathlib import Path


UTILITIES_DIR = Path(__file__).resolve().parents[2] / "utilities"
sys.path.insert(0, str(UTILITIES_DIR))

from test_result import TestResult as ResultModel  # type: ignore  # noqa: E402


def test_return_code_is_zero_when_all_passed():
    result = ResultModel("component", "Component")
    result.add_passed("T1")
    result.add_passed("T2")

    assert result.get_overall_status() == "PASSED"
    assert result.get_return_code() == 0


def test_return_code_is_two_when_warned_and_no_failures():
    result = ResultModel("component", "Component")
    result.add_passed("T1")
    result.add_warned("T2", "warning details")

    assert result.get_overall_status() == "WARNED"
    assert result.get_return_code() == 2


def test_return_code_is_one_when_any_failure_exists():
    result = ResultModel("component", "Component")
    result.add_passed("T1")
    result.add_warned("T2", "warning details")
    result.add_failed("T3", "failure details")

    assert result.get_overall_status() == "FAILED"
    assert result.get_return_code() == 1


def test_return_code_is_zero_for_empty_result_set():
    result = ResultModel("component", "Component")

    assert result.get_overall_status() == "PASSED"
    assert result.get_return_code() == 0
