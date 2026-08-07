"""Keycloak Auth Validation Script

Validates JWT correctness for a Keycloak confidential client using:
- OIDC discovery
- Client credentials token acquisition
- JWKS-based offline JWT verification
- Optional token introspection

This script is designed to be used from GitHub Actions and locally.
It follows the shared sanity script patterns:
- SanityBase for logging and environment context
- TestResult for recording sub-checks and exit codes
- mask_sensitive_data to ensure sensitive data is never logged
"""

import sys
from pathlib import Path

# Ensure shared utilities are importable when run from GitHub Actions
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import os  # noqa: E402  # pylint: disable=wrong-import-position
from typing import Any, Dict, Final, Optional, Tuple  # noqa: E402  # pylint: disable=wrong-import-position

from utilities.sanity_base import SanityBase  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from keycloak.keycloak_helpers import (  # noqa: E402  # pylint: disable=wrong-import-position,import-error
    helper_acquire_access_token_client_credentials,
    helper_check_oidc_discovery,
    helper_fetch_jwks,
    helper_introspect_token,
    helper_validate_jwt_offline,
)


COMPONENT_NAME: Final[str] = "keycloak-auth"

# Environment configuration ----------------------------------------------------

KEYCLOAK_ENDPOINT: Final[str] = os.getenv("KEYCLOAK_ENDPOINT", "http://127.0.0.1:8080")
KEYCLOAK_CONTEXT_PATH: Final[str] = os.getenv("KEYCLOAK_CONTEXT_PATH", "/keycloak")
KEYCLOAK_REALM: Final[str] = os.getenv("KEYCLOAK_REALM", "riai-sec")
KEYCLOAK_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("KEYCLOAK_CONNECTION_TIMEOUT", "15"))

KEYCLOAK_CLIENT_ID: Final[Optional[str]] = os.getenv("KEYCLOAK_CLIENT_ID")
KEYCLOAK_CLIENT_SECRET: Final[Optional[str]] = os.getenv("KEYCLOAK_CLIENT_SECRET")
KEYCLOAK_EXPECTED_AUD: Final[Optional[str]] = os.getenv("KEYCLOAK_EXPECTED_AUD")
KEYCLOAK_ENABLE_INTROSPECTION: Final[bool] = os.getenv("KEYCLOAK_ENABLE_INTROSPECTION", "false").lower() == "true"

KEYCLOAK_BASE_URL: Final[str] = (
    KEYCLOAK_ENDPOINT.rstrip("/") + ("" if KEYCLOAK_CONTEXT_PATH == "/" else KEYCLOAK_CONTEXT_PATH.rstrip("/"))
)
REALM_BASE_URL: Final[str] = f"{KEYCLOAK_BASE_URL}/realms/{KEYCLOAK_REALM}"
DISCOVERY_URL: Final[str] = f"{REALM_BASE_URL}/.well-known/openid-configuration"

_base: SanityBase = SanityBase(COMPONENT_NAME, KEYCLOAK_BASE_URL)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def check_oidc_discovery(discovery_url: str) -> Tuple[Optional[Dict[str, Any]], Optional[str], Optional[str], Optional[str]]:
    """Step A: OIDC discovery for the configured realm.

    Fetches the OpenID Connect discovery document and extracts the minimum
    endpoints and identifiers required by subsequent validation steps.

    Args:
        discovery_url:
            Fully qualified OIDC discovery URL.

    Returns:
        Tuple with these elements in order:
        - discovery_data:
            Full discovery JSON document. Later used to read
            introspection_endpoint for optional token introspection.
        - issuer:
            Expected issuer claim for JWT validation.
            Passed to validate_jwt_offline for iss claim verification.
        - token_endpoint:
            Endpoint to request an access token via client_credentials.
            Passed to acquire_access_token.
        - jwks_uri:
            URL to fetch the JWKS (public signing keys) used to verify
            JWT signatures offline. Passed to fetch_jwks.

        On failure, returns (None, None, None, None).
    """
    return helper_check_oidc_discovery(
        discovery_url,
        KEYCLOAK_CONNECTION_TIMEOUT,
        logger,
        results,
        COMPONENT_NAME_FRIENDLY,
    )


def acquire_access_token(token_endpoint: str) -> Optional[str]:
    """Step B: Acquire access token using client_credentials.

    Args:
        token_endpoint:
            Token endpoint URL obtained from OIDC discovery
            (returned by check_oidc_discovery).

    Returns:
        Access token string on success.
        This value is used by:
        - validate_jwt_offline for offline signature and claim validation.
        - introspect_token (optional step) as the token under inspection.

        Returns None on failure, causing keycloak_auth_validation_main
        to stop early and print current results.
    """
    return helper_acquire_access_token_client_credentials(
        token_endpoint,
        KEYCLOAK_CLIENT_ID,
        KEYCLOAK_CLIENT_SECRET,
        KEYCLOAK_CONNECTION_TIMEOUT,
        logger,
        results,
        COMPONENT_NAME_FRIENDLY,
    )


def fetch_jwks(jwks_uri: str) -> Optional[Dict[str, Any]]:
    """Step C: Fetch JWKS document.

    Args:
        jwks_uri:
            JWKS URI obtained from OIDC discovery
            (returned by check_oidc_discovery).

    Returns:
        Parsed JWKS document dictionary on success.
        This value is passed to validate_jwt_offline, where a matching
        key is selected by kid/alg to verify the JWT signature.

        Returns None on failure, causing keycloak_auth_validation_main
        to stop early and print current results.
    """
    return helper_fetch_jwks(
        jwks_uri,
        KEYCLOAK_CONNECTION_TIMEOUT,
        logger,
        results,
        COMPONENT_NAME_FRIENDLY,
    )


def validate_jwt_offline(
    access_token: str,
    issuer: str,
    jwks: Dict[str, Any],
) -> bool:
    """Step D: Offline JWT verification using JWKS.

    - Verifies signature using PyJWK (supports RS/ES key types)
    - Verifies issuer and expiration (with small leeway)
    - Optionally verifies audience if KEYCLOAK_EXPECTED_AUD is set

    Args:
        access_token:
            JWT access token string returned by acquire_access_token.
        issuer:
            Expected issuer string from OIDC discovery
            (returned by check_oidc_discovery).
        jwks:
            JWKS document dictionary returned by fetch_jwks.

    Returns:
        True when offline JWT validation succeeds.
        keycloak_auth_validation_main then continues with optional
        introspection.

        False when validation fails.
        keycloak_auth_validation_main stops early and prints results.
    """
    return helper_validate_jwt_offline(
        access_token,
        issuer,
        jwks,
        KEYCLOAK_EXPECTED_AUD,
        logger,
        results,
        COMPONENT_NAME_FRIENDLY,
    )


def introspect_token(introspection_endpoint: str, access_token: str) -> None:
    """Step E: Optional introspection if enabled.

    Args:
        introspection_endpoint:
            Introspection endpoint URL from OIDC discovery
            (discovery_data["introspection_endpoint"]).
        access_token:
            JWT access token string returned by acquire_access_token.

    Returns:
        None.
        Result state is recorded via results.add_passed / add_failed /
        add_skipped under the "Introspection" step.
    """
    helper_introspect_token(
        introspection_endpoint,
        access_token,
        KEYCLOAK_ENABLE_INTROSPECTION,
        KEYCLOAK_CLIENT_ID,
        KEYCLOAK_CLIENT_SECRET,
        KEYCLOAK_CONNECTION_TIMEOUT,
        logger,
        results,
        COMPONENT_NAME_FRIENDLY,
    )


def keycloak_auth_validation_main() -> None:
    """Run Keycloak auth validation end-to-end with fail-fast gating.

    Flow:
    1. OIDC discovery (issuer/token_endpoint/jwks_uri)
    2. Access token acquisition (client_credentials)
    3. JWKS retrieval (jwks_uri)
    4. Offline JWT validation (iss, exp, aud, signature)
    5. Optional introspection (introspection_endpoint)

    Returns:
        None.
        Prints aggregated step results and exits with SanityBase-managed
        status code.
    """
    _base.context_info()

    # Step A: OIDC discovery
    discovery_data, issuer, token_endpoint, jwks_uri = check_oidc_discovery(DISCOVERY_URL)
    if not discovery_data or not issuer or not token_endpoint or not jwks_uri:
        # Required step failed; stop early
        results.print_results()
        return

    # Step B: Acquire access token
    access_token = acquire_access_token(token_endpoint)
    if not access_token:
        results.print_results()
        return

    # Step C: Fetch JWKS
    jwks = fetch_jwks(jwks_uri)
    if not jwks:
        results.print_results()
        return

    # Step D: Validate JWT offline
    if not validate_jwt_offline(access_token, issuer, jwks):
        results.print_results()
        return

    # Step E: Optional introspection
    introspection_endpoint = discovery_data.get("introspection_endpoint")
    introspect_token(introspection_endpoint or "", access_token)

    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(keycloak_auth_validation_main))
