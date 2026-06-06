"""Environment health and component health models."""

from __future__ import annotations

from typing import Optional

from .base import CamelModel

from .enums import HealthStatus


class EnvironmentHealth(CamelModel):
    """Manual/derived/effective environment health record."""

    environment_id: str
    effective_status: HealthStatus = HealthStatus.unknown
    derived_status: HealthStatus = HealthStatus.unknown
    manual_status: Optional[HealthStatus] = None
    manual_override_active: bool = False
    status_mode: str = "derived"  # "derived" or "manual"
    message: Optional[str] = None
    rationale: Optional[str] = None
    updated_by: str = "system"
    updated_at: str = ""

