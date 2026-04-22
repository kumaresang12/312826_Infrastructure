"""Minimal Dynatrace sanity script.

Part of the component availability workflow.
Debugging: Can be run locally standalone with Python 3.10+ and active
port-forward sessions to Dynatrace services.
"""
# ---------------------------------------------------------------------------
# sys.path setup - must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
import ssl                                      # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                   # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError    # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import Request, urlopen     # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error


# Dynatrace configuration - reads from environment variables with fallback defaults
DYNATRACE_ACTIVEGATE_ENDPOINT: Final[str] = os.getenv(
    "DYNATRACE_ACTIVEGATE_ENDPOINT",
    "https://127.0.0.1:9443",
).rstrip("/")

DYNATRACE_WEBHOOK_ENDPOINT: Final[str] = os.getenv(
    "DYNATRACE_WEBHOOK_ENDPOINT",
    "https://127.0.0.1:8443",
).rstrip("/")

DYNATRACE_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("DYNATRACE_CONNECTION_TIMEOUT", "15"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "dynatrace"

# Some endpoints may respond with auth/protection errors but still confirm service reachability.
REACHABILITY_STATUS_CODES: Final[set[int]] = {200, 400, 401, 403, 404}

REQUEST_HEADERS: Final[dict[str, str]] = {
    "Connection": "close",
    "User-Agent": "riai-dynatrace-sanity/1.0",
}

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, DYNATRACE_ACTIVEGATE_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def _check_https_reachability(endpoint: str, function_name: str, test_case: str) -> None:
    """Run a simple HTTPS reachability probe for a given endpoint."""
    logger.info("===> Checking %s endpoint reachability at %s <===", COMPONENT_NAME_FRIENDLY, endpoint)
    request_started_at: float = perf_counter()

    # Dynatrace services behind port-forward commonly present internal cert chains.
    ssl_ctx = ssl.create_default_context()
    ssl_ctx.check_hostname = False
    ssl_ctx.verify_mode = ssl.CERT_NONE

    try:
        req = Request(endpoint, method="GET", headers=REQUEST_HEADERS)
        with urlopen(req, timeout=DYNATRACE_CONNECTION_TIMEOUT, context=ssl_ctx) as response:
            status_code: int = response.status
            # Fully consume body before closing to avoid abrupt stream teardown noise on port-forward.
            _ = response.read()
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code not in REACHABILITY_STATUS_CODES:
                logger.error("--> %s endpoint returned unexpected HTTP status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    function_name,
                    f"endpoint={endpoint}; unexpected HTTP status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            logger.debug(
                "--> %s endpoint reachability check passed (HTTP status=%d; Response time: %d ms)",
                COMPONENT_NAME_FRIENDLY,
                status_code,
                response_time_ms,
            )
            results.add_passed(
                function_name,
                f"endpoint={endpoint}; HTTP status={status_code}",
                response_time_ms,
                test_case=test_case,
            )

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        response_body = exc.read().decode("utf-8", errors="replace") if exc.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)

        if exc.code in REACHABILITY_STATUS_CODES:
            logger.debug(
                "--> %s endpoint reachable with expected HTTPError status=%d (Response time: %d ms)",
                COMPONENT_NAME_FRIENDLY,
                exc.code,
                response_time_ms,
            )
            logger.debug("Response details: %s", masked_body)
            results.add_passed(
                function_name,
                f"endpoint={endpoint}; HTTP status={exc.code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        logger.error("--> %s endpoint check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, exc)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={endpoint}; HTTPError: {exc}", response_time_ms, test_case=test_case)

    except URLError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s endpoint check failed: %s", COMPONENT_NAME_FRIENDLY, exc.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={endpoint}; URLError: {exc.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, ssl.SSLError) as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s endpoint check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(exc).__name__, exc)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={endpoint}; {type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)


def check_activegate_health(test_case: str = "TC-PRIVATE-DYNATRACE-001") -> None:
    """Check Dynatrace ActiveGate health via /rest/health.

    Expects HTTP 200 with body 'RUNNING' to confirm the AG process is
    not only reachable but also in a healthy operational state.
    """
    endpoint = f"{DYNATRACE_ACTIVEGATE_ENDPOINT}/rest/health"
    function_name = "ActiveGate Health"
    logger.info("===> Checking %s health at %s <===", COMPONENT_NAME_FRIENDLY, endpoint)
    request_started_at: float = perf_counter()

    ssl_ctx = ssl.create_default_context()
    ssl_ctx.check_hostname = False
    ssl_ctx.verify_mode = ssl.CERT_NONE

    try:
        req = Request(endpoint, method="GET", headers=REQUEST_HEADERS)
        with urlopen(req, timeout=DYNATRACE_CONNECTION_TIMEOUT, context=ssl_ctx) as response:
            body = response.read().decode("utf-8", errors="replace").strip()
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            status_code: int = response.status

            if status_code == 200 and body == "RUNNING":
                logger.debug(
                    "--> %s health check passed (HTTP status=%d, state=%s; Response time: %d ms)",
                    COMPONENT_NAME_FRIENDLY, status_code, body, response_time_ms,
                )
                results.add_passed(
                    function_name,
                    f"endpoint={endpoint}; HTTP status={status_code}; state={body}",
                    response_time_ms,
                    test_case=test_case,
                )
            else:
                logger.error(
                    "--> %s health check returned unexpected result: HTTP status=%d, body='%s'",
                    COMPONENT_NAME_FRIENDLY, status_code, body,
                )
                results.add_failed(
                    function_name,
                    f"endpoint={endpoint}; HTTP status={status_code}; body={body}",
                    response_time_ms,
                    test_case=test_case,
                )

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        response_body = exc.read().decode("utf-8", errors="replace") if exc.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.error("--> %s health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, exc)
        logger.debug("Response details: %s", masked_body)
        results.add_failed(function_name, f"endpoint={endpoint}; HTTPError: {exc}", response_time_ms, test_case=test_case)

    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed: %s", COMPONENT_NAME_FRIENDLY, exc.reason)
        results.add_failed(function_name, f"endpoint={endpoint}; URLError: {exc.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, ssl.SSLError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(exc).__name__, exc)
        results.add_failed(function_name, f"endpoint={endpoint}; {type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)


def check_webhook(test_case: str = "TC-PRIVATE-DYNATRACE-002") -> None:
    """Check Dynatrace webhook endpoint reachability."""
    _check_https_reachability(
        endpoint=DYNATRACE_WEBHOOK_ENDPOINT,
        function_name="Webhook Reachability",
        test_case=test_case,
    )


def dynatrace_sanity_main() -> None:
    """Main function for the Dynatrace sanity script.

    Steps:
    1. Check ActiveGate health via /rest/health
    2. Check webhook endpoint reachability
    """
    _base.context_info()

    check_activegate_health()
    check_webhook()

    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(dynatrace_sanity_main))
