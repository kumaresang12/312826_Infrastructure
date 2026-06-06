"""Alert automation rule models."""

from __future__ import annotations

from typing import Any, Optional

from .base import CamelModel

from .enums import Severity


class AlertRule(CamelModel):
    """Per-component/per-environment automation rule."""

    id: str
    environment_id: str
    component_id: Optional[str] = None  # null = environment-wide default
    enabled: bool = True
    failure_threshold: int = 3
    recovery_threshold: int = 2
    default_severity: Severity = Severity.major
    severity_mapping: list[Any] = []
    cooldown_minutes: int = 30
    auto_create_incident: bool = True
    auto_resolve_incident: bool = True

