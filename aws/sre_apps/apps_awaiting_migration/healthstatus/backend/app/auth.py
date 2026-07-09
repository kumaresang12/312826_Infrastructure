"""
Authentication for the healthstatus app.

Production: ALB OIDC (Accenture ESO / Keycloak).
  - The ALB authenticates every request and injects x-amzn-oidc-data.
  - This module verifies the ALB-signed JWT (ES256) and extracts the
    user identity using the same pattern as Eloy's /dashboard app.
  - The ALB public key is fetched from the AWS public-keys endpoint and
    cached to avoid repeated network calls.

Role assignment (Keycloak client: sre-utils, same realm as Eloy's dashboard):
  sre-admin        → app role "admin"   (full write access, admin panel)
  sre-power-user   → app role "admin"   (full write access, admin panel)
  sre-viewer       → app role "viewer"  (read-only)
  (no matching)    → app role "viewer"  (default — authenticated but read-only)

Local development:
  - Set LOCAL_DEV_AUTH_BYPASS=true to bypass OIDC when running locally
    without an ALB. Returns a synthetic dev principal with role="admin".
  - MUST NOT be set in ECS task definitions, Terraform, or GitHub Actions.
"""

from __future__ import annotations

import base64
import json
import logging
from functools import lru_cache
from typing import Any

import jwt
import requests
from cryptography.hazmat.primitives.serialization import load_pem_public_key
from fastapi import HTTPException, Request, status

from .config import settings
from .models.auth import AuthPrincipal

logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# Keycloak role constants
# Matches the client roles configured in the riai-sre-utils realm under the
# sre-utils client — same values as Eloy's dashboard (dashboard/app/auth.py).
# ---------------------------------------------------------------------------

_KEYCLOAK_CLIENT_ID = "sre-utils"

ROLE_ADMIN = "sre-admin"
ROLE_POWER_USER = "sre-power-user"
ROLE_VIEWER = "sre-viewer"

# Roles that grant write access (admin panel)
_ADMIN_KEYCLOAK_ROLES = {ROLE_ADMIN, ROLE_POWER_USER}


def map_keycloak_roles_to_app_role(oidc_roles: list[str]) -> str:
    """Map Keycloak client roles to the healthstatus app role.

    sre-admin or sre-power-user → "admin"  (write access + admin panel)
    sre-viewer or no role match  → "viewer" (read-only, no lockout)
    """
    if set(oidc_roles) & _ADMIN_KEYCLOAK_ROLES:
        return "admin"
    return "viewer"


# ---------------------------------------------------------------------------
# ALB OIDC token verification
# (same pattern as Eloy's sre-utils dashboard)
# ---------------------------------------------------------------------------

@lru_cache(maxsize=16)
def _fetch_alb_public_key(region: str, key_id: str):
    """Fetch and cache the ALB public key for JWT verification (ES256)."""
    url = f"https://public-keys.auth.elb.{region}.amazonaws.com/{key_id}"
    try:
        response = requests.get(url, timeout=10)
        response.raise_for_status()
        return load_pem_public_key(response.text.encode())
    except Exception as e:
        raise ValueError(f"Failed to fetch ALB public key from {url}: {e}") from e


def _decode_jwt_header(token: str) -> dict[str, Any]:
    """Decode JWT header without verification to extract the key ID."""
    try:
        header_b64 = token.split(".")[0]
        padding = 4 - len(header_b64) % 4
        if padding != 4:
            header_b64 += "=" * padding
        return json.loads(base64.urlsafe_b64decode(header_b64))
    except Exception as e:
        raise ValueError(f"Failed to decode JWT header: {e}") from e


def verify_alb_token(token: str) -> dict[str, Any]:
    """Verify an ALB OIDC JWT (ES256) and return the claims dict."""
    region = settings.aws_region
    header = _decode_jwt_header(token)
    key_id = header.get("kid")
    if not key_id:
        raise ValueError("JWT header missing 'kid'")

    public_key = _fetch_alb_public_key(region, key_id)
    try:
        return jwt.decode(
            token,
            public_key,
            algorithms=["ES256"],
            options={"verify_aud": False, "verify_iss": False},
        )
    except jwt.InvalidTokenError as e:
        raise ValueError(f"JWT verification failed: {e}") from e


def extract_oidc_principal(claims: dict[str, Any]) -> AuthPrincipal:
    """Extract an AuthPrincipal from ALB OIDC JWT claims (Keycloak format).

    Reads client-level roles from resource_access.sre-utils.roles — the same
    claim path Eloy's dashboard uses. Falls back to realm_access.roles for
    completeness, and direct roles claim for non-Keycloak IdP compatibility.
    """
    oidc_roles: list[str] = []

    # Client-level roles: resource_access.sre-utils.roles (primary source)
    resource_access = claims.get("resource_access", {})
    if isinstance(resource_access, dict):
        # Check the canonical sre-utils client
        client_access = resource_access.get(_KEYCLOAK_CLIENT_ID, {})
        if isinstance(client_access, dict):
            oidc_roles.extend(client_access.get("roles", []))
        # Also check the configured client_id in case it's different
        if settings.oidc_client_id != _KEYCLOAK_CLIENT_ID:
            alt_access = resource_access.get(settings.oidc_client_id, {})
            if isinstance(alt_access, dict):
                oidc_roles.extend(alt_access.get("roles", []))

    # Realm-level roles (kept for completeness / compatibility)
    realm_access = claims.get("realm_access", {})
    if isinstance(realm_access, dict):
        oidc_roles.extend(realm_access.get("roles", []))

    # Direct roles claim (some IdP configurations pass roles at the top level)
    direct_roles = claims.get("roles", [])
    if isinstance(direct_roles, list):
        oidc_roles.extend(direct_roles)

    oidc_roles = list(set(oidc_roles))
    local_role = map_keycloak_roles_to_app_role(oidc_roles)

    email = claims.get("email", "")
    name = claims.get("name") or claims.get("preferred_username") or email
    subject = claims.get("sub", "unknown")

    logger.debug(
        "OIDC principal resolved: subject=%s app_role=%s keycloak_roles=%s",
        subject,
        local_role,
        oidc_roles,
    )

    return AuthPrincipal(
        subject=subject,
        role=local_role,
        auth_source="oidc",
        email=email,
        display_name=name,
        oidc_roles=oidc_roles,
    )


def get_oidc_user_from_request(request: Request) -> AuthPrincipal | None:
    """Extract and verify OIDC identity from ALB headers."""
    oidc_data = request.headers.get("x-amzn-oidc-data")
    if not oidc_data:
        return None
    try:
        claims = verify_alb_token(oidc_data)
        return extract_oidc_principal(claims)
    except ValueError as e:
        logger.warning("OIDC token verification failed: %s", e)
        return None


# ---------------------------------------------------------------------------
# FastAPI auth dependencies
# ---------------------------------------------------------------------------

def _get_principal(request: Request) -> AuthPrincipal | None:
    """Resolve the authenticated principal for the current request.

    Priority:
    1. LOCAL_DEV_AUTH_BYPASS=true — synthetic dev principal (never in production)
    2. OIDC_ENABLED=true — verify ALB x-amzn-oidc-data JWT
    3. Neither — returns None (unauthenticated)
    """
    if settings.local_dev_auth_bypass:
        return AuthPrincipal(
            subject="dev-user@local",
            role="admin",
            auth_source="local_dev",
            email="dev-user@local",
            display_name="Dev User (local bypass)",
        )
    if settings.oidc_enabled:
        return get_oidc_user_from_request(request)
    return None


async def require_viewer_session(request: Request) -> AuthPrincipal:
    """Require a valid ESO/OIDC identity (viewer or admin).

    Any authenticated ESO user passes — role determines what they can do.
    Returns 401 if the request didn't come through the ALB OIDC flow.
    """
    principal = _get_principal(request)
    if not principal:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated. Access this application through the SRE Utilities URL.",
        )
    return principal


async def require_admin_session(request: Request) -> AuthPrincipal:
    """Require a valid ESO/OIDC identity with admin role.

    Only sre-admin and sre-power-user Keycloak roles pass.
    sre-viewer gets 403. Unauthenticated gets 401.
    """
    principal = _get_principal(request)
    if not principal:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated. Access this application through the SRE Utilities URL.",
        )
    if principal.role != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Admin access required. You need the sre-admin or sre-power-user role.",
        )
    return principal
