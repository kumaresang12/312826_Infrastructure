"""Minimal Enterprise Memory sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection
   to the Enterprise Memory server (external ALB endpoint or kubectl port-forward).

   Enterprise Memory public component check:
     - External: GET https://<env>.riai-le.accenture.com/riai/enterprise-memory/
     - Kubernetes namespace: enterprise-memory
     - Kubernetes service/pod: enterprise-memory-app

   We use GET / (root) instead of GET /health because /health may require
   authentication and can return 401. The root endpoint is publicly accessible
   and returns HTTP 200 when the service is running.

   Note: The exact response schema is validated conservatively.
   We check HTTP 200 + non-empty body + a status-like field if present in JSON.
   Body validation is intentionally lenient because the response format
   has not been formally stabilised for all environments.

   Limitations / TODO:
     - Only public/unauthenticated endpoints are tested in this version.
     - /health and other protected endpoints are not tested because
       Keycloak-generated access tokens currently lack the expected audience
       claim, which causes 401 responses.
     - Authenticated checks (including /health) will be added after the
       Keycloak client configuration is fixed (audience mapper).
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

# Enterprise Memory endpoint (external ALB URL or localhost for port-forward)
ENTERPRISE_MEMORY_ENDPOINT: Final[str] = os.getenv("ENTERPRISE_MEMORY_ENDPOINT", "http://127.0.0.1:8000").rstrip("/")
ENTERPRISE_MEMORY_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("ENTERPRISE_MEMORY_CONNECTION_TIMEOUT", "15"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "enterprise-memory"

# Known healthy status values (case-insensitive matching for resilience)
HEALTHY_STATUS_VALUES: Final[set[str]] = {"healthy", "ok", "up"}

REQUEST_HEADERS: Final[dict[str, str]] = {
    "Connection": "close",
    "User-Agent": "riai-enterprise-memory-sanity/1.0",
    "Accept": "application/json",
}

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, ENTERPRISE_MEMORY_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


# ==========================================================================
# Health Check
# ==========================================================================

def check_root(test_case: str = "TC-PUB-EM-001") -> None:
    """Check Enterprise Memory availability via the public root endpoint (GET /).

    Uses GET / instead of GET /health because /health may require authentication
    and can return 401. The root endpoint is publicly accessible.

    Validates:
      - HTTP status is 200
      - Response body is non-empty
      - If response is JSON and contains a "status" field, it must indicate healthy/ok/up

    Body validation rationale:
      The response format has not been formally stabilised across all environments.
      We validate status code + non-empty response as primary checks, and optionally
      validate the JSON status field if present. This avoids false negatives from
      minor schema changes while still catching genuine availability failures.

    Security note: Only connects to the configured endpoint (external ALB or localhost).
    This is a read-only, unauthenticated check.
    """
    health_url: str = f"{ENTERPRISE_MEMORY_ENDPOINT}/"
    function_name: Final[str] = "Root Endpoint Check"

    logger.info("===> [%s] Checking %s availability at %s <===", test_case, COMPONENT_NAME_FRIENDLY, health_url)
    request_started_at: float = perf_counter()

    try:
        request = Request(health_url, method="GET", headers=REQUEST_HEADERS)
        with urlopen(request, timeout=ENTERPRISE_MEMORY_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                logger.error("--> %s root endpoint returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    function_name,
                    f"endpoint={health_url}; root endpoint returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            if not body or not body.strip():
                logger.error("--> %s root endpoint returned empty response body", COMPONENT_NAME_FRIENDLY)
                results.add_failed(
                    function_name,
                    f"endpoint={health_url}; empty response body",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            # Attempt JSON parsing and status field validation
            status_detail: str = "non-JSON response (status code 200 accepted)"
            try:
                payload: dict = json.loads(body)
                status_value = payload.get("status")

                if status_value is not None:
                    if str(status_value).lower() not in HEALTHY_STATUS_VALUES:
                        logger.error(
                            "--> %s root endpoint returned unhealthy status: %s (expected one of: %s)",
                            COMPONENT_NAME_FRIENDLY, status_value, HEALTHY_STATUS_VALUES,
                        )
                        results.add_failed(
                            function_name,
                            f"endpoint={health_url}; unhealthy status value: {status_value}",
                            response_time_ms,
                            test_case=test_case,
                        )
                        return
                    status_detail = f"status={status_value}"
                else:
                    status_detail = "JSON response (no 'status' field — HTTP 200 accepted)"
                    logger.info(
                        "--> %s root response is valid JSON but has no 'status' field; accepting HTTP 200 as healthy",
                        COMPONENT_NAME_FRIENDLY,
                    )
            except (json.JSONDecodeError, ValueError):
                # Non-JSON response is acceptable — we rely on HTTP 200
                logger.info(
                    "--> %s root response is not JSON; accepting HTTP 200 + non-empty body as healthy",
                    COMPONENT_NAME_FRIENDLY,
                )

        logger.info("--> %s root endpoint check passed (Response time: %d ms)", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(
            function_name,
            f"endpoint={health_url}; {status_detail}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s root endpoint check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, exc)
        response_body = exc.read().decode("utf-8") if exc.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; HTTPError: {exc}", response_time_ms, test_case=test_case)

    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s root endpoint check failed: %s", COMPONENT_NAME_FRIENDLY, exc.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; URLError: {exc.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s root endpoint check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(exc).__name__, exc)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"endpoint={health_url}; {type(exc).__name__}: {exc}", response_time_ms, test_case=test_case)


# ==========================================================================
# Main
# ==========================================================================

def enterprise_memory_sanity_main() -> None:
    """Main function for the Enterprise Memory sanity script.

    Steps:
    1. Check Enterprise Memory root endpoint (GET /)
    """
    _base.context_info()

    # Step 1: Public root endpoint check (GET / — /health may require auth)
    check_root()

    # Print results and derive exit code
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(enterprise_memory_sanity_main))
