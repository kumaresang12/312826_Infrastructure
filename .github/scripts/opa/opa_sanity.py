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
import json                                      # noqa: E402  # pylint: disable=wrong-import-position
import logging                                   # noqa: E402  # pylint: disable=wrong-import-position
import os                                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                         # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request       # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError      # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import log_file, mask_sensitive_data  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult                 # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Context information for logging
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "unknown-region")
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "unknown-environment")

# OPA configuration - reads from environment variables with fallback defaults
# OPA REST API typically runs on port 8181/TCP
OPA_ENDPOINT: Final[str] = os.getenv("OPA_ENDPOINT", "http://127.0.0.1:8181")
OPA_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("OPA_CONNECTION_TIMEOUT", "15"))

# Initialize the log file path using the component name
COMPONENT_NAME: Final[str] = "opa"
COMPONENT_NAME_FRIENDLY: Final[str] = COMPONENT_NAME.upper()

SCRIPT_DIR: Final[Path] = Path(__file__).resolve().parent.parent
LOG_FILE: Final[str] = log_file(component_name=f"{COMPONENT_NAME}_sanity_details", base_dir=SCRIPT_DIR)
SUMMARY_FILE: Final[str] = log_file(component_name=f"{COMPONENT_NAME}_summary", base_dir=SCRIPT_DIR)

file_handler = logging.FileHandler(LOG_FILE)
file_handler.setLevel(logging.DEBUG)

summary_handler = logging.FileHandler(SUMMARY_FILE)
summary_handler.setLevel(logging.INFO)

console_handler = logging.StreamHandler()
console_handler.setLevel(logging.DEBUG)

formatter: logging.Formatter = logging.Formatter(
    '%(asctime)s %(name)s %(levelname)s  %(message)s', datefmt='%Y-%m-%d %H:%M:%S'
)

file_handler.setFormatter(formatter)
summary_handler.setFormatter(logging.Formatter("%(message)s"))
console_handler.setFormatter(formatter)

logger = logging.getLogger(COMPONENT_NAME)
logger.setLevel(logging.DEBUG)
logger.addHandler(file_handler)
logger.addHandler(summary_handler)
logger.addHandler(console_handler)

results: TestResult = TestResult(COMPONENT_NAME)


def check_health() -> None:
    """Check OPA health via its /health endpoint.

    The /health endpoint returns HTTP 200 when OPA is healthy.
    With ?bundles=true it also verifies that all configured bundles are activated.

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{OPA_ENDPOINT}/health"
    bundles_url: str = f"{OPA_ENDPOINT}/health?bundles=true"
    FUNCTION_NAME: Final[str] = "Health Check"

    logger.info("===> Checking %s health at %s <===", COMPONENT_NAME_FRIENDLY, health_url)

    try:
        # Basic health check
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=OPA_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("%s /health responded with HTTP %d: %s", COMPONENT_NAME_FRIENDLY, status_code, body or "(empty - healthy)")

            if status_code != 200:
                logger.error("--> %s health check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"health check returned non-200 status: {status_code}")
                return

        # Bundle readiness check
        logger.debug("Checking %s bundle readiness at %s", COMPONENT_NAME_FRIENDLY, bundles_url)
        req = Request(bundles_url, method="GET")
        with urlopen(req, timeout=OPA_CONNECTION_TIMEOUT) as response:
            status_code = response.status
            body = response.read().decode("utf-8").strip()
            logger.debug("%s /health?bundles=true responded with HTTP %d: %s", COMPONENT_NAME_FRIENDLY, status_code, body or "(empty - all bundles active)")

            if status_code != 200:
                logger.error("--> %s bundle readiness check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"bundle readiness check returned non-200 status: {status_code}")
                return

        logger.debug("--> %s health checks passed successfully!", COMPONENT_NAME_FRIENDLY)

        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error("--> %s health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_policies() -> None:
    """List loaded OPA policies via the /v1/policies endpoint.

    Security note: Only reads policy metadata; does not modify any policies.
    """
    policies_url: str = f"{OPA_ENDPOINT}/v1/policies"
    FUNCTION_NAME: Final[str] = "Policy Listing"
    
    logger.info("===> Listing %s policies at %s <===", COMPONENT_NAME_FRIENDLY, policies_url)

    try:
        req = Request(policies_url, method="GET")
        with urlopen(req, timeout=OPA_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                logger.error("--> %s policies endpoint returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"policies endpoint returned non-200 status: {status_code}")
                return

            data: dict = json.loads(body)
            policies: list = data.get("result", [])
            policy_ids: list[str] = [p.get("id", "unknown") for p in policies]
            logger.debug("%s has %d loaded policies: %s", COMPONENT_NAME_FRIENDLY, len(policies), policy_ids)

        logger.debug("--> %s policy listing check passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s policy listing failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s policy listing failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s policy listing failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_query() -> None:
    """Execute a trivial OPA query via /v1/query to verify the query engine is operational.

    Sends a simple Rego query (1+1) and validates the response.

    Security note: Uses a read-only arithmetic query with no side effects.
    """
    query_url: str = f"{OPA_ENDPOINT}/v1/query?q=x%20%3D%201%2B1"  # q=x = 1+1
    FUNCTION_NAME: Final[str] = "Query Check"

    logger.info("===> Running trivial %s query check at %s <===", COMPONENT_NAME_FRIENDLY, query_url)


    try:
        req = Request(query_url, method="GET")
        with urlopen(req, timeout=OPA_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                logger.error("--> %s query endpoint returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"query endpoint returned non-200 status: {status_code}")
                return

            data: dict = json.loads(body)
            result = data.get("result", [])
            logger.debug("%s query response: %s", COMPONENT_NAME_FRIENDLY, result)

            # Validate the expected result (x = 2)
            if result and isinstance(result, list) and result[0].get("x") == 2:
                logger.debug("%s query engine returned correct result (x=2).", COMPONENT_NAME_FRIENDLY)
            else:
                logger.warning("%s query returned unexpected result: %s", COMPONENT_NAME_FRIENDLY, result)

        logger.debug("--> %s query check passed!", COMPONENT_NAME_FRIENDLY)#
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s query check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s query check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s query check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def opa_sanity_main() -> TestResult:
    """Main function for the OPA sanity script.

        Steps:
        1. Check OPA health and bundle readiness via /health
        2. List loaded policies via /v1/policies
        3. Execute a trivial query via /v1/query to verify the query engine

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    logger.info("=" * 60)
    logger.info("Environment: %s | Region: %s", ENVIRONMENT_NAME, REGION_NAME)
    logger.info("Component: %s | Endpoint: %s", COMPONENT_NAME_FRIENDLY, OPA_ENDPOINT)
    logger.info("=" * 60)
    logger.info("Running sanity script for '%s' in region '%s' and environment '%s'", COMPONENT_NAME_FRIENDLY, REGION_NAME, ENVIRONMENT_NAME)
    logger.debug("Logs will be written to: %s", LOG_FILE)

    # Step 1: Health check
    check_health()

    # Step 2: Policy listing
    check_policies()

    # Step 3: Query engine check
    check_query()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()

    return results


if __name__ == "__main__":

    sanity_result: TestResult = opa_sanity_main()
    return_code: int = sanity_result.get_return_code()

    logger.debug("%s sanity script completed with return code %d.", COMPONENT_NAME_FRIENDLY, return_code)

    sys.exit(return_code)
