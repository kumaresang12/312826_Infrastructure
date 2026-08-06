"""Subscription preference models."""

from __future__ import annotations

from .base import CamelModel

from .enums import Severity


class Subscription(CamelModel):
    """Email subscription preference record."""

    id: str
    email: str
    environment_ids: list[str] = []
    component_ids: list[str] = []
    severity_threshold: Severity = Severity.minor
    notify_on_incidents: bool = True
    notify_on_maintenance: bool = True
    created_at: str = ""

