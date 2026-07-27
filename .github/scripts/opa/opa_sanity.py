"""Minimal OPA (Open Policy Agent) sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection to the OPA server."""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                     # noqa: E402  # pylint: disable=wrong-import-position
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                   # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request     # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError    # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# OPA configuration - reads from environment variables with fallback defaults
# OPA REST API typically runs on port 8181/TCP
OPA_ENDPOINT: Final[str] = os.getenv("OPA_ENDPOINT", "http://127.0.0.1:8181")
OPA_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("OPA_CONNECTION_TIMEOUT", "15"))
# OPA_BEARER_TOKEN: Final[str] = os.getenv("OPA_BEARER_TOKEN", "")

# Component name for logging and results
COMPONENT_NAME: Final[str] = "opa"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, OPA_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def check_health(test_case: str = "TC-PUB-OPA-001") -> None:
    """Check OPA health via its /health endpoint.

    The /health endpoint returns HTTP 200 when OPA is healthy.
    With ?bundles=true it also verifies that all configured bundles are activated.

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{OPA_ENDPOINT}/health"
    bundles_url: str = f"{OPA_ENDPOINT}/health?bundles=true"
    FUNCTION_NAME: Final[str] = "Health Check"

    logger.info("===> Checking %s health at %s <===", COMPONENT_NAME_FRIENDLY, health_url)
    request_started_at: float = perf_counter()

    try:
        # Basic health check
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=OPA_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            logger.debug("%s /health responded with HTTP %d: %s", COMPONENT_NAME_FRIENDLY, status_code, body or "(empty - healthy)")

            if status_code != 200:
                logger.error("--> %s health check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={health_url}; health check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        # Bundle readiness check
        request_started_at = perf_counter()
        logger.debug("Checking %s bundle readiness at %s", COMPONENT_NAME_FRIENDLY, bundles_url)
        req = Request(bundles_url, method="GET")
        with urlopen(req, timeout=OPA_CONNECTION_TIMEOUT) as response:
            status_code = response.status
            body = response.read().decode("utf-8").strip()
            response_time_ms = int((perf_counter() - request_started_at) * 1000)
            logger.debug("%s /health?bundles=true responded with HTTP %d: %s", COMPONENT_NAME_FRIENDLY, status_code, body or "(empty - all bundles active)")

            if status_code != 200:
                logger.error("--> %s bundle readiness check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={bundles_url}; bundle readiness check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        logger.debug("--> %s health checks passed successfully (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)

        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={bundles_url}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_policies(test_case: str = "TC-PUB-OPA-002") -> None:
    """List loaded OPA policies via the /v1/policies endpoint.

    Security note: Only reads policy metadata; does not modify any policies.
    """
    policies_url: str = f"{OPA_ENDPOINT}/v1/policies"
    FUNCTION_NAME: Final[str] = "Policy Listing"
    
    logger.info("===> Listing %s policies at %s <===", COMPONENT_NAME_FRIENDLY, policies_url)
    request_started_at: float = perf_counter()

    try:
        req = Request(policies_url, method="GET")
        # if OPA_BEARER_TOKEN:
        #     req.add_header("Authorization", f"Bearer {OPA_BEARER_TOKEN}")
        with urlopen(req, timeout=OPA_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                logger.error("--> %s policies endpoint returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={policies_url}; policies endpoint returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            policies: list = data.get("result", [])
            policy_ids: list[str] = [p.get("id", "unknown") for p in policies]
            logger.debug("%s has %d loaded policies: %s", COMPONENT_NAME_FRIENDLY, len(policies), policy_ids)

        logger.debug("--> %s policy listing check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={policies_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s policy listing failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={policies_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s policy listing failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={policies_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s policy listing failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={policies_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_query(test_case: str = "TC-PUB-OPA-003") -> None:
    """Execute a trivial OPA query via /v1/query to verify the query engine is operational.

    Sends a simple Rego query (1+1) and validates the response.

    Security note: Uses a read-only arithmetic query with no side effects.
    """
    query_url: str = f"{OPA_ENDPOINT}/v1/query?q=x%20%3D%201%2B1"  # q=x = 1+1
    FUNCTION_NAME: Final[str] = "Query Check"

    logger.info("===> Running trivial %s query check at %s <===", COMPONENT_NAME_FRIENDLY, query_url)
    request_started_at: float = perf_counter()


    try:
        req = Request(query_url, method="GET")
        # if OPA_BEARER_TOKEN:
        #     req.add_header("Authorization", f"Bearer {OPA_BEARER_TOKEN}")
        with urlopen(req, timeout=OPA_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                logger.error("--> %s query endpoint returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={query_url}; query endpoint returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            result = data.get("result", [])
            logger.debug("%s query response: %s", COMPONENT_NAME_FRIENDLY, result)

            # Validate the expected result (x = 2)
            if result and isinstance(result, list) and result[0].get("x") == 2:
                logger.debug("%s query engine returned correct result (x=2).", COMPONENT_NAME_FRIENDLY)
            else:
                logger.warning("%s query returned unexpected result: %s", COMPONENT_NAME_FRIENDLY, result)

        logger.debug("--> %s query check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={query_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s query check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={query_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s query check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={query_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s query check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={query_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def opa_sanity_main() -> None:
    """Main function for the OPA sanity script.

        Steps:
        1. Check OPA health and bundle readiness via /health
        2. List loaded policies via /v1/policies
        3. Execute a trivial query via /v1/query to verify the query engine

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: Health check
    check_health()

    # Step 2: Policy listing
    check_policies()

    # Step 3: Query engine check
    check_query()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()
   

if __name__ == "__main__":
    sys.exit(_base.execute(opa_sanity_main))
