"""Keycloak auth flow simulation script.

Simulates a common sequence against one realm:
0. OIDC discovery (.well-known)
1. Initial user authentication (password grant)
2. Access token refresh (refresh_token grant)
3. Access token exchange for one or more target audiences

This script uses local setup for:
- Python logging (console + file handlers)
- TestResult for pass/fail outcome handling
"""

import sys
from pathlib import Path

# Ensure shared utilities are importable when run from GitHub Actions or locally.
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import os  # noqa: E402  # pylint: disable=wrong-import-position
import logging  # noqa: E402  # pylint: disable=wrong-import-position
import time  # noqa: E402  # pylint: disable=wrong-import-position
from concurrent.futures import ThreadPoolExecutor, as_completed  # noqa: E402  # pylint: disable=wrong-import-position
from threading import Lock  # noqa: E402  # pylint: disable=wrong-import-position
from typing import Any, Final  # noqa: E402  # pylint: disable=wrong-import-position
import jwt  # noqa: E402  # pylint: disable=wrong-import-position
from jwt import InvalidTokenError  # noqa: E402  # pylint: disable=wrong-import-position

from utilities.test_result import TestResult  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.utility import log_file  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from keycloak.keycloak_helpers import (  # noqa: E402  # pylint: disable=wrong-import-position,import-error
    helper_check_oidc_discovery,
    helper_http_get_json,
    helper_post_form_json,
    helper_validate_jwt_offline,
)


# ---------------------------------------------------------------------------
# Global configuration
# ---------------------------------------------------------------------------
# Keep values overridable by env vars for safer reuse in CI/local runs.
KEYCLOAK_ENV: Final[str] = os.getenv("ENVIRONMENT_NAME", "devops18")
KEYCLOAK_HOST_DOMAIN: Final[str] = os.getenv("KEYCLOAK_HOST_DOMAIN", "riai-le.accenture.com")
KEYCLOAK_HOST: Final[str] = os.getenv("KEYCLOAK_HOST", f"{KEYCLOAK_ENV}.{KEYCLOAK_HOST_DOMAIN}")
KEYCLOAK_CONTEXT_PATH: Final[str] = os.getenv("KEYCLOAK_CONTEXT_PATH", "/keycloak").rstrip("/")
KEYCLOAK_REALM: Final[str] = os.getenv("KEYCLOAK_REALM", "riai-sec")
REALM_BASE_URL: Final[str] = f"https://{KEYCLOAK_HOST}{KEYCLOAK_CONTEXT_PATH}/realms/{KEYCLOAK_REALM}"
DISCOVERY_URL: Final[str] = f"{REALM_BASE_URL}/.well-known/openid-configuration"
TOKEN_URL: Final[str] = f"{REALM_BASE_URL}/protocol/openid-connect/token"
KEYCLOAK_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("KEYCLOAK_CONNECTION_TIMEOUT", "20"))

# Keycloak client credentials and user authentication - used for obtaining access tokens
KEYCLOAK_CLIENT_ID: Final[str] = os.getenv("KEYCLOAK_CLIENT_ID", "canvas-backend-core")
KEYCLOAK_CLIENT_SECRET: Final[str] = os.getenv("KEYCLOAK_CLIENT_SECRET", "")
KEYCLOAK_USERNAME: Final[str] = os.getenv("KEYCLOAK_USERNAME", "")
KEYCLOAK_PASSWORD: Final[str] = os.getenv("KEYCLOAK_PASSWORD", "")
KEYCLOAK_SCOPE: Final[str] = os.getenv("KEYCLOAK_SCOPE", "openid")
KEYCLOAK_GRANT_TYPE: Final[str] = os.getenv("KEYCLOAK_GRANT_TYPE", "password")
KEYCLOAK_EXPECTED_CLIENT_ID: Final[str] = os.getenv("KEYCLOAK_EXPECTED_CLIENT_ID", KEYCLOAK_CLIENT_ID).strip()

# PerfLoad configuration - used for refresh/exchange load testing
KEYCLOAK_REFRESH_THREAD_COUNTER: Final[int] = int(os.getenv("KEYCLOAK_REFRESH_THREAD_COUNTER", "1"))
KEYCLOAK_REFRESH_REPETITIONS: Final[int] = int(os.getenv("KEYCLOAK_REFRESH_REPETITIONS", "1"))

KEYCLOAK_EXCHANGE_THREAD_COUNTER: Final[int] = int(os.getenv("KEYCLOAK_EXCHANGE_THREAD_COUNTER", "1"))
KEYCLOAK_EXCHANGE_REPETITIONS: Final[int] = int(os.getenv("KEYCLOAK_EXCHANGE_REPETITIONS", "1"))

# PerfLoad configuration - Log progress every N iterations of the refresh/exchange load loops.
KEYCLOAK_PROGRESS_LOG_EVERY: Final[int] = int(os.getenv("KEYCLOAK_PROGRESS_LOG_EVERY", "100"))

# Seconds before expiry to refresh the exchange subject token for continuity checks.
KEYCLOAK_EXCHANGE_REFRESH_BEFORE_EXPIRY_SECONDS: Final[int] = int(
    os.getenv("KEYCLOAK_EXCHANGE_REFRESH_BEFORE_EXPIRY_SECONDS", "30")
)

# Comma-separated env override, defaulting to the requested two audiences.
KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES: Final[list[str]] = [
    value.strip()
    for value in os.getenv(
        "KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES",
        "enterprise-memory-backend-core, control-plane-backend-core",
    ).split(",")
    if value.strip()
]

COMPONENT_NAME: Final[str] = "kc-auth-flow"
COMPONENT_NAME_FRIENDLY: Final[str] = COMPONENT_NAME.upper()

SCRIPT_DIR: Final[Path] = Path(__file__).resolve().parent.parent
LOG_FILE: Final[str] = log_file(component_name=f"{COMPONENT_NAME}_sanity_details", base_dir=SCRIPT_DIR)
SUMMARY_FILE: Final[str] = log_file(component_name=f"{COMPONENT_NAME}_summary", base_dir=SCRIPT_DIR)

logger = logging.getLogger(COMPONENT_NAME)
logger.setLevel(logging.DEBUG)
logger.propagate = False


def _configure_utf8_console_streams() -> None:
    """Prefer UTF-8 for console output streams when runtime supports reconfigure."""
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, "reconfigure", None)
        if callable(reconfigure):
            try:
                reconfigure(encoding="utf-8")
            except (ValueError, OSError):
                # Keep existing stream encoding if UTF-8 cannot be applied.
                continue

for handler in list(logger.handlers):
    logger.removeHandler(handler)
    handler.close()

_configure_utf8_console_streams()

default_formatter = logging.Formatter(
    "%(asctime)s %(name)s %(levelname)s  %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)

console_handler = logging.StreamHandler()
console_handler.setLevel(logging.DEBUG)
console_handler.setFormatter(default_formatter)
logger.addHandler(console_handler)

full_log_handler = logging.FileHandler(LOG_FILE, encoding="utf-8")
full_log_handler.setLevel(logging.DEBUG)
full_log_handler.setFormatter(default_formatter)
logger.addHandler(full_log_handler)

summary_handler = logging.FileHandler(SUMMARY_FILE, encoding="utf-8")
summary_handler.setLevel(logging.INFO)
summary_handler.setFormatter(logging.Formatter("%(message)s"))
logger.addHandler(summary_handler)

results = TestResult(COMPONENT_NAME, COMPONENT_NAME_FRIENDLY, TOKEN_URL)

# Captured from the first successful access token and reused for continuity checks.
INITIAL_TOKEN_SUBJECT: dict[str, str | None] = {"value": None}

# Performance counters (milliseconds) for load-test request timing.
PERF_COUNTERS: dict[str, dict[str, float]] = {
    "refresh_token_load": {"threads": 0.0, "count": 0.0, "total_ms": 0.0, "min_ms": 0.0, "max_ms": 0.0, "avg_ms": 0.0},
    "exchange_token_load": {"threads": 0.0, "count": 0.0, "total_ms": 0.0, "min_ms": 0.0, "max_ms": 0.0, "avg_ms": 0.0},
}
PERF_COUNTERS_LOCK = Lock()


def _merge_perf_counter(counter_name: str, local_count: int, local_total_ms: float, local_min_ms: float, local_max_ms: float) -> None:
    """Merge local perf stats into a global counter using one lock acquisition."""
    if local_count <= 0:
        return

    bucket = PERF_COUNTERS.get(counter_name)
    if not bucket:
        return

    with PERF_COUNTERS_LOCK:
        bucket["threads"] += 1.0
        global_count = int(bucket["count"])
        bucket["count"] = float(global_count + local_count)
        bucket["total_ms"] += local_total_ms

        if global_count == 0:
            bucket["min_ms"] = local_min_ms
            bucket["max_ms"] = local_max_ms
        else:
            bucket["min_ms"] = min(bucket["min_ms"], local_min_ms)
            bucket["max_ms"] = max(bucket["max_ms"], local_max_ms)

        bucket["avg_ms"] = bucket["total_ms"] / bucket["count"]


def _log_perf_counters() -> None:
    """Log aggregate timing counters for refresh/exchange load requests."""
    logger.info("=== Refresh/Exchange Perf Summary ===")

    for counter_name, label in [
        ("refresh_token_load", "Refresh Token (load loop)"),
        ("exchange_token_load", "Exchange Token (load loop)"),
    ]:
        bucket = PERF_COUNTERS[counter_name]
        threads = int(bucket["threads"])
        count = int(bucket["count"])
        if count == 0:
            logger.info("Perf [%s]: threads=%d count=0", label, threads)
            continue

        total_ms = bucket["total_ms"]
        logger.info(
            "Perf [%s]: threads=%d count=%d total_ms=%.2f avg_ms=%.2f min_ms=%.2f max_ms=%.2f",
            label,
            threads,
            count,
            total_ms,
            bucket["avg_ms"],
            bucket["min_ms"],
            bucket["max_ms"],
        )


def _extract_token_exp_epoch(access_token: str) -> int | None:
    """Extract token exp (unix epoch seconds) from an access token without signature checks."""
    token_value = str(access_token).strip()
    if not token_value:
        return None

    try:
        payload = jwt.decode(
            token_value,
            options={
                "verify_signature": False,
                "verify_exp": False,
                "verify_iss": False,
                "verify_aud": False,
            },
        )
    except (InvalidTokenError, TypeError, ValueError, KeyError):
        return None

    exp_value = payload.get("exp")
    if isinstance(exp_value, int):
        return exp_value
    if isinstance(exp_value, float):
        return int(exp_value)
    if isinstance(exp_value, str):
        try:
            return int(exp_value)
        except ValueError:
            return None
    return None


def _refresh_exchange_subject_token(
    refresh_token_value: str,
    token_url: str,
    function_name: str,
    test_case: str,
) -> tuple[str, str] | None:
    """Refresh exchange subject token without affecting exchange perf measurements."""
    payload = _post_form(
        token_url,
        {
            "grant_type": "refresh_token",
            "client_id": KEYCLOAK_CLIENT_ID,
            "client_secret": KEYCLOAK_CLIENT_SECRET,
            "refresh_token": refresh_token_value,
            "scope": KEYCLOAK_SCOPE,
        },
        f"{function_name} Pre-Expiry Refresh",
        None,
    )
    if not payload:
        message = "Failed to refresh exchange subject token before expiry"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    refreshed_access_token = str(payload.get("access_token", "")).strip()
    if not refreshed_access_token:
        message = "Refresh response missing access_token while renewing exchange subject token"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    refreshed_refresh_token = str(payload.get("refresh_token", "")).strip() or refresh_token_value
    return refreshed_access_token, refreshed_refresh_token


def check_oidc_discovery(
    discovery_url: str = DISCOVERY_URL,
    test_case: str = "KC-AUTH-00A",
) -> tuple[str, str, str] | None:
    """Run OIDC discovery and return issuer/token/jwks endpoints.

    Args:
        discovery_url: Full OIDC discovery endpoint URL.
        test_case: Test case identifier used in logs and test results.

    Returns:
        Tuple of (issuer, token_endpoint, jwks_uri) on success; otherwise None.
    """
    discovery_data, issuer, token_endpoint, jwks_uri = helper_check_oidc_discovery(
        discovery_url,
        KEYCLOAK_CONNECTION_TIMEOUT,
        logger,
        results,
        COMPONENT_NAME_FRIENDLY,
        test_case=test_case,
    )
    if not discovery_data or not issuer or not token_endpoint or not jwks_uri:
        return None

    return issuer, token_endpoint, jwks_uri


def _post_form(
    token_url: str,
    form_data: dict[str, str],
    function_name: str,
    test_case: str | None = None,
) -> dict[str, Any] | None:
    """Send a form-encoded token request and parse the JSON response.

    Args:
        token_url: Full Keycloak token endpoint URL.
        form_data: Form fields sent as application/x-www-form-urlencoded.
        function_name: Logical step name used for result recording.
        test_case: Optional test case identifier used in logs and test results.

    Returns:
        Parsed JSON response as a dictionary on success; otherwise None.
    """
    try:
        return helper_post_form_json(
            token_url,
            form_data,
            KEYCLOAK_CONNECTION_TIMEOUT,
            logger,
            COMPONENT_NAME_FRIENDLY,
            function_name,
        )
    except (OSError, ValueError, RuntimeError) as exc:
        if test_case:
            results.add_failed(function_name, f"{type(exc).__name__}: {exc}", test_case=test_case)
        else:
            results.add_failed(function_name, f"{type(exc).__name__}: {exc}")
        return None


def validate_token_endpoint_match(
    discovered_token_endpoint: str,
    expected_token_endpoint: str = TOKEN_URL,
    test_case: str = "KC-AUTH-00C",
) -> bool:
    """Validate that discovered token_endpoint matches the locally built URL.

    Args:
        discovered_token_endpoint: token_endpoint returned by OIDC discovery.
        expected_token_endpoint: Locally built token endpoint URL.
        test_case: Test case identifier used in logs and test results.

    Returns:
        True when endpoints match; otherwise False.
    """
    function_name = "OIDC Token Endpoint Match"
    discovered_normalized = discovered_token_endpoint.strip().rstrip("/")
    expected_normalized = expected_token_endpoint.strip().rstrip("/")

    logger.info(
        "===> [%s] [%s] Comparing discovered and expected token_endpoint (discovered=%s, expected=%s) <===",
        test_case,
        function_name,
        discovered_normalized,
        expected_normalized,
    )

    if discovered_normalized != expected_normalized:
        message = (
            f"Discovered token_endpoint does not match expected URL: "
            f"discovered={discovered_normalized}; expected={expected_normalized}"
        )
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return False

    results.add_passed(
        function_name,
        f"Discovered token_endpoint matches expected URL={expected_normalized}",
        test_case=test_case,
    )
    return True


def extract_jwks_key_map(
    jwks_uri: str,
    test_case: str = "KC-AUTH-00B",
) -> tuple[dict[str, dict[str, Any]], list[str]] | None:
    """Fetch JWKS and extract a kid->key dictionary.

    Args:
        jwks_uri: JWKS endpoint URL from OIDC discovery.
        test_case: Test case identifier used in logs and test results.

    Returns:
        Tuple of (key_map, duplicate_kids). key_map is a dictionary of
        kid->JWK. duplicate_kids contains all duplicate kid values detected.
        Returns None when extraction fails.
    """
    function_name = "JWKS Key Map Extraction"
    logger.info("===> [%s] [%s] Extracting kid->key map from %s <===", test_case, function_name, jwks_uri)

    try:
        payload = helper_http_get_json(
            jwks_uri,
            KEYCLOAK_CONNECTION_TIMEOUT,
            logger,
            COMPONENT_NAME_FRIENDLY,
            function_name,
        )
    except (OSError, ValueError, RuntimeError) as exc:
        results.add_failed(function_name, f"{type(exc).__name__}: {exc}", test_case=test_case)
        return None

    keys = payload.get("keys")
    if not isinstance(keys, list) or not keys:
        message = "JWKS payload missing non-empty 'keys' list"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    key_map: dict[str, dict[str, Any]] = {}
    duplicate_kids: list[str] = []
    missing_kid_count = 0

    for key_entry in keys:
        if not isinstance(key_entry, dict):
            continue

        kid_value = str(key_entry.get("kid", "")).strip()
        if not kid_value:
            missing_kid_count += 1
            continue

        if kid_value in key_map:
            duplicate_kids.append(kid_value)

        key_map[kid_value] = key_entry

    if not key_map:
        message = "No usable JWK entries with non-empty kid found"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    unique_duplicates = sorted(set(duplicate_kids))
    logger.info(
        "JWKS extraction summary: total_keys=%d, usable_kids=%d, duplicate_kids=%d, missing_kid=%d",
        len(keys),
        len(key_map),
        len(unique_duplicates),
        missing_kid_count,
    )

    results.add_passed(
        function_name,
        (
            f"Extracted kid->key map: total_keys={len(keys)}; usable_kids={len(key_map)}; "
            f"duplicate_kids={unique_duplicates if unique_duplicates else '[]'}; missing_kid={missing_kid_count}"
        ),
        test_case=test_case,
    )
    return key_map, unique_duplicates


def initial_auth(
    token_url: str = TOKEN_URL,
    test_case: str = "KC-AUTH-01A",
    check_label: str | None = None,
) -> dict[str, Any] | None:
    """Run initial password authentication.

    Args:
        token_url: Full Keycloak token endpoint URL.
        test_case: Test case identifier used in logs and test results.
        check_label: Optional suffix used to disambiguate check names in summaries.

    Returns:
        Token payload dictionary with at least access_token and refresh_token
        on success; otherwise None.
    """
    function_name = "Initial Auth"
    if check_label:
        function_name = f"Initial Auth ({check_label})"
    logger.info(
        "===> [%s] [%s] Requesting initial token at %s (client_id=%s) <===",
        test_case,
        function_name,
        token_url,
        KEYCLOAK_CLIENT_ID,
    )

    payload = _post_form(
        token_url,
        {
            "grant_type": KEYCLOAK_GRANT_TYPE,
            "client_id": KEYCLOAK_CLIENT_ID,
            "client_secret": KEYCLOAK_CLIENT_SECRET,
            "username": KEYCLOAK_USERNAME,
            "password": KEYCLOAK_PASSWORD,
            "scope": KEYCLOAK_SCOPE,
        },
        function_name,
        test_case,
    )

    if not payload:
        return None

    access_token = payload.get("access_token")
    refresh_token_value = payload.get("refresh_token")

    if not access_token or not refresh_token_value:
        logger.error("--> %s response missing access_token or refresh_token", COMPONENT_NAME_FRIENDLY)
        results.add_failed(function_name, "Missing access_token or refresh_token in auth response", test_case=test_case)
        return None

    logger.debug(
        "Initial auth succeeded for client_id=%s: access_token_len=%d, refresh_token_len=%d",
        KEYCLOAK_CLIENT_ID,
        len(access_token),
        len(refresh_token_value),
    )
    results.add_passed(
        function_name,
        f"Initial password authentication succeeded for client_id={KEYCLOAK_CLIENT_ID}",
        test_case=test_case,
    )
    return payload


def validate_token_sequence(
    access_token: str,
    issuer: str,
    jwks_key_map: dict[str, dict[str, Any]],
    token_label: str,
    signature_test_case: str,
    audience_test_case: str,
    expected_aud: str | None,
    subject_test_case: str,
    audience_policy: str = "aud",
    expected_subject: str | None = None,
) -> bool:
    """Run reusable token validation sequence (signature/claims + audience).

    Args:
        access_token: Access token to validate.
        issuer: Expected issuer from OIDC discovery metadata.
        jwks_key_map: Key map returned by extract_jwks_key_map.
        token_label: Human-readable token context label (Initial/Refresh/Exchange).
        signature_test_case: Test case ID for signature/iss/exp validation.
        audience_test_case: Test case ID for audience validation.
        expected_aud: Expected audience/client binding value.
        audience_policy: Validation policy for the C-step: "aud" or "azp".
        subject_test_case: Test case ID for sub matching validation.
        expected_subject: Optional expected sub value for continuity matching.

    Returns:
        True when all enabled checks succeed; otherwise False.
    """
    signature_function_name = f"Token Signature Validation ({token_label})"
    audience_function_name = (
        f"Token Client Binding Validation ({token_label})"
        if audience_policy == "azp"
        else f"Token Audience Validation ({token_label})"
    )

    if not access_token:
        message = f"Missing access_token for {token_label.lower()} token validation"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(signature_function_name, message, test_case=signature_test_case)
        return False

    if not jwks_key_map:
        message = "JWKS key map is empty; cannot validate token"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(signature_function_name, message, test_case=signature_test_case)
        return False

    jwks_payload: dict[str, list[dict[str, Any]]] = {"keys": list(jwks_key_map.values())}

    if not helper_validate_jwt_offline(
        access_token,
        issuer,
        jwks_payload,
        None,
        logger,
        results,
        COMPONENT_NAME_FRIENDLY,
        test_case=signature_test_case,
        function_name=signature_function_name,
    ):
        return False

    if not expected_aud:
        if audience_policy == "azp":
            message = "Expected client binding is empty; set KEYCLOAK_EXPECTED_CLIENT_ID or KEYCLOAK_CLIENT_ID"
        else:
            message = "Expected audience is empty; configure requested audience"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(audience_function_name, message, test_case=audience_test_case)
        return False

    audience_ok: bool

    if audience_policy == "azp":
        logger.info(
            "===> [%s] [%s] Validating token azp matches expected client_id=%s <===",
            audience_test_case,
            audience_function_name,
            expected_aud,
        )
        try:
            payload = jwt.decode(
                access_token,
                options={
                    "verify_signature": False,
                    "verify_exp": False,
                    "verify_iss": False,
                    "verify_aud": False,
                },
            )
        except InvalidTokenError as exc:
            results.add_failed(audience_function_name, f"InvalidTokenError: {exc}", test_case=audience_test_case)
            return False
        except (TypeError, ValueError, KeyError) as exc:
            results.add_failed(audience_function_name, f"{type(exc).__name__}: {exc}", test_case=audience_test_case)
            return False

        token_azp = str(payload.get("azp", "")).strip()
        if token_azp != expected_aud:
            message = f"Token azp mismatch: azp={token_azp or 'n/a'}; expected={expected_aud}"
            logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
            results.add_failed(audience_function_name, message, test_case=audience_test_case)
            return False

        results.add_passed(audience_function_name, f"Token azp matches expected client_id={expected_aud}", test_case=audience_test_case)
        audience_ok = True
    else:
        audience_ok = helper_validate_jwt_offline(
            access_token,
            issuer,
            jwks_payload,
            expected_aud,
            logger,
            results,
            COMPONENT_NAME_FRIENDLY,
            test_case=audience_test_case,
            function_name=audience_function_name,
        )

    if not audience_ok:
        return False

    subject_function_name = f"Token Subject Continuity Validation ({token_label})"
    if not expected_subject:
        message = "Expected subject is empty; cannot validate subject continuity"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(subject_function_name, message, test_case=subject_test_case)
        return False

    logger.info(
        "===> [%s] [%s] Validating token sub matches expected subject <===",
        subject_test_case,
        subject_function_name,
    )

    try:
        payload = jwt.decode(
            access_token,
            options={
                "verify_signature": False,
                "verify_exp": False,
                "verify_iss": False,
                "verify_aud": False,
            },
        )
    except InvalidTokenError as exc:
        results.add_failed(subject_function_name, f"InvalidTokenError: {exc}", test_case=subject_test_case)
        return False
    except (TypeError, ValueError, KeyError) as exc:
        results.add_failed(subject_function_name, f"{type(exc).__name__}: {exc}", test_case=subject_test_case)
        return False

    token_sub = str(payload.get("sub", "")).strip()
    if token_sub != expected_subject:
        message = f"Token sub mismatch: sub={token_sub or 'n/a'}; expected={expected_subject}"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(subject_function_name, message, test_case=subject_test_case)
        return False

    results.add_passed(subject_function_name, f"Token sub matches expected - subject={expected_subject}", test_case=subject_test_case)

    return True


def refresh_access_token(
    refresh_token_value: str,
    token_url: str = TOKEN_URL,
    test_case: str = "KC-AUTH-02A",
) -> dict[str, Any] | None:
    """Run refresh_token flow.

    Args:
        refresh_token_value: Refresh token obtained from a previous auth call.
        token_url: Full Keycloak token endpoint URL.
        test_case: Test case identifier used in logs and test results.

    Returns:
        Token payload dictionary containing a refreshed access_token on success;
        otherwise None.
    """
    function_name = f"Token Refresh ({KEYCLOAK_CLIENT_ID})"
    logger.info(
        "===> [%s] [%s] Refreshing token at %s (client_id=%s) <===",
        test_case,
        function_name,
        token_url,
        KEYCLOAK_CLIENT_ID,
    )

    payload = _post_form(
        token_url,
        {
            "grant_type": "refresh_token",
            "client_id": KEYCLOAK_CLIENT_ID,
            "client_secret": KEYCLOAK_CLIENT_SECRET,
            "refresh_token": refresh_token_value,
            "scope": KEYCLOAK_SCOPE,
        },
        function_name,
        test_case,
    )
    if not payload:
        return None

    access_token = payload.get("access_token")
    new_refresh_token = payload.get("refresh_token")

    if not access_token:
        logger.error("--> %s refresh response missing access_token", COMPONENT_NAME_FRIENDLY)
        results.add_failed(function_name, "Missing access_token in refresh response", test_case=test_case)
        return None

    logger.debug(
        "Refresh succeeded for client_id=%s: access_token_len=%d, refresh_token_rotated=%s",
        KEYCLOAK_CLIENT_ID,
        len(access_token),
        bool(new_refresh_token),
    )
    results.add_passed(
        function_name,
        f"Refresh flow succeeded for client_id={KEYCLOAK_CLIENT_ID}",
        test_case=test_case,
    )
    return payload


def token_exchange(
    subject_token: str,
    audience: str,
    token_url: str = TOKEN_URL,
    test_case: str = "KC-AUTH-03A",
) -> dict[str, Any] | None:
    """Run RFC8693 token exchange for a target audience client.

    Args:
        subject_token: Existing access token used as the source token.
        audience: Target client ID requested as token audience.
        token_url: Full Keycloak token endpoint URL.
        test_case: Test case identifier used in logs and test results.

    Returns:
        Token payload dictionary containing exchanged access_token on success;
        otherwise None.
    """
    function_name = f"Token Exchange ({audience})"
    logger.info(
        "===> [%s] [%s] Exchanging token at %s (client_id=%s, audience=%s) <===",
        test_case,
        function_name,
        token_url,
        KEYCLOAK_CLIENT_ID,
        audience,
    )

    payload = _post_form(
        token_url,
        {
            "grant_type": "urn:ietf:params:oauth:grant-type:token-exchange",
            "client_id": KEYCLOAK_CLIENT_ID,
            "client_secret": KEYCLOAK_CLIENT_SECRET,
            "subject_token": subject_token,
            "subject_token_type": "urn:ietf:params:oauth:token-type:access_token",
            "requested_token_type": "urn:ietf:params:oauth:token-type:access_token",
            "audience": audience,
            "scope": KEYCLOAK_SCOPE,
        },
        function_name,
        test_case,
    )
    if not payload:
        return None

    exchanged_access_token = payload.get("access_token")
    if not exchanged_access_token:
        logger.error("--> %s exchange response missing access_token for audience '%s'", COMPONENT_NAME_FRIENDLY, audience)
        results.add_failed(function_name, f"Missing exchanged access_token for audience={audience}", test_case=test_case)
        return None

    logger.debug(
        "Token exchange succeeded for client_id=%s audience=%s: access_token_len=%d",
        KEYCLOAK_CLIENT_ID,
        audience,
        len(exchanged_access_token),
    )
    results.add_passed(
        function_name,
        f"Token exchange succeeded for client_id={KEYCLOAK_CLIENT_ID}; audience={audience}",
        test_case=test_case,
    )
    return payload


def repeat_exchange_token_flow(
    subject_token: str,
    audience: str,
    refresh_token_value: str,
    token_url: str = TOKEN_URL,
    repetitions: int = KEYCLOAK_EXCHANGE_REPETITIONS,
    test_case: str = "KC-AUTH-04A",
    target_client: str | None = None,
) -> str | None:
    """Run repeated token-exchange requests for load testing.

    Args:
        subject_token: Source access token used for token exchange requests.
        audience: Target client audience used for exchange requests.
        refresh_token_value: Refresh token used to renew expiring subject tokens.
        token_url: Full Keycloak token endpoint URL.
        repetitions: Number of consecutive exchange requests to execute.
        test_case: Test case identifier used in logs and test results.
        target_client: Optional target client label for result/log disambiguation.

    Returns:
        Latest exchanged access token on success; otherwise None.
    """
    function_name = (
        f"Exchange Token Load Test ({target_client})" if target_client else "Exchange Token Load Test"
    )
    completed_iterations = 0

    if repetitions <= 0:
        message = f"Invalid repetition count: repetitions={repetitions}; expected > 0"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    if not subject_token:
        message = "Missing subject_token for exchange load test"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    if not audience:
        message = "Missing audience for exchange load test"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    if not str(refresh_token_value).strip():
        message = "Missing refresh_token_value for exchange load test"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    logger.info(
        "===> [%s] [%s] Running %d token exchanges at %s (audience=%s) <===",
        test_case,
        function_name,
        repetitions,
        token_url,
        audience,
    )

    current_subject_token = str(subject_token).strip()
    current_refresh_token = str(refresh_token_value).strip()
    subject_token_exp_epoch = _extract_token_exp_epoch(current_subject_token)
    function_started = time.perf_counter()

    latest_exchanged_access_token = ""
    total_duration_seconds = 0.0
    local_count = 0
    local_total_ms = 0.0
    local_min_ms = 0.0
    local_max_ms = 0.0

    try:
        for iteration in range(1, repetitions + 1):
            if subject_token_exp_epoch is not None:
                seconds_until_expiry = subject_token_exp_epoch - int(time.time())
                if seconds_until_expiry < KEYCLOAK_EXCHANGE_REFRESH_BEFORE_EXPIRY_SECONDS:
                    refreshed_tokens = _refresh_exchange_subject_token(
                        refresh_token_value=current_refresh_token,
                        token_url=token_url,
                        function_name=function_name,
                        test_case=test_case,
                    )
                    if not refreshed_tokens:
                        return None

                    current_subject_token, current_refresh_token = refreshed_tokens
                    subject_token_exp_epoch = _extract_token_exp_epoch(current_subject_token)

                    logger.info(
                        "[%s] [%s] Refreshed exchange subject token before expiry (threshold_s=%d)",
                        test_case,
                        function_name,
                        KEYCLOAK_EXCHANGE_REFRESH_BEFORE_EXPIRY_SECONDS,
                    )

            request_started = time.perf_counter()
            payload = _post_form(
                token_url,
                {
                    "grant_type": "urn:ietf:params:oauth:grant-type:token-exchange",
                    "client_id": KEYCLOAK_CLIENT_ID,
                    "client_secret": KEYCLOAK_CLIENT_SECRET,
                    "subject_token": current_subject_token,
                    "subject_token_type": "urn:ietf:params:oauth:token-type:access_token",
                    "requested_token_type": "urn:ietf:params:oauth:token-type:access_token",
                    "audience": audience,
                    "scope": KEYCLOAK_SCOPE,
                },
                function_name,
                test_case,
            )
            request_duration = time.perf_counter() - request_started
            request_duration_ms = max(request_duration, 0.0) * 1000.0
            total_duration_seconds += request_duration

            local_count += 1
            local_total_ms += request_duration_ms
            if local_count == 1:
                local_min_ms = request_duration_ms
                local_max_ms = request_duration_ms
            else:
                local_min_ms = min(local_min_ms, request_duration_ms)
                local_max_ms = max(local_max_ms, request_duration_ms)

            if not payload:
                results.add_failed(
                    function_name,
                    f"Failed at iteration {iteration}/{repetitions}",
                    test_case=test_case,
                )
                return None

            latest_exchanged_access_token = str(payload.get("access_token", "")).strip()
            if not latest_exchanged_access_token:
                message = f"Iteration {iteration}/{repetitions} response missing exchanged access_token"
                logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
                results.add_failed(function_name, message, test_case=test_case)
                return None

            if KEYCLOAK_PROGRESS_LOG_EVERY > 0 and (
                iteration % KEYCLOAK_PROGRESS_LOG_EVERY == 0 or iteration == repetitions
            ):
                elapsed_seconds = time.perf_counter() - function_started
                logger.info(
                    "[%s] [%s] Progress: %d/%d exchanges completed (%.1f%%, avg_ms=%.2f, elapsed_s=%.2f)",
                    test_case,
                    function_name,
                    iteration,
                    repetitions,
                    (iteration / repetitions) * 100.0,
                    local_total_ms / local_count,
                    elapsed_seconds,
                )

            completed_iterations = iteration
    finally:
        _merge_perf_counter(
            "exchange_token_load",
            local_count,
            local_total_ms,
            local_min_ms,
            local_max_ms,
        )

    results.add_passed(
        function_name,
        (
            f"Completed {completed_iterations} token exchanges "
            f"successfully; total_ms={total_duration_seconds * 1000.0:.2f}"
        ),
        test_case=test_case,
    )
    return latest_exchanged_access_token


def repeat_refresh_token_flow(
    refresh_token_value: str,
    token_url: str = TOKEN_URL,
    repetitions: int = KEYCLOAK_REFRESH_REPETITIONS,
    test_case: str = "KC-AUTH-05B",
    target_thread: int | None = None,
) -> tuple[str, str] | None:
    """Run repeated refresh-token requests for load testing.

    Args:
        refresh_token_value: Refresh token used as the seed for refresh requests.
        token_url: Full Keycloak token endpoint URL.
        repetitions: Number of consecutive refresh requests to execute.
        test_case: Test case identifier used in logs and test results.
        target_thread: Optional thread index label for result/log disambiguation.

    Returns:
        Tuple of (latest_access_token, latest_refresh_token) on success; otherwise None.
    """
    function_name = f"Refresh Token Load Test (thread={target_thread})" if target_thread else "Refresh Token Load Test"
    completed_iterations = 0

    if repetitions <= 0:
        message = f"Invalid repetition count: repetitions={repetitions}; expected > 0"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    current_refresh_token = str(refresh_token_value).strip()
    if not current_refresh_token:
        message = "Missing refresh_token for refresh load test"
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed(function_name, message, test_case=test_case)
        return None

    function_started = time.perf_counter()

    logger.info(
        "===> [%s] [%s] Running %d token refreshes at %s (client_id=%s) <===",
        test_case,
        function_name,
        repetitions,
        token_url,
        KEYCLOAK_CLIENT_ID,
    )

    latest_access_token = ""
    total_duration_seconds = 0.0
    local_count = 0
    local_total_ms = 0.0
    local_min_ms = 0.0
    local_max_ms = 0.0

    try:
        for iteration in range(1, repetitions + 1):
            request_started = time.perf_counter()
            payload = _post_form(
                token_url,
                {
                    "grant_type": "refresh_token",
                    "client_id": KEYCLOAK_CLIENT_ID,
                    "client_secret": KEYCLOAK_CLIENT_SECRET,
                    "refresh_token": current_refresh_token,
                    "scope": KEYCLOAK_SCOPE,
                },
                function_name,
                test_case,
            )
            request_duration = time.perf_counter() - request_started
            request_duration_ms = max(request_duration, 0.0) * 1000.0
            total_duration_seconds += request_duration

            local_count += 1
            local_total_ms += request_duration_ms
            if local_count == 1:
                local_min_ms = request_duration_ms
                local_max_ms = request_duration_ms
            else:
                local_min_ms = min(local_min_ms, request_duration_ms)
                local_max_ms = max(local_max_ms, request_duration_ms)

            if not payload:
                results.add_failed(
                    function_name,
                    f"Failed at iteration {iteration}/{repetitions}",
                    test_case=test_case,
                )
                return None

            latest_access_token = str(payload.get("access_token", "")).strip()
            if not latest_access_token:
                message = f"Iteration {iteration}/{repetitions} response missing access_token"
                logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
                results.add_failed(function_name, message, test_case=test_case)
                return None

            next_refresh_token = str(payload.get("refresh_token", "")).strip()
            if next_refresh_token:
                current_refresh_token = next_refresh_token

            if KEYCLOAK_PROGRESS_LOG_EVERY > 0 and (
                iteration % KEYCLOAK_PROGRESS_LOG_EVERY == 0 or iteration == repetitions
            ):
                elapsed_seconds = time.perf_counter() - function_started
                logger.info(
                    "[%s] [%s] Progress: %d/%d refreshes completed (%.1f%%, avg_ms=%.2f, elapsed_s=%.2f)",
                    test_case,
                    function_name,
                    iteration,
                    repetitions,
                    (iteration / repetitions) * 100.0,
                    local_total_ms / local_count,
                    elapsed_seconds,
                )

            completed_iterations = iteration
    finally:
        _merge_perf_counter(
            "refresh_token_load",
            local_count,
            local_total_ms,
            local_min_ms,
            local_max_ms,
        )

    results.add_passed(
        function_name,
        (
            f"Completed {completed_iterations} token refreshes successfully "
            f"total_ms={total_duration_seconds * 1000.0:.2f}"
        ),
        test_case=test_case,
    )
    return latest_access_token, current_refresh_token


def keycloak_auth_flow_main() -> None:
    """Execute full Keycloak auth simulation and load-test sequence.

    Args:
        None.

    Returns:
        None. Results are recorded in the local TestResult instance.

    Flow:
        00A-00C: Discovery/JWKS/token-endpoint checks
        01A-01D: Initial auth and token validation
        02A-02D: Refresh auth and token validation
        03A-03D: Per-audience token exchange and validation
        04A: Concurrent token-exchange load test
        05A-05B: Bootstrap fresh refresh token and run concurrent refresh load test
    """
    logger.info("=" * 80)
    logger.info("Environment: %s | Component: %s", KEYCLOAK_ENV, COMPONENT_NAME_FRIENDLY)
    logger.info("=" * 80)
    logger.info("Token URL: %s", TOKEN_URL)
    logger.info("Discovery URL: %s", DISCOVERY_URL)
    logger.info("Requester client_id: %s", KEYCLOAK_CLIENT_ID)
    logger.info("Expected token client binding (01C/02C azp): %s", KEYCLOAK_EXPECTED_CLIENT_ID)
    logger.info("Configured token exchange audiences: %s", ", ".join(KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES))
    logger.info("Configured exchange-token threads/repetitions (04A): %d/%d", KEYCLOAK_EXCHANGE_THREAD_COUNTER, KEYCLOAK_EXCHANGE_REPETITIONS)
    logger.info("Configured refresh-token threads/repetitions (05B): %d/%d", KEYCLOAK_REFRESH_THREAD_COUNTER, KEYCLOAK_REFRESH_REPETITIONS)

    # Step 00A: Preparations - OIDC discovery
    discovery_result = check_oidc_discovery(DISCOVERY_URL)
    if not discovery_result:
        return

    issuer, token_endpoint, jwks_uri = discovery_result

    # Step 00B: Preparations - JWKS extraction into a kid->key map for later offline validation
    jwks_key_map_result = extract_jwks_key_map(jwks_uri)
    if not jwks_key_map_result:
        return

    jwks_key_map, duplicate_kids = jwks_key_map_result
    logger.info("Extracted JWKS key map entries: %d", len(jwks_key_map))
    if duplicate_kids:
        logger.warning("Duplicate JWKS kid values detected: %s", duplicate_kids)

    # Step 00C: Preparations - Validate that discovered token_endpoint matches the locally built URL
    if not validate_token_endpoint_match(token_endpoint, TOKEN_URL):
        return

    # *** Prerequisite steps completed; now run the main auth flow. ***

    # Step 01A: Initial password authentication
    initial_payload = initial_auth(
        token_url=token_endpoint,
        check_label=f"client_id={KEYCLOAK_CLIENT_ID}",
    )
    if not initial_payload:
        return

    initial_access_token = str(initial_payload.get("access_token", ""))
    initial_refresh_token = str(initial_payload.get("refresh_token", ""))

    try:
        initial_payload_unverified = jwt.decode(
            initial_access_token,
            options={
                "verify_signature": False,
                "verify_exp": False,
                "verify_iss": False,
                "verify_aud": False,
            },
        )
        INITIAL_TOKEN_SUBJECT["value"] = str(initial_payload_unverified.get("sub", "")).strip() or None
    except (InvalidTokenError, TypeError, ValueError, KeyError):
        INITIAL_TOKEN_SUBJECT["value"] = None

    # Step 01B/01C/01D: Validate initial token (signature/iss/exp, audience, subject continuity)
    if not validate_token_sequence(
        initial_access_token,
        issuer,
        jwks_key_map,
        token_label="Initial",
        signature_test_case="KC-AUTH-01B",
        audience_test_case="KC-AUTH-01C",
        expected_aud=KEYCLOAK_EXPECTED_CLIENT_ID,
        audience_policy="azp",
        subject_test_case="KC-AUTH-01D",
        expected_subject=INITIAL_TOKEN_SUBJECT["value"],
    ):
        return

    # Step 02A: Refresh access token
    refresh_payload = refresh_access_token(initial_refresh_token, token_url=token_endpoint)

    token_for_exchange = initial_access_token
    refresh_token_for_load_test = initial_refresh_token
    if refresh_payload and refresh_payload.get("access_token"):
        token_for_exchange = str(refresh_payload["access_token"])
        refresh_token_for_load_test = str(refresh_payload.get("refresh_token", "")).strip() or initial_refresh_token

        # Step 02B/02C/02D: Validate refreshed token (signature/iss/exp, audience, subject continuity)
        if not validate_token_sequence(
            token_for_exchange,
            issuer,
            jwks_key_map,
            token_label="Refresh",
            signature_test_case="KC-AUTH-02B",
            audience_test_case="KC-AUTH-02C",
            expected_aud=KEYCLOAK_EXPECTED_CLIENT_ID,
            audience_policy="azp",
            subject_test_case="KC-AUTH-02D",
            expected_subject=INITIAL_TOKEN_SUBJECT["value"],
        ):
            return

    # Step 03.1A/03.1B/03.1C/03.1D, 03.2A...: Token exchange per audience.
    # Use an audience index in test-case IDs so sorted output preserves per-audience sequence.
    if not KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES:
        logger.warning("No token exchange audiences configured; skipping token exchange step")
    else:
        for audience_index, audience in enumerate(KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES, start=1):
            exchange_case_prefix = f"KC-AUTH-03.{audience_index}"

            exchanged_payload = token_exchange(
                subject_token=token_for_exchange,
                audience=audience,
                token_url=token_endpoint,
                test_case=f"{exchange_case_prefix}A",
            )
            if not exchanged_payload:
                continue

            exchanged_access_token = str(exchanged_payload.get("access_token", ""))
            validate_token_sequence(
                exchanged_access_token,
                issuer,
                jwks_key_map,
                token_label=audience,
                signature_test_case=f"{exchange_case_prefix}B",
                audience_test_case=f"{exchange_case_prefix}C",
                expected_aud=audience,
                subject_test_case=f"{exchange_case_prefix}D",
                expected_subject=INITIAL_TOKEN_SUBJECT["value"],
            )

        # Step 04A: Load-test token exchange requests after normal exchange flow.
        # Run for each configured audience so counters reflect all individual requests.
        logger.info(
            "[KC-AUTH-04A] plan: %d audiences x %d repetitions = %d exchange requests",
            len(KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES),
            KEYCLOAK_EXCHANGE_REPETITIONS,
            len(KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES) * KEYCLOAK_EXCHANGE_REPETITIONS,
        )
        if KEYCLOAK_EXCHANGE_THREAD_COUNTER <= 0:
            message = (
                f"Invalid KEYCLOAK_EXCHANGE_THREAD_COUNTER={KEYCLOAK_EXCHANGE_THREAD_COUNTER}; expected > 0"
            )
            logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
            results.add_failed("Exchange Token Load Test Thread Setup", message, test_case="KC-AUTH-04A")
        else:
            odd_audience = KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES[0]
            even_audience = KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES[1] if len(KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES) > 1 else odd_audience

            if len(KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES) == 1:
                logger.info(
                    "Threaded 04A single-audience mode: all threads target '%s'",
                    odd_audience,
                )

            if len(KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES) > 2:
                logger.warning(
                    "Threaded 04A mode uses only the first two audiences (odd=%s, even=%s); ignoring extras=%s",
                    odd_audience,
                    even_audience,
                    KEYCLOAK_TOKEN_EXCHANGE_AUDIENCES[2:],
                )

            total_requests = KEYCLOAK_EXCHANGE_THREAD_COUNTER * KEYCLOAK_EXCHANGE_REPETITIONS
            logger.info(
                "[KC-AUTH-04A] threaded plan: %d threads x %d repetitions = %d exchange requests (odd=%s, even=%s)",
                KEYCLOAK_EXCHANGE_THREAD_COUNTER,
                KEYCLOAK_EXCHANGE_REPETITIONS,
                total_requests,
                odd_audience,
                even_audience,
            )

            def _run_exchange_thread(thread_number: int) -> str | None:
                assigned_audience = odd_audience if thread_number % 2 == 1 else even_audience
                return repeat_exchange_token_flow(
                    subject_token=token_for_exchange,
                    audience=assigned_audience,
                    refresh_token_value=refresh_token_for_load_test,
                    token_url=token_endpoint,
                    test_case=f"KC-AUTH-04A.{thread_number:02d}",
                    target_client=f"{assigned_audience}; thread={thread_number}",
                )

            with ThreadPoolExecutor(max_workers=KEYCLOAK_EXCHANGE_THREAD_COUNTER) as executor:
                future_map = {
                    executor.submit(_run_exchange_thread, thread_number): thread_number
                    for thread_number in range(1, KEYCLOAK_EXCHANGE_THREAD_COUNTER + 1)
                }

                for future in as_completed(future_map):
                    thread_number = future_map[future]
                    try:
                        future.result()
                    except (RuntimeError, ValueError, OSError, TypeError, KeyError) as exc:
                        message = f"Thread {thread_number} failed with unhandled exception: {type(exc).__name__}: {exc}"
                        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
                        results.add_failed(
                            "Exchange Token Load Test Thread Execution",
                            message,
                            test_case=f"KC-AUTH-04A.{thread_number:02d}",
                        )

    # Step 05B: Load-test refresh requests
    if KEYCLOAK_REFRESH_THREAD_COUNTER <= 0:
        message = (
            f"Invalid KEYCLOAK_REFRESH_THREAD_COUNTER={KEYCLOAK_REFRESH_THREAD_COUNTER}; expected > 0"
        )
        logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
        results.add_failed("Refresh Token Load Test Thread Setup", message, test_case="KC-AUTH-05B")
    else:
        # Step 05A: Bootstrap a fresh initial token pair for the 05B load test.
        fresh_initial_payload = initial_auth(
            token_url=token_endpoint,
            test_case="KC-AUTH-05A",
            check_label="05B pre-requisite",
        )
        if not fresh_initial_payload:
            message = "Unable to bootstrap fresh initial token for 05B refresh load test"
            logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
            results.add_failed("Refresh Token Load Test Thread Setup", message, test_case="KC-AUTH-05B")
            return

        refresh_token_for_load_test = str(fresh_initial_payload.get("refresh_token", "")).strip()
        if not refresh_token_for_load_test:
            message = "Bootstrap initial auth missing refresh_token for 05B refresh load test"
            logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
            results.add_failed("Refresh Token Load Test Thread Setup", message, test_case="KC-AUTH-05B")
            return

        total_requests = KEYCLOAK_REFRESH_THREAD_COUNTER * KEYCLOAK_REFRESH_REPETITIONS
        logger.info(
            "[KC-AUTH-05B] threaded plan: %d threads x %d repetitions = %d refresh requests",
            KEYCLOAK_REFRESH_THREAD_COUNTER,
            KEYCLOAK_REFRESH_REPETITIONS,
            total_requests,
        )

        def _run_refresh_thread(thread_number: int) -> tuple[str, str] | None:
            return repeat_refresh_token_flow(
                refresh_token_value=refresh_token_for_load_test,
                token_url=token_endpoint,
                test_case=f"KC-AUTH-05B.{thread_number:02d}",
                target_thread=thread_number,
            )

        with ThreadPoolExecutor(max_workers=KEYCLOAK_REFRESH_THREAD_COUNTER) as executor:
            future_map = {
                executor.submit(_run_refresh_thread, thread_number): thread_number
                for thread_number in range(1, KEYCLOAK_REFRESH_THREAD_COUNTER + 1)
            }

            for future in as_completed(future_map):
                thread_number = future_map[future]
                try:
                    future.result()
                except (RuntimeError, ValueError, OSError, TypeError, KeyError) as exc:
                    message = f"Thread {thread_number} failed with unhandled exception: {type(exc).__name__}: {exc}"
                    logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, message)
                    results.add_failed(
                        "Refresh Token Load Test Thread Execution",
                        message,
                        test_case=f"KC-AUTH-05B.{thread_number:02d}",
                    )

    # Print all results and return appropriate exit code based on overall success
    results.print_results(sort_by_test_case=True)

    _log_perf_counters()

if __name__ == "__main__":
    keycloak_auth_flow_main()
    sys.exit(results.get_return_code())
