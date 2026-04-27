"""Minimal Tools API sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection
   to the Tools API server (external ALB endpoint or kubectl port-forward).

   Tools API exposes a public health endpoint:
     - External: GET https://<env>.riai-le.accenture.com/riai/tools/health
     - Internal (K8s): GET /health  (readiness/liveness probes on port 8000)
   Expected JSON response: {"status":"healthy","region":"US-EAST"}

   Limitations / TODO:
     - Only public/unauthenticated endpoints are tested in this version.
     - Protected endpoints are not tested because Keycloak-generated access tokens
       currently lack the expected audience claim, which causes 401 responses.
     - Authenticated checks will be added after the Keycloak client configuration
       is fixed (audience mapper).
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

# ---------------------------------------------------------------------------
# Configuration — all values read from environment variables with fallbacks
# ---------------------------------------------------------------------------

# Tools API endpoint (external ALB URL or localhost for port-forward)
TOOLS_API_ENDPOINT: Final[str] = os.getenv("TOOLS_API_ENDPOINT", "http://127.0.0.1:8000").rstrip("/")
TOOLS_API_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("TOOLS_API_CONNECTION_TIMEOUT", "15"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "tools-api"

# Expected payload contract for the health endpoint
EXPECTED_STATUS: Final[str] = "healthy"
EXPECTED_REGION: Final[str] = "US-EAST"

REQUEST_HEADERS: Final[dict[str, str]] = {
    "Connection": "close",
    "User-Agent": "riai-tools-api-sanity/1.0",
    "Accept": "application/json",
}

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, TOOLS_API_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


# ==========================================================================
# Health Check
# ==========================================================================

def check_health(test_case: str = "TC-PUB-TOOLS-API-001") -> None:
    """Check Tools API health via the configured health endpoint.

    Validates:
      - HTTP status is 200
      - Response is valid JSON
      - response.status == "healthy"
      - response.region == "US-EAST" (warning only if mismatched)

    Security note: Only connects to the configured endpoint (external ALB or localhost).
    This is a read-only, unauthenticated check.
    """
    health_url: str = f"{TOOLS_API_ENDPOINT}/health"
    function_name: Final[str] = "Health Check"

    logger.info("===> [%s] Checking %s health at %s <===", test_case, COMPONENT_NAME_FRIENDLY, health_url)
    request_started_at: float = perf_counter()

    try:
        request = Request(health_url, method="GET", headers=REQUEST_HEADERS)
        with urlopen(request, timeout=TOOLS_API_CONNECTION_TIMEOUT) as response:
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
            region_value = payload.get("region")

            if status_value != EXPECTED_STATUS:
                logger.error("--> %s health endpoint returned unexpected status: %s (expected: %s)", COMPONENT_NAME_FRIENDLY, status_value, EXPECTED_STATUS)
                results.add_failed(
                    function_name,
                    f"endpoint={health_url}; unexpected status value: {status_value} (expected: {EXPECTED_STATUS})",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            # Region is validated but mismatch is non-fatal (informational)
            if region_value != EXPECTED_REGION:
                logger.warning(
                    "--> %s health endpoint returned unexpected region: %s (expected: %s) — non-fatal, continuing",
                    COMPONENT_NAME_FRIENDLY, region_value, EXPECTED_REGION,
                )

        logger.info("--> %s health check passed (Response time: %d ms)", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(
            function_name,
            f"endpoint={health_url}; status={status_value}; region={region_value}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, exc)
        response_body = exc.read().decode("utf-8") if exc.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; HTTPError: {exc}", response_time_ms, test_case=test_case)

    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed: %s", COMPONENT_NAME_FRIENDLY, exc.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; URLError: {exc.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(exc).__name__, exc)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; {type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)


# ==========================================================================
# Main
# ==========================================================================

def tools_api_sanity_main() -> None:
    """Main function for the Tools API sanity script.

    Steps:
    1. Check Tools API health contract via /health
    """
    _base.context_info()

    # Step 1: Public health check
    check_health()

    # Print results and derive exit code
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(tools_api_sanity_main))
