"""Minimal Temporal sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection to the Temporal server."""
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

# Temporal configuration - reads from environment variables with fallback defaults
# Port 7233 = gRPC (binary), port 7243 = HTTP API (used for health/REST checks)
TEMPORAL_ENDPOINT: Final[str] = os.getenv("TEMPORAL_ENDPOINT", "http://127.0.0.1:7243")
TEMPORAL_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("TEMPORAL_CONNECTION_TIMEOUT", "15"))
TEMPORAL_NAMESPACE: Final[str] = os.getenv("TEMPORAL_NAMESPACE", "default")

# Initialize the log file path using the component name
COMPONENT_NAME: Final[str] = "temporal"
COMPONENT_NAME_FRIENDLY: Final[str] = COMPONENT_NAME.capitalize()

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


def check_system_info() -> None:
    """Fetch Temporal cluster system information via the HTTP API.

    The /api/v1/system-info endpoint returns server capabilities and version information.

    Security note: Read-only request to internal API endpoint.
    """
    system_info_url: str = f"{TEMPORAL_ENDPOINT}/api/v1/system-info"
    FUNCTION_NAME: Final[str] = "System Info"

    logger.info("===> Checking %s system info at %s <===", COMPONENT_NAME_FRIENDLY, system_info_url)

    try:
        req = Request(system_info_url, method="GET")
        req.add_header("Content-Type", "application/json")
        with urlopen(req, timeout=TEMPORAL_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                logger.error("--> %s system info returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"system info returned non-200 status: {status_code}")
                return

            data: dict = json.loads(body)
            server_version: str = data.get("serverVersion", "unknown")
            capabilities: dict = data.get("capabilities", {})

            logger.debug("%s server version: %s", COMPONENT_NAME_FRIENDLY, server_version)
            logger.debug("%s capabilities: %s", COMPONENT_NAME_FRIENDLY, capabilities)
            logger.debug("%s full system info: %s", COMPONENT_NAME_FRIENDLY, json.dumps(data, indent=2))

        logger.debug("--> %s system info check passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s system info check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s system info check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s system info check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_list_namespaces() -> None:
    """List all namespaces registered in the Temporal cluster.

    The /api/v1/namespaces endpoint returns all available namespaces.

    Security note: Read-only request to internal API endpoint.
    """
    namespaces_url: str = f"{TEMPORAL_ENDPOINT}/api/v1/namespaces"
    FUNCTION_NAME: Final[str] = "Namespace Listing"

    logger.info("===> Listing %s namespaces at %s <===", COMPONENT_NAME_FRIENDLY, namespaces_url)

    try:
        req = Request(namespaces_url, method="GET")
        req.add_header("Content-Type", "application/json")
        with urlopen(req, timeout=TEMPORAL_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                logger.error("--> %s namespace listing returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"namespace listing returned non-200 status: {status_code}")
                return

            data: dict = json.loads(body)
            namespaces: list = data.get("namespaces", [])
            ns_names: list[str] = [
                ns.get("namespaceInfo", {}).get("name", "unknown") for ns in namespaces
            ]
            logger.debug("%s has %d namespace(s): %s", COMPONENT_NAME_FRIENDLY, len(namespaces), ns_names)

        logger.debug("--> %s namespace listing check passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s namespace listing failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s namespace listing failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s namespace listing failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_namespace() -> None:
    """Verify the configured Temporal namespace is accessible via the HTTP API.

    The /api/v1/namespaces/{namespace} endpoint returns namespace details.

    Security note: Read-only request to internal API endpoint.
    """
    namespace_url: str = f"{TEMPORAL_ENDPOINT}/api/v1/namespaces/{TEMPORAL_NAMESPACE}"
    FUNCTION_NAME: Final[str] = "Namespace Check"

    logger.info("===> Checking %s namespace '%s' at %s <===", COMPONENT_NAME_FRIENDLY, TEMPORAL_NAMESPACE, namespace_url)

    try:
        req = Request(namespace_url, method="GET")
        req.add_header("Content-Type", "application/json")
        with urlopen(req, timeout=TEMPORAL_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                logger.error("--> %s namespace check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"namespace check returned non-200 status: {status_code}")
                return

            data: dict = json.loads(body)
            ns_info: dict = data.get("namespaceInfo", {})
            ns_name: str = ns_info.get("name", "unknown")
            ns_state: str = ns_info.get("state", "unknown")
            config: dict = data.get("config", {})
            retention: str = config.get("workflowExecutionRetentionTtl", "unknown")

            logger.debug("%s namespace: %s (state: %s)", COMPONENT_NAME_FRIENDLY, ns_name, ns_state)
            logger.debug("%s namespace retention: %s", COMPONENT_NAME_FRIENDLY, retention)
            logger.debug("%s namespace full details: %s", COMPONENT_NAME_FRIENDLY, json.dumps(data, indent=2))

        logger.debug("--> %s namespace check passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s namespace check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s namespace check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s namespace check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def temporal_sanity_main() -> TestResult:
    """Main function for the Temporal sanity script.

        Steps:
        1. Fetch cluster system info (version, capabilities) via /api/v1/system-info
        2. List all namespaces via /api/v1/namespaces
        3. Verify the configured namespace via /api/v1/namespaces/{namespace}

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    logger.info("=" * 60)
    logger.info("Environment: %s | Region: %s", ENVIRONMENT_NAME, REGION_NAME)
    logger.info("Component: %s | Endpoint: %s", COMPONENT_NAME_FRIENDLY, TEMPORAL_ENDPOINT)
    logger.info("=" * 60)
    logger.info("Running sanity script for '%s' in region '%s' and environment '%s'", COMPONENT_NAME_FRIENDLY, REGION_NAME, ENVIRONMENT_NAME)
    logger.debug("Logs will be written to: %s", LOG_FILE)

    # Step 1: System info (also serves as health check - verifies Temporal is reachable)
    check_system_info()

    # Step 2: List namespaces
    check_list_namespaces()

    # Step 3: Namespace check
    check_namespace()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()

    return results


if __name__ == "__main__":

    sanity_result: TestResult = temporal_sanity_main()
    return_code: int = sanity_result.get_return_code()

    logger.debug("%s sanity script completed with return code %d.", COMPONENT_NAME_FRIENDLY, return_code)

    sys.exit(return_code)
