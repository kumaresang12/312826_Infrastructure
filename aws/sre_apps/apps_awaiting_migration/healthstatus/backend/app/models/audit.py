"""Audit log models."""

from __future__ import annotations

from typing import Any, Optional

from .base import CamelModel


class AuditEntry(CamelModel):
    """Append-only audit event."""

    id: str
    actor: str = "system"
    actor_role: str = ""
    action: str = ""
    target_type: Optional[str] = None
    target_id: Optional[str] = None
    created_at: str = ""
    details: dict[str, Any] = {}

