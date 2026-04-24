"""Minimal Integration Hub sanity script.

Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
Debugging: Can be run locally standalone with Python 3.10+ and a network
connection to the Integration Hub target (for example via kubectl port-forward).
"""

# ---------------------------------------------------------------------------
# sys.path setup - must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                         # noqa: E402  # pylint: disable=wrong-import-position
import os                                           # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                       # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                            # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.parse import urlencode                  # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import Request, urlopen         # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.sanity_base import SanityBase         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.utility import mask_sensitive_data    # noqa: E402  # pylint: disable=wrong-import-position disable=import-error


# Integration Hub configuration - reads from environment variables with fallback defaults
INTEGRATION_HUB_ENDPOINT: Final[str] = os.getenv("INTEGRATION_HUB_ENDPOINT", "http://127.0.0.1:18000").rstrip("/")
INTEGRATION_HUB_HEALTH_PATH: Final[str] = os.getenv("INTEGRATION_HUB_HEALTH_PATH", "/health")
INTEGRATION_HUB_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("INTEGRATION_HUB_CONNECTION_TIMEOUT", "15"))

KEYCLOAK_URL: Final[str] = os.getenv("INTEGRATION_HUB_KEYCLOAK_URL", "").rstrip("/")
KEYCLOAK_REALM: Final[str] = os.getenv("INTEGRATION_HUB_KEYCLOAK_REALM", "")
BACKEND_CLIENT_ID: Final[str] = os.getenv("INTEGRATION_HUB_BACKEND_CLIENT_ID", "")
BACKEND_CLIENT_SECRET: Final[str] = os.getenv("INTEGRATION_HUB_BACKEND_CLIENT_SECRET", "")

COMPONENT_NAME: Final[str] = "integration-hub"

REQUEST_HEADERS: Final[dict[str, str]] = {
    "Connection": "close",
    "User-Agent": "riai-integration-hub-sanity/1.0",
    "Accept": "application/json, text/plain, */*",
}

_base: SanityBase = SanityBase(COMPONENT_NAME, INTEGRATION_HUB_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def _normalized_health_path() -> str:
    if not INTEGRATION_HUB_HEALTH_PATH:
        return "/health"
    return INTEGRATION_HUB_HEALTH_PATH if INTEGRATION_HUB_HEALTH_PATH.startswith("/") else f"/{INTEGRATION_HUB_HEALTH_PATH}"


def _health_url() -> str:
    return f"{INTEGRATION_HUB_ENDPOINT}{_normalized_health_path()}"


def _token_endpoint() -> str:
    return f"{KEYCLOAK_URL}/realms/{KEYCLOAK_REALM}/protocol/openid-connect/token"


def validate_required_config(test_case: str = "TC-PRIVATE-INTEGRATION-HUB-000") -> bool:
    """Validate required runtime configuration from environment variables."""
    function_name = "Configuration Validation"

    missing: list[str] = []
    if not INTEGRATION_HUB_ENDPOINT:
        missing.append("INTEGRATION_HUB_ENDPOINT")
    if not KEYCLOAK_URL:
        missing.append("INTEGRATION_HUB_KEYCLOAK_URL")
    if not KEYCLOAK_REALM:
        missing.append("INTEGRATION_HUB_KEYCLOAK_REALM")
    if not BACKEND_CLIENT_ID:
        missing.append("INTEGRATION_HUB_BACKEND_CLIENT_ID")
    if not BACKEND_CLIENT_SECRET:
        missing.append("INTEGRATION_HUB_BACKEND_CLIENT_SECRET")

    if missing:
        results.add_failed(function_name, f"Missing required environment values: {', '.join(missing)}", test_case=test_case)
        return False

    details = (
        f"endpoint={INTEGRATION_HUB_ENDPOINT}; "
        f"health_path={_normalized_health_path()}; "
        f"keycloak_url={KEYCLOAK_URL}; realm={KEYCLOAK_REALM}; "
        f"backend_client_id={BACKEND_CLIENT_ID}"
    )
    results.add_passed(function_name, details, test_case=test_case)
    return True


def check_basic_http_reachability(test_case: str = "TC-PRIVATE-INTEGRATION-HUB-001") -> None:
    """Check basic HTTP reachability for the candidate health endpoint without authentication.

    Expected current behavior from cluster validation is HTTP 401 (auth-protected endpoint).
    """
    health_url: str = _health_url()
    function_name: Final[str] = "Basic Reachability"

    logger.info("===> Checking %s unauthenticated reachability at %s <===", COMPONENT_NAME_FRIENDLY, health_url)
    request_started_at = perf_counter()

    try:
        req = Request(health_url, method="GET", headers=REQUEST_HEADERS)
        with urlopen(req, timeout=INTEGRATION_HUB_CONNECTION_TIMEOUT) as response:
            status_code = response.status
            response_time_ms = int((perf_counter() - request_started_at) * 1000)

            if status_code == 404:
                results.add_failed(
                    function_name,
                    f"endpoint={health_url}; unauthenticated endpoint returned HTTP 404 (candidate path likely wrong)",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            if status_code in (200, 401, 403):
                results.add_passed(
                    function_name,
                    f"endpoint={health_url}; unauthenticated HTTP {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            results.add_failed(
                function_name,
                f"endpoint={health_url}; unexpected unauthenticated HTTP status: {status_code}",
                response_time_ms,
                test_case=test_case,
            )

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        response_body = exc.read().decode("utf-8", errors="replace") if exc.fp else ""
        masked_body = mask_sensitive_data(response_body)
        logger.debug("%s unauthenticated response body (masked): %s", COMPONENT_NAME_FRIENDLY, masked_body)

        if exc.code in (401, 403):
            results.add_passed(
                function_name,
                f"endpoint={health_url}; unauthenticated HTTP {exc.code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        details = f"endpoint={health_url}; HTTPError: status={exc.code}; reason={exc.reason}"
        if exc.code == 404:
            details = f"endpoint={health_url}; unauthenticated endpoint returned HTTP 404 (candidate path likely wrong)"

        results.add_failed(function_name, details, response_time_ms, test_case=test_case)

    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={health_url}; URLError: {exc.reason}",
            response_time_ms,
            test_case=test_case,
        )

    except (OSError, ValueError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        error_msg = mask_sensitive_data(str(exc))
        results.add_failed(
            function_name,
            f"endpoint={health_url}; {type(exc).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )


def acquire_access_token(test_case: str = "TC-AUTH-INTEGRATION-HUB-002") -> str | None:
    """Acquire an access token from Keycloak using client_credentials."""
    function_name: Final[str] = "Token Acquisition"
    token_endpoint: str = _token_endpoint()

    logger.info("===> Requesting %s access token from %s <===", COMPONENT_NAME_FRIENDLY, token_endpoint)
    request_started_at = perf_counter()

    body_bytes = urlencode(
        {
            "grant_type": "client_credentials",
            "client_id": BACKEND_CLIENT_ID,
            "client_secret": BACKEND_CLIENT_SECRET,
        }
    ).encode("utf-8")

    req = Request(
        token_endpoint,
        data=body_bytes,
        headers={"Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"},
        method="POST",
    )

    try:
        with urlopen(req, timeout=INTEGRATION_HUB_CONNECTION_TIMEOUT) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
            response_time_ms = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                masked_body = mask_sensitive_data(body)
                logger.debug("%s token endpoint response body (masked): %s", COMPONENT_NAME_FRIENDLY, masked_body)
                results.add_failed(
                    function_name,
                    f"token_endpoint={token_endpoint}; non-200 status={status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return None

        payload = json.loads(body)
        access_token = payload.get("access_token")
        if not access_token:
            results.add_failed(
                function_name,
                f"token_endpoint={token_endpoint}; token response missing 'access_token'",
                response_time_ms,
                test_case=test_case,
            )
            return None

        logger.debug("%s token acquired (length=%d)", COMPONENT_NAME_FRIENDLY, len(access_token))
        results.add_passed(
            function_name,
            f"token_endpoint={token_endpoint}; token acquired",
            response_time_ms,
            test_case=test_case,
        )
        return str(access_token)

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        response_body = exc.read().decode("utf-8", errors="replace") if exc.fp else ""
        masked_body = mask_sensitive_data(response_body)
        logger.debug("%s token request failed body (masked): %s", COMPONENT_NAME_FRIENDLY, masked_body)
        results.add_failed(
            function_name,
            f"token_endpoint={token_endpoint}; HTTPError status={exc.code}; reason={exc.reason}",
            response_time_ms,
            test_case=test_case,
        )

    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"token_endpoint={token_endpoint}; URLError: {exc.reason}",
            response_time_ms,
            test_case=test_case,
        )

    except (OSError, ValueError, json.JSONDecodeError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        error_msg = mask_sensitive_data(str(exc))
        results.add_failed(
            function_name,
            f"token_endpoint={token_endpoint}; {type(exc).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )

    return None


def check_authenticated_health(access_token: str, test_case: str = "TC-AUTH-INTEGRATION-HUB-003") -> None:
    """Call authenticated Integration Hub health endpoint using Bearer token."""
    health_url: str = _health_url()
    function_name: Final[str] = "Authenticated Health Check"

    logger.info("===> Checking %s authenticated health at %s <===", COMPONENT_NAME_FRIENDLY, health_url)
    request_started_at = perf_counter()

    req = Request(
        health_url,
        method="GET",
        headers={
            **REQUEST_HEADERS,
            "Authorization": f"Bearer {access_token}",
        },
    )

    try:
        with urlopen(req, timeout=INTEGRATION_HUB_CONNECTION_TIMEOUT) as response:
            status_code = response.status
            response_body = response.read().decode("utf-8", errors="replace")
            response_time_ms = int((perf_counter() - request_started_at) * 1000)

            if 200 <= status_code < 300:
                details = f"endpoint={health_url}; authenticated HTTP {status_code}"
                results.add_passed(function_name, details, response_time_ms, test_case=test_case)
                return

            masked_body = mask_sensitive_data(response_body)
            logger.debug("%s authenticated health response body (masked): %s", COMPONENT_NAME_FRIENDLY, masked_body)
            results.add_failed(
                function_name,
                f"endpoint={health_url}; unexpected authenticated HTTP status={status_code}",
                response_time_ms,
                test_case=test_case,
            )

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        response_body = exc.read().decode("utf-8", errors="replace") if exc.fp else ""
        masked_body = mask_sensitive_data(response_body)
        logger.debug("%s authenticated health failure body (masked): %s", COMPONENT_NAME_FRIENDLY, masked_body)

        details = (
            f"endpoint={health_url}; authenticated HTTPError status={exc.code}; reason={exc.reason}; "
            "candidate /health contract may differ"
        )
        results.add_failed(function_name, details, response_time_ms, test_case=test_case)

    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={health_url}; URLError: {exc.reason}",
            response_time_ms,
            test_case=test_case,
        )

    except (OSError, ValueError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        error_msg = mask_sensitive_data(str(exc))
        results.add_failed(
            function_name,
            f"endpoint={health_url}; {type(exc).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )


def integration_hub_sanity_main() -> None:
    """Main function for the Integration Hub sanity script."""
    _base.context_info()

    if not validate_required_config():
        results.print_results()
        return

    check_basic_http_reachability()

    access_token = acquire_access_token()
    if not access_token:
        results.print_results()
        return

    check_authenticated_health(access_token)

    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(integration_hub_sanity_main))
