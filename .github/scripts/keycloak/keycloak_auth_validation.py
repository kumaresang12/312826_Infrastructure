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
from datetime import datetime, timezone
from pathlib import Path

# Ensure shared utilities are importable when run from GitHub Actions
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import json  # noqa: E402  # pylint: disable=wrong-import-position
import os  # noqa: E402  # pylint: disable=wrong-import-position
from typing import Any, Dict, Final, Optional, Tuple  # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError  # noqa: E402  # pylint: disable=wrong-import-position
from urllib.parse import urlencode  # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import Request, urlopen  # noqa: E402  # pylint: disable=wrong-import-position

import jwt  # type: ignore[import]  # noqa: E402  # pylint: disable=wrong-import-position
from jwt import (  # type: ignore[import]  # noqa: E402  # pylint: disable=wrong-import-position
    InvalidTokenError,
    PyJWK,
)

from utilities.utility import mask_sensitive_data  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.sanity_base import SanityBase  # noqa: E402  # pylint: disable=wrong-import-position,import-error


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

_base: SanityBase = SanityBase(COMPONENT_NAME, KEYCLOAK_BASE_URL)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def _epoch_claim_to_iso8601(value: Any) -> str:
    """Helper function: Convert numeric JWT epoch claim to UTC ISO-8601 string for logging."""
    if isinstance(value, (int, float)):
        try:
            return datetime.fromtimestamp(value, tz=timezone.utc).isoformat()
        except (OSError, OverflowError, ValueError):
            return "invalid-epoch"
    return "n/a"


def _http_get_json(url: str, function_name: str = "FunctionNameNotSpecified") -> Dict[str, Any]:
    """Helper function to perform a GET request and parse JSON response.

    Note: Any HTTP error body is passed through mask_sensitive_data before logging.

    :param url: The URL to fetch via GET
    :param function_name: Name of the calling function for logging context

    :return: Parsed JSON response as a dictionary
    """
    logger.debug("HTTP GET %s", url)
    req = Request(url, method="GET")
    try:
        with urlopen(req, timeout=KEYCLOAK_CONNECTION_TIMEOUT) as resp:
            status_code = resp.status
            body = resp.read().decode("utf-8")
        if status_code != 200:
            logger.error(
                "--> %s request to %s returned non-200 status: %d",
                COMPONENT_NAME_FRIENDLY,
                url,
                status_code,
            )
            masked_body = mask_sensitive_data(body)
            logger.debug("Response body (masked): %s", masked_body)
            raise RuntimeError(f"{function_name} returned non-200 status: {status_code}")
        return json.loads(body)
    except HTTPError as e:
        logger.error("--> %s HTTPError during %s: %s", COMPONENT_NAME_FRIENDLY, function_name, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details (masked): %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        raise
    except URLError as e:
        logger.error("--> %s URLError during %s: %s", COMPONENT_NAME_FRIENDLY, function_name, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        raise
    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s error during %s: %s", COMPONENT_NAME_FRIENDLY, function_name, e)
        logger.debug("Traceback details:", exc_info=True)
        raise


def check_oidc_discovery() -> Tuple[Optional[Dict[str, Any]], Optional[str], Optional[str], Optional[str]]:
    """Step A: OIDC discovery for the configured realm.
    
    :return: Tuple of (discovery_data, issuer, token_endpoint, jwks_uri) or (None, None, None, None) on failure
    """
    function_name = "OIDC Discovery"
    discovery_url = f"{REALM_BASE_URL}/.well-known/openid-configuration"

    logger.info(
        "===> [%s] Fetching OpenID Connect configuration from %s <===",
        function_name,
        discovery_url,
    )

    try:
        data = _http_get_json(discovery_url, function_name)
        required_fields = ["issuer", "token_endpoint", "jwks_uri"]
        missing = [f for f in required_fields if f not in data]

        if missing:
            logger.error(
                "--> %s configuration missing required fields: %s",
                COMPONENT_NAME_FRIENDLY,
                missing,
            )
            results.add_failed(function_name, f"OIDC configuration missing fields: {missing}")
            return None, None, None, None

        issuer = data["issuer"]
        token_endpoint = data["token_endpoint"]
        jwks_uri = data["jwks_uri"]
        introspection_endpoint = data.get("introspection_endpoint")

        logger.debug("%s issuer: %s", COMPONENT_NAME_FRIENDLY, issuer)
        logger.debug("%s token endpoint: %s", COMPONENT_NAME_FRIENDLY, token_endpoint)
        logger.debug("%s JWKS URI: %s", COMPONENT_NAME_FRIENDLY, jwks_uri)
        if introspection_endpoint:
            logger.debug("%s introspection endpoint: %s", COMPONENT_NAME_FRIENDLY, introspection_endpoint)

        results.add_passed(function_name)
        return data, issuer, token_endpoint, jwks_uri
    except Exception as e:  # noqa: BLE001
        results.add_failed(function_name, f"{type(e).__name__}: {e}")
        return None, None, None, None


def acquire_access_token(token_endpoint: str) -> Optional[str]:
    """Step B: Acquire access token using client_credentials.
    
    :param token_endpoint: The token endpoint URL obtained from OIDC discovery

    :return: Access token string on success, or None on failure
    """
    function_name = "Token Acquisition"

    if not KEYCLOAK_CLIENT_ID or not KEYCLOAK_CLIENT_SECRET:
        msg = "KEYCLOAK_CLIENT_ID and KEYCLOAK_CLIENT_SECRET must be set for client_credentials flow"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, msg)
        results.add_failed(function_name, msg)
        return None

    logger.info(
        "===> [%s] Requesting access token via client_credentials at %s <===",
        function_name,
        token_endpoint,
    )

    data = {
        "grant_type": "client_credentials",
        "client_id": KEYCLOAK_CLIENT_ID,
        "client_secret": KEYCLOAK_CLIENT_SECRET,
    }
    body_bytes = urlencode(data).encode("utf-8")
    req = Request(
        token_endpoint,
        data=body_bytes,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )

    try:
        with urlopen(req, timeout=KEYCLOAK_CONNECTION_TIMEOUT) as resp:
            status_code = resp.status
            body = resp.read().decode("utf-8")
        if status_code != 200:
            logger.error(
                "--> %s token endpoint returned non-200 status: %d",
                COMPONENT_NAME_FRIENDLY,
                status_code,
            )
            masked_body = mask_sensitive_data(body)
            logger.debug("Response body (masked): %s", masked_body)
            results.add_failed(function_name, f"token endpoint returned non-200 status: {status_code}")
            return None

        try:
            payload = json.loads(body)
        except json.JSONDecodeError as e:
            logger.error("--> %s token response JSON decode error: %s", COMPONENT_NAME_FRIENDLY, e)
            results.add_failed(function_name, f"JSONDecodeError: {e}")
            return None

        access_token = payload.get("access_token")
        if not access_token:
            logger.error("--> %s token response missing 'access_token'", COMPONENT_NAME_FRIENDLY)
            results.add_failed(function_name, "token response missing 'access_token'")
            return None

        logger.debug(
            "%s received access token (length=%d characters)",
            COMPONENT_NAME_FRIENDLY,
            len(access_token),
        )
        results.add_passed(function_name)
        return access_token

    except HTTPError as e:
        logger.error("--> %s token request failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details (masked): %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"HTTPError: {e}")
    except URLError as e:
        logger.error("--> %s token request failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"URLError: {e.reason}")
    except (OSError, ValueError) as e:
        logger.error(
            "--> %s token request failed with %s: %s",
            COMPONENT_NAME_FRIENDLY,
            type(e).__name__,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"{type(e).__name__}: {e}")

    return None


def fetch_jwks(jwks_uri: str) -> Optional[Dict[str, Any]]:
    """Step C: Fetch JWKS document.
    
    :param jwks_uri: The JWKS URI obtained from OIDC discovery

    :return: Parsed JWKS document as a dictionary on success, or None on failure
    """
    function_name = "JWKS Fetch"
    logger.info(
        "===> [%s] Fetching JWKS from %s <===",
        function_name,
        jwks_uri,
    )

    try:
        data = _http_get_json(jwks_uri, function_name)
        if "keys" not in data or not isinstance(data["keys"], list) or not data["keys"]:
            logger.error(
                "--> %s JWKS document has no 'keys' entries",
                COMPONENT_NAME_FRIENDLY,
            )
            results.add_failed(function_name, "JWKS document missing 'keys'")
            return None

        logger.debug("%s JWKS contains %d keys", COMPONENT_NAME_FRIENDLY, len(data["keys"]))
        results.add_passed(function_name)
        return data
    except Exception as e:  # noqa: BLE001
        results.add_failed(function_name, f"{type(e).__name__}: {e}")
        return None


def _select_jwk_for_token(access_token: str, jwks: Dict[str, Any]) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
    """Helper function:
       Select appropriate JWK for the given token based on its 'kid' and 'alg'.
       
    :param access_token: The JWT access token string
    :param jwks: The JWKS document dictionary containing public keys
    
    :return: Tuple of (selected_jwk, alg) or (None, None) if selection fails
    """
    try:
        header = jwt.get_unverified_header(access_token)
    except Exception as e:  # noqa: BLE001
        logger.error(
            "--> %s failed to parse JWT header for key selection: %s",
            COMPONENT_NAME_FRIENDLY,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        return None, None

    kid = header.get("kid")
    alg = header.get("alg")

    keys = jwks.get("keys") or []
    selected = None

    if kid:
        for key in keys:
            if key.get("kid") == kid:
                selected = key
                break

    if selected is None and keys:
        # Fallback to first key if kid not found
        selected = keys[0]

    if not selected:
        logger.error("--> %s could not select a JWK for token", COMPONENT_NAME_FRIENDLY)
        return None, None

    return selected, alg


def validate_jwt_offline(
    access_token: str,
    issuer: str,
    jwks: Dict[str, Any],
) -> bool:
    """Step D: Offline JWT verification using JWKS.

    - Verifies signature using PyJWK (supports RS/ES key types)
    - Verifies issuer and expiration (with small leeway)
    - Optionally verifies audience if KEYCLOAK_EXPECTED_AUD is set

    :param access_token: The JWT access token string to validate
    :param issuer: The expected issuer string from OIDC discovery
    :param jwks: The JWKS document dictionary containing public keys

    :return: True if validation succeeds, False if it fails
    """
    function_name = "JWT Validation"
    logger.info("===> [%s] Validating access token offline <===", function_name)

    jwk, alg = _select_jwk_for_token(access_token, jwks)
    if jwk is None:
        results.add_failed(function_name, "Unable to select JWK for token")
        return False

    # If the token header doesn't specify an alg, try to get it from the JWK itself (some Keycloak versions do this).
    if not alg:
        alg = jwk.get("alg", "RS256")

    # "none" algorithm is not supported for signed tokens and should be rejected.
    if str(alg).strip().lower() == "none":
        msg = '"none" is not a supported signature algorithm'
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, msg)
        results.add_failed(function_name, msg)
        return False

    try:
        pyjwk = PyJWK.from_dict(jwk, algorithm=alg)
    except Exception as e:  # noqa: BLE001
        logger.error(
            "--> %s failed to construct public key from JWK: %s",
            COMPONENT_NAME_FRIENDLY,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"JWK error: {e}")
        return False

    verify_aud: bool = bool(KEYCLOAK_EXPECTED_AUD and KEYCLOAK_EXPECTED_AUD.strip())

    options = {
        "verify_signature": True,
        "verify_exp": True,
        "verify_iss": True,
        "verify_aud": verify_aud,
    }

    try:
        payload = jwt.decode(
            access_token,
            key=pyjwk,
            algorithms=[alg],
            issuer=issuer,
            audience=KEYCLOAK_EXPECTED_AUD if verify_aud else None,
            options=options,
            leeway=30,
        )

        iat = payload.get("iat")
        exp = payload.get("exp")
        iat_iso = _epoch_claim_to_iso8601(iat)
        exp_iso = _epoch_claim_to_iso8601(exp)

        logger.debug(
            "JWT decoded successfully: sub=%s, azp=%s, aud=%s, iss=%s, exp=%s (%s), iat=%s (%s), scope=%s",
            payload.get("sub"),
            payload.get("azp"),
            payload.get("aud"),
            payload.get("iss"),
            exp,
            exp_iso,
            iat,
            iat_iso,
            payload.get("scope"),
        )
    except InvalidTokenError as e:
        logger.error("--> %s JWT validation failed: %s", COMPONENT_NAME_FRIENDLY, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"InvalidTokenError: {e}")
        return False
    except Exception as e:  # noqa: BLE001
        logger.error(
            "--> %s unexpected error during JWT validation: %s",
            COMPONENT_NAME_FRIENDLY,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"{type(e).__name__}: {e}")
        return False

    # jwt.decode already verified iss, exp (with leeway), and optionally aud.
    # No need to re-check — PyJWT raises InvalidTokenError on any mismatch.
    logger.debug(
        "%s JWT validation succeeded (claims verified: iss, exp%s)",
        COMPONENT_NAME_FRIENDLY,
        ", aud" if verify_aud else "",
    )
    results.add_passed(function_name)
    return True


def introspect_token(introspection_endpoint: str, access_token: str) -> None:
    """Step E: Optional introspection if enabled.
    
    :param introspection_endpoint: The introspection endpoint URL from OIDC discovery
    :param access_token: The JWT access token string to introspect
    """
    function_name = "Introspection"

    if not KEYCLOAK_ENABLE_INTROSPECTION:
        logger.info("===> [%s] Introspection disabled via KEYCLOAK_ENABLE_INTROSPECTION <===", function_name)
        results.add_skipped(function_name, "introspection disabled via KEYCLOAK_ENABLE_INTROSPECTION")
        return

    if not introspection_endpoint:
        msg = "Introspection endpoint not provided in discovery document"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, msg)
        results.add_failed(function_name, msg)
        return

    logger.info(
        "===> [%s] Introspecting access token at %s <===",
        function_name,
        introspection_endpoint,
    )

    data = {
        "token": access_token,
        "token_type_hint": "access_token",
        "client_id": KEYCLOAK_CLIENT_ID or "",
        "client_secret": KEYCLOAK_CLIENT_SECRET or "",
    }
    body_bytes = urlencode(data).encode("utf-8")
    req = Request(
        introspection_endpoint,
        data=body_bytes,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )

    try:
        with urlopen(req, timeout=KEYCLOAK_CONNECTION_TIMEOUT) as resp:
            status_code = resp.status
            body = resp.read().decode("utf-8")

        if status_code != 200:
            logger.error(
                "--> %s introspection endpoint returned non-200 status: %d",
                COMPONENT_NAME_FRIENDLY,
                status_code,
            )
            masked_body = mask_sensitive_data(body)
            logger.debug("Response body (masked): %s", masked_body)
            results.add_failed(function_name, f"introspection endpoint returned non-200 status: {status_code}")
            return

        try:
            payload = json.loads(body)
        except json.JSONDecodeError as e:
            logger.error("--> %s introspection response JSON decode error: %s", COMPONENT_NAME_FRIENDLY, e)
            results.add_failed(function_name, f"JSONDecodeError: {e}")
            return

        active = payload.get("active", False)
        if not active:
            logger.error("--> %s introspection reports token as inactive", COMPONENT_NAME_FRIENDLY)
            results.add_failed(function_name, "introspection active=false")
            return

        logger.debug("%s introspection indicates token is active", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name)

    except HTTPError as e:
        logger.error("--> %s introspection failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details (masked): %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"HTTPError: {e}")
    except URLError as e:
        logger.error("--> %s introspection failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"URLError: {e.reason}")
    except (OSError, ValueError) as e:
        logger.error(
            "--> %s introspection failed with %s: %s",
            COMPONENT_NAME_FRIENDLY,
            type(e).__name__,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"{type(e).__name__}: {e}")


def keycloak_auth_validation_main() -> None:
    """Main function executing all Keycloak auth validation steps."""
    _base.context_info()

    discovery_data, issuer, token_endpoint, jwks_uri = check_oidc_discovery()
    if not discovery_data or not issuer or not token_endpoint or not jwks_uri:
        # Required step failed; stop early
        results.print_results()
        return

    access_token = acquire_access_token(token_endpoint)
    if not access_token:
        results.print_results()
        return

    jwks = fetch_jwks(jwks_uri)
    if not jwks:
        results.print_results()
        return

    if not validate_jwt_offline(access_token, issuer, jwks):
        results.print_results()
        return

    introspection_endpoint = discovery_data.get("introspection_endpoint")
    introspect_token(introspection_endpoint or "", access_token)

    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(keycloak_auth_validation_main))
