"""Monitoring run history model."""

from __future__ import annotations

from typing import Any, Optional

from .base import CamelModel

from .monitoring import TestCaseResult


class RootCauseAnalysis(CamelModel):
    """Technical root cause analysis for a failed test case."""

    test_case_id: str
    root_cause: str = ""
    technical_details: Optional[str] = None
    impact: Optional[str] = None



class MonitoringRun(CamelModel):
    """A single monitoring run with per-test-case detail."""

    run_id: str
    environment_id: str
    region: str = "us-east-1"
    test_date_time: str = ""
    overall_result: str = ""  # PASSED / FAILED
    duration_seconds: Optional[float] = None
    suite: str = ""
    test_name: str = ""
    agent_id: Optional[str] = None
    agent_alias_id: Optional[str] = None
    results: list[TestCaseResult] = []
    technical_root_cause_analysis: list[RootCauseAnalysis] = []

