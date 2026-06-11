"""Monitoring run and health check models."""

from __future__ import annotations

from typing import Any, Optional

from .base import CamelModel

from .enums import HealthStatus


class HealthCheck(CamelModel):
    """Latest check state per environment/component/check."""

    environment_id: str
    component_id: str
    check_id: str
    check_name: str = ""
    status: HealthStatus = HealthStatus.unknown
    raw_status: str = ""
    response_time_ms: Optional[float] = None
    details: Optional[str] = None
    endpoint: Optional[str] = None
    latest_run_id: Optional[str] = None
    updated_at: str = ""



class TestCaseResult(CamelModel):
    """Individual test case result within a monitoring run."""

    test_case_id: str
    test_subject: str = ""
    component_id: str = ""
    raw_status: str = ""
    mapped_status: HealthStatus = HealthStatus.unknown
    response_time_ms: Optional[float] = None
    endpoint: Optional[str] = None
    details: Optional[str] = None

