"""Incident models."""

from __future__ import annotations

from typing import Optional

from .base import CamelModel
from .enums import IncidentStatus, ScopeType, Severity, Visibility


class IncidentUpdate(CamelModel):
    """Timeline update within an incident."""

    id: str
    status: IncidentStatus
    message: str = ""
    created_at: str = ""


class Incident(CamelModel):
    """Flexible incident record."""

    id: str
    title: str
    summary: str = ""
    severity: Severity = Severity.minor
    status: IncidentStatus = IncidentStatus.investigating
    scope_type: ScopeType = ScopeType.environment_component
    environment_ids: list[str] = []
    tier_ids: list[str] = []
    component_ids: list[str] = []
    affected_description: Optional[str] = None
    started_at: str = ""
    resolved_at: Optional[str] = None
    created_at: str = ""
    updated_at: str = ""
    visibility: Visibility = Visibility.internal
    source: str = "manual"
    customer_impact: Optional[str] = None
    root_cause: Optional[str] = None
    internal_notes: Optional[str] = None
    updates: list[IncidentUpdate] = []

