"""Auth endpoints — SSO identity only.

Production authentication is handled by the ALB (Accenture ESO / Keycloak).
There is no login form, no password endpoint, and no app-issued session token.

The single endpoint here allows the frontend to discover the current
authenticated identity from the OIDC headers the ALB injects on every request.
"""

from __future__ import annotations

import logging

from fastapi import APIRouter, Depends

from ..auth import require_viewer_session
from ..models.auth import AuthPrincipal, MeResponse

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/auth", tags=["auth"])


@router.get("/me", response_model=MeResponse)
async def me(principal: AuthPrincipal = Depends(require_viewer_session)):
    """Return the current authenticated user identity.

    The frontend calls this on load. The ALB injects x-amzn-oidc-data on
    every request; the backend verifies the JWT and returns the user's
    identity and effective app role.

    Returns 401 if the request did not come through the ALB OIDC flow.
    """
    return MeResponse(
        subject=principal.subject,
        role=principal.role,
        auth_source=principal.auth_source,
        email=principal.email,
        display_name=principal.display_name,
        oidc_roles=principal.oidc_roles,
    )
