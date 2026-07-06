"""Minimal security-api sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection
   to the security-api server (for example via kubectl port-forward).
"""
# ---------------------------------------------------------------------------
# sys.path setup - must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                     # noqa: E402  # pylint: disable=wrong-import-position
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                   # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError    # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import Request, urlopen     # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# security-api configuration - reads from environment variables with fallback defaults
SECURITY_API_ENDPOINT: Final[str] = os.getenv("SECURITY_API_ENDPOINT", "http://127.0.0.1:8003").rstrip("/")
SECURITY_API_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("SECURITY_API_CONNECTION_TIMEOUT", "15"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "security-api"

# Expected payload contract for /v1/policies/health
EXPECTED_STATUS: Final[str] = "healthy"
EXPECTED_DEPENDENCIES: Final[dict[str, str]] = {"opa": "up", "jwt_mapper": "up"}

REQUEST_HEADERS: Final[dict[str, str]] = {
    "Connection": "close",
    "User-Agent": "riai-security-api-sanity/1.0",
    "Accept": "application/json",
}

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, SECURITY_API_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def check_health(test_case: str = "TC-PRIVATE-SECURITY-API-001") -> None:
    """Check security-api health via /v1/policies/health.

    Validates response code and core JSON payload contract.

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{SECURITY_API_ENDPOINT}/v1/policies/health"
    function_name: Final[str] = "Health Check"

    logger.info("===> Checking %s health at %s <===", COMPONENT_NAME_FRIENDLY, health_url)
    request_started_at: float = perf_counter()

    try:
        request = Request(health_url, method="GET", headers=REQUEST_HEADERS)
        with urlopen(request, timeout=SECURITY_API_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                logger.error("--> %s health endpoint returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    function_name,
                    f"endpoint={health_url}; health endpoint returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            payload: dict = json.loads(body)

            status_value = payload.get("status")
            timestamp_value = payload.get("timestamp")
            dependencies_value = payload.get("dependencies")

            if status_value != EXPECTED_STATUS:
                logger.error("--> %s health endpoint returned unexpected status: %s", COMPONENT_NAME_FRIENDLY, status_value)
                results.add_failed(
                    function_name,
                    f"endpoint={health_url}; unexpected status value: {status_value}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            if not isinstance(timestamp_value, int) or timestamp_value <= 0:
                logger.error("--> %s health endpoint returned invalid timestamp: %s", COMPONENT_NAME_FRIENDLY, timestamp_value)
                results.add_failed(
                    function_name,
                    f"endpoint={health_url}; unexpected timestamp value: {timestamp_value}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            if dependencies_value != EXPECTED_DEPENDENCIES:
                logger.error("--> %s health endpoint returned unexpected dependencies: %s", COMPONENT_NAME_FRIENDLY, dependencies_value)
                results.add_failed(
                    function_name,
                    f"endpoint={health_url}; unexpected dependencies value: {dependencies_value}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        logger.debug("--> %s health check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(
            function_name,
            (
                f"endpoint={health_url}; status={status_value}; "
                f"dependencies={dependencies_value}"
            ),
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, exc)
        response_body = exc.read().decode("utf-8") if exc.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; HTTPError: {exc}", response_time_ms, test_case=test_case)

    except URLError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed: %s", COMPONENT_NAME_FRIENDLY, exc.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; URLError: {exc.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(exc).__name__, exc)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; {type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)


def security_api_sanity_main() -> None:
    """Main function for the security-api sanity script.

    Steps:
    1. Check security-api health contract via /v1/policies/health

    Returns:
        TestResult object containing the result of the sanity check.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: Health contract check
    check_health()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(security_api_sanity_main))
