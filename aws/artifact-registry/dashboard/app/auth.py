"""
ALB OIDC Authentication Module

Validates and processes OIDC tokens from AWS ALB authenticate-oidc action.

When ALB authenticates a user via OIDC, it adds the following headers:
- x-amzn-oidc-data: JWT containing user claims, signed by ALB
- x-amzn-oidc-accesstoken: The IdP access token (optional use)
- x-amzn-oidc-identity: The subject claim from the IdP token

The JWT in x-amzn-oidc-data is signed by ALB using ES256 with a key that
rotates. The public key can be fetched from the ALB's JWKS endpoint:
https://public-keys.auth.elb.<region>.amazonaws.com/<key-id>

This module provides functions to:
- Verify the ALB-signed JWT
- Extract user claims (email, name, roles, groups)
- Cache the ALB public keys
"""

from __future__ import annotations

import base64
import json
import os
from dataclasses import dataclass, field
from functools import lru_cache
from typing import Any

import requests
from cryptography.hazmat.primitives.serialization import load_pem_public_key
from jwt import decode as jwt_decode
from jwt.exceptions import InvalidTokenError


# =============================================================================
# Role Constants
# =============================================================================
# These roles should match the Keycloak client roles configured for sre-utils.
# Users are assigned one of these roles to control access to dashboard features.
#
# Keycloak client: sre-utils
# Roles are extracted from: resource_access.sre-utils.roles

ROLE_ADMIN = "sre-admin"
ROLE_POWER_USER = "sre-power-user"
ROLE_VIEWER = "sre-viewer"

# The Keycloak client ID that contains the dashboard roles
OIDC_CLIENT_ID = "sre-utils"

# Roles that can access all pages (Technical Components, Activity)
PRIVILEGED_ROLES = {ROLE_ADMIN, ROLE_POWER_USER}

# All valid dashboard roles
ALL_DASHBOARD_ROLES = {ROLE_ADMIN, ROLE_POWER_USER, ROLE_VIEWER}


@dataclass
class AuthenticatedUser:
    """Represents an authenticated user from OIDC claims."""

    subject: str
    email: str | None = None
    name: str | None = None
    preferred_username: str | None = None
    given_name: str | None = None
    family_name: str | None = None
    roles: list[str] = field(default_factory=list)
    groups: list[str] = field(default_factory=list)
    raw_claims: dict[str, Any] = field(default_factory=dict)

    @property
    def display_name(self) -> str:
        """Return the best available display name."""
        if self.name:
            return self.name
        if self.given_name and self.family_name:
            return f"{self.given_name} {self.family_name}"
        if self.preferred_username:
            return self.preferred_username
        if self.email:
            return self.email
        return self.subject


def is_oidc_enabled() -> bool:
    """Check if OIDC authentication is enabled via environment variable."""
    return os.environ.get("OIDC_ENABLED", "").lower() in ("true", "1", "yes")


def get_oidc_issuer() -> str | None:
    """Get the OIDC issuer URL from environment."""
    return os.environ.get("OIDC_ISSUER")


@lru_cache(maxsize=16)
def _fetch_alb_public_key(region: str, key_id: str):
    """
    Fetch and cache the ALB public key for JWT verification.

    ALB uses EC keys with ES256 algorithm. The public keys are available at:
    https://public-keys.auth.elb.<region>.amazonaws.com/<key-id>

    Args:
        region: AWS region (e.g., 'us-east-1')
        key_id: Key ID from the JWT header

    Returns:
        The public key for JWT verification.

    Raises:
        ValueError: If the key cannot be fetched or parsed.
    """
    url = f"https://public-keys.auth.elb.{region}.amazonaws.com/{key_id}"
    try:
        response = requests.get(url, timeout=10)
        response.raise_for_status()
        pem_data = response.text
        # Load the PEM public key using cryptography
        public_key = load_pem_public_key(pem_data.encode())
        return public_key
    except Exception as e:
        raise ValueError(f"Failed to fetch ALB public key from {url}: {e}") from e


def _decode_jwt_header(token: str) -> dict[str, Any]:
    """Decode JWT header without verification to get key ID."""
    try:
        header_b64 = token.split(".")[0]
        # Add padding if needed
        padding = 4 - len(header_b64) % 4
        if padding != 4:
            header_b64 += "=" * padding
        header_json = base64.urlsafe_b64decode(header_b64)
        return json.loads(header_json)
    except Exception as e:
        raise ValueError(f"Failed to decode JWT header: {e}") from e


def verify_alb_token(token: str, region: str | None = None) -> dict[str, Any]:
    """
    Verify an ALB OIDC JWT and return the claims.

    The token is signed by ALB using ES256. The key ID is in the JWT header,
    and the public key is fetched from ALB's public keys endpoint.

    Args:
        token: The JWT from x-amzn-oidc-data header.
        region: AWS region. Defaults to AWS_DEFAULT_REGION env var.

    Returns:
        Dictionary of JWT claims.

    Raises:
        ValueError: If verification fails.
    """
    if not region:
        region = os.environ.get("AWS_DEFAULT_REGION", "us-east-1")

    # Decode header to get key ID
    header = _decode_jwt_header(token)
    key_id = header.get("kid")
    if not key_id:
        raise ValueError("JWT header missing 'kid' (key ID)")

    # Fetch the public key
    public_key = _fetch_alb_public_key(region, key_id)

    # Verify and decode the JWT
    try:
        claims = jwt_decode(
            token,
            public_key,
            algorithms=["ES256"],
            options={
                "verify_aud": False,  # ALB doesn't set audience
                "verify_iss": False,  # Issuer is ALB URL, not IdP
            },
        )
        return claims
    except InvalidTokenError as e:
        raise ValueError(f"JWT verification failed: {e}") from e


def extract_user_from_claims(claims: dict[str, Any]) -> AuthenticatedUser:
    """
    Extract user information from ALB OIDC claims.

    ALB passes through claims from the IdP. Common Keycloak claims include:
    - sub: Subject (user ID)
    - email: User's email
    - name: Full name
    - preferred_username: Username
    - given_name, family_name: Name parts
    - realm_access.roles: Realm-level roles (Keycloak)
    - resource_access.<client>.roles: Client-level roles (Keycloak)
    - groups: Group memberships (if configured in Keycloak)

    Args:
        claims: JWT claims dictionary.

    Returns:
        AuthenticatedUser with extracted information.
    """
    # Extract roles from Keycloak claim structures
    roles: list[str] = []

    # Realm-level roles (Keycloak) - kept for compatibility
    realm_access = claims.get("realm_access", {})
    if isinstance(realm_access, dict):
        roles.extend(realm_access.get("roles", []))

    # Client-level roles (Keycloak) - prioritize our client (sre-utils)
    resource_access = claims.get("resource_access", {})
    if isinstance(resource_access, dict):
        # First, extract roles from our primary client without prefix
        primary_client = resource_access.get(OIDC_CLIENT_ID, {})
        if isinstance(primary_client, dict):
            roles.extend(primary_client.get("roles", []))

        # Also include roles from other clients with prefix (for completeness)
        for client_name, client_access in resource_access.items():
            if client_name == OIDC_CLIENT_ID:
                continue  # Already added without prefix
            if isinstance(client_access, dict):
                client_roles = client_access.get("roles", [])
                roles.extend(f"{client_name}:{role}" for role in client_roles)

    # Direct roles claim (some IdPs)
    direct_roles = claims.get("roles", [])
    if isinstance(direct_roles, list):
        roles.extend(direct_roles)

    # Groups claim (Keycloak with group mapper)
    groups = claims.get("groups", [])
    if isinstance(groups, str):
        groups = [groups]
    elif not isinstance(groups, list):
        groups = []

    return AuthenticatedUser(
        subject=claims.get("sub", "unknown"),
        email=claims.get("email"),
        name=claims.get("name"),
        preferred_username=claims.get("preferred_username"),
        given_name=claims.get("given_name"),
        family_name=claims.get("family_name"),
        roles=list(set(roles)),  # Deduplicate
        groups=groups,
        raw_claims=claims,
    )


def get_authenticated_user_from_headers(headers: dict[str, str]) -> AuthenticatedUser | None:
    """
    Extract and verify user from ALB OIDC headers.

    Args:
        headers: Request headers dictionary (case-insensitive keys preferred).

    Returns:
        AuthenticatedUser if authentication succeeds, None if headers missing.

    Raises:
        ValueError: If token verification fails.
    """
    # ALB headers (case-insensitive lookup)
    headers_lower = {k.lower(): v for k, v in headers.items()}

    oidc_data = headers_lower.get("x-amzn-oidc-data")
    if not oidc_data:
        return None

    claims = verify_alb_token(oidc_data)
    return extract_user_from_claims(claims)


# Streamlit integration helpers

def get_streamlit_headers() -> dict[str, str]:
    """
    Get request headers in Streamlit context.

    Streamlit >= 1.35 exposes headers via st.context.headers.
    Falls back to empty dict for older versions or missing context.
    """
    try:
        import streamlit as st

        # Streamlit 1.35+ has st.context
        if hasattr(st, "context") and hasattr(st.context, "headers"):
            return dict(st.context.headers)

        # Fallback: try experimental headers (older versions)
        if hasattr(st, "experimental_get_query_params"):
            # No direct header access in older versions
            pass

    except Exception:
        pass

    return {}


def get_current_user() -> AuthenticatedUser | None:
    """
    Get the current authenticated user in Streamlit context.

    Returns None if:
    - OIDC is not enabled
    - Headers are not available
    - Token verification fails (logs warning)

    Returns:
        AuthenticatedUser or None.
    """
    import streamlit as st

    if not is_oidc_enabled():
        return None

    headers = get_streamlit_headers()
    if not headers:
        return None

    try:
        return get_authenticated_user_from_headers(headers)
    except ValueError as e:
        st.warning(f"Authentication error: {e}")
        return None


def require_auth() -> AuthenticatedUser:
    """
    Require authentication, stopping the app if not authenticated.

    Use this at the top of pages that require authentication.

    Returns:
        AuthenticatedUser (always, since it stops if not authenticated).
    """
    import streamlit as st

    if not is_oidc_enabled():
        st.info("Authentication is not enabled.")
        st.stop()

    user = get_current_user()
    if user is None:
        st.error("You must be authenticated to access this page.")
        st.stop()

    return user


def has_role(user: AuthenticatedUser, role: str) -> bool:
    """Check if user has a specific role."""
    return role in user.roles


def is_privileged_user(user: AuthenticatedUser | None) -> bool:
    """
    Check if user has admin or power-user privileges.

    Privileged users can access all pages including Technical Components
    and Activity views.

    Returns True if:
    - OIDC is disabled (no auth = full access)
    - User has admin or power-user role
    """
    if not is_oidc_enabled():
        return True  # No auth = full access
    if user is None:
        return False
    return bool(set(user.roles) & PRIVILEGED_ROLES)


def is_viewer_only(user: AuthenticatedUser | None) -> bool:
    """
    Check if user only has viewer role (no admin/power-user).

    Viewers have restricted access - they cannot see Technical Components
    or Activity pages.
    """
    if not is_oidc_enabled():
        return False  # No auth = not restricted
    if user is None:
        return True  # No user = treat as restricted
    # Has viewer role but no privileged roles
    has_viewer = ROLE_VIEWER in user.roles
    has_privileged = bool(set(user.roles) & PRIVILEGED_ROLES)
    return has_viewer and not has_privileged


def get_user_role_display(user: AuthenticatedUser | None) -> str:
    """Get a human-readable role label for the user."""
    if not is_oidc_enabled() or user is None:
        return "—"
    if ROLE_ADMIN in user.roles:
        return "🔑 SRE Admin"
    if ROLE_POWER_USER in user.roles:
        return "⚡ SRE Power User"
    if ROLE_VIEWER in user.roles:
        return "👁️ SRE Viewer"
    return "❓ Unknown"


def has_any_role(user: AuthenticatedUser, roles: list[str]) -> bool:
    """Check if user has any of the specified roles."""
    return bool(set(user.roles) & set(roles))


def has_group(user: AuthenticatedUser, group: str) -> bool:
    """Check if user belongs to a specific group."""
    # Handle Keycloak group paths (e.g., "/admin" or "admin")
    normalized = group.lstrip("/")
    return any(g.lstrip("/") == normalized for g in user.groups)


def has_any_group(user: AuthenticatedUser, groups: list[str]) -> bool:
    """Check if user belongs to any of the specified groups."""
    normalized = {g.lstrip("/") for g in groups}
    user_groups = {g.lstrip("/") for g in user.groups}
    return bool(user_groups & normalized)
