"""Notification outbox models."""

from __future__ import annotations

from typing import Optional

from .base import CamelModel


class NotificationDraft(CamelModel):
    """Local notification draft metadata."""

    id: str
    type: str = ""  # e.g. "incident_created", "incident_resolved"
    subject: str = ""
    recipient_email: str = ""
    html_file_path: Optional[str] = None
    status: str = "drafted"
    created_at: str = ""

