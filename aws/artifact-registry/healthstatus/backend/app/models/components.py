"""Component definition and per-environment config models."""

from __future__ import annotations

from typing import Optional

from .base import CamelModel


class Component(CamelModel):
    """Default component/status dimension definition."""

    id: str
    display_name: str
    description: str = ""
    category: str = "platform-service"
    default_enabled: bool = True
    display_order: int = 100



class EnvironmentComponent(CamelModel):
    """Per-environment component configuration."""

    environment_id: str
    component_id: str
    enabled: bool = True
    custom_display_name: Optional[str] = None
    notes: Optional[str] = None

