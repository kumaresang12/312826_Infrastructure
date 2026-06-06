"""
Authentication for the healthstatus app.

Production: ALB OIDC (Accenture ESO / Keycloak).
  - The ALB authenticates every request and injects x-amzn-oidc-data.
  - This module verifies the ALB-signed JWT (ES256) and extracts the
    user identity using the same pattern as Eloy's /dashboard app.
  - The ALB public key is fetched from the AWS public-keys endpoint and
    cached to avoid repeated network calls.

Role assignment:
  - TODO: All valid ESO-authenticated users are currently assigned
    app role = "admin". This is a temporary bootstrap. Replace with
    Keycloak group/role mapping (sre-admin, sre-power-user, sre-viewer)
    in a future iteration once groups are provisioned in ESO.

Local development:
  - Set LOCAL_DEV_AUTH_BYPASS=true to bypass OIDC when running locally
    without an ALB. Returns a synthetic dev principal.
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

    TODO: Currently assigns role="admin" to all authenticated users.
    Replace with Keycloak group/role mapping once groups are provisioned.
    """
    roles: list[str] = []

    # Realm-level roles
    realm_access = claims.get("realm_access", {})
    if isinstance(realm_access, dict):
        roles.extend(realm_access.get("roles", []))

    # Client-level roles from the sre-utils Keycloak client
    resource_access = claims.get("resource_access", {})
    if isinstance(resource_access, dict):
        client_access = resource_access.get(settings.oidc_client_id, {})
        if isinstance(client_access, dict):
            roles.extend(client_access.get("roles", []))

    # Direct roles claim
    direct_roles = claims.get("roles", [])
    if isinstance(direct_roles, list):
        roles.extend(direct_roles)

    roles = list(set(roles))

    # TODO: Replace this blanket admin grant with role-based mapping:
    #   sre-admin / sre-power-user → "admin"
    #   sre-viewer → "viewer"
    #   (unauthenticated) → 401
    local_role = "admin"  # All authenticated ESO users are admin for now

    email = claims.get("email", "")
    name = claims.get("name") or claims.get("preferred_username") or email
    subject = claims.get("sub", "unknown")

    return AuthPrincipal(
        subject=subject,
        role=local_role,
        auth_source="oidc",
        email=email,
        display_name=name,
        oidc_roles=roles,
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
    """Require a valid ESO/OIDC identity (viewer or admin)."""
    principal = _get_principal(request)
    if not principal:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated. Access this application through the SRE Utilities URL.",
        )
    return principal


async def require_admin_session(request: Request) -> AuthPrincipal:
    """Require a valid ESO/OIDC identity with admin role."""
    principal = _get_principal(request)
    if not principal:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated. Access this application through the SRE Utilities URL.",
        )
    if principal.role != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Admin access required.",
        )
    return principal
