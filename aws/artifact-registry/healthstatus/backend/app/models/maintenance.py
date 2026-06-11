"""Maintenance window models."""

from __future__ import annotations

from typing import Optional

from .base import CamelModel

from .enums import MaintenanceStatus, ScopeType, Severity, Visibility


class MaintenanceUpdate(CamelModel):
    """Timeline update within a maintenance window."""

    id: str
    status: MaintenanceStatus
    message: str = ""
    created_at: str = ""



class Maintenance(CamelModel):
    """Scheduled maintenance record."""

    id: str
    title: str
    description: str = ""
    status: MaintenanceStatus = MaintenanceStatus.scheduled
    transition_mode: str = "manual"  # "manual" or "automatic"
    impact: Severity = Severity.minor
    scope_type: ScopeType = ScopeType.environment
    environment_ids: list[str] = []
    tier_ids: list[str] = []
    component_ids: list[str] = []
    start_time: str = ""
    end_time: str = ""
    timezone: str = "UTC"
    user_action_required: bool = False
    visibility: Visibility = Visibility.internal
    internal_notes: Optional[str] = None
    updates: list[MaintenanceUpdate] = []

