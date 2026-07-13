"""Auth models for SSO-only authentication."""

from __future__ import annotations

from pydantic import BaseModel


class MeResponse(BaseModel):
    """Current session info."""

    subject: str
    role: str
    auth_source: str = "oidc"
    email: str | None = None
    display_name: str | None = None
    oidc_roles: list[str] = []


class AuthPrincipal(BaseModel):
    """Authenticated principal returned by auth dependencies."""

    subject: str
    role: str
    auth_source: str = "oidc"
    email: str | None = None
    display_name: str | None = None
    oidc_roles: list[str] = []
