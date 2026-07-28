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
import json                                     # noqa: E402  # pylint: disable=wrong-import-position
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                   # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request     # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError    # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Temporal configuration - reads from environment variables with fallback defaults
# Port 7233 = gRPC (binary), port 7243 = HTTP API (used for health/REST checks)
TEMPORAL_ENDPOINT: Final[str] = os.getenv("TEMPORAL_ENDPOINT", "http://127.0.0.1:7243")
TEMPORAL_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("TEMPORAL_CONNECTION_TIMEOUT", "15"))
TEMPORAL_NAMESPACE: Final[str] = os.getenv("TEMPORAL_NAMESPACE", "default")
TEMPORAL_ACCEPTED_NAMESPACE_STATES: Final[set[str]] = {
    "registered",
    "normal",
    "namespace_state_registered",
}

# Component name for logging and results
COMPONENT_NAME: Final[str] = "temporal"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, TEMPORAL_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def check_system_info(test_case: str = "TC-PRIVATE-TEMPORAL-001") -> None:
    """Fetch Temporal cluster system information via the HTTP API.

    The /api/v1/system-info endpoint returns server capabilities and version information.

    Security note: Read-only request to internal API endpoint.
    """
    system_info_url: str = f"{TEMPORAL_ENDPOINT}/api/v1/system-info"
    FUNCTION_NAME: Final[str] = "System Info"

    logger.info("===> Checking %s system info at %s <===", COMPONENT_NAME_FRIENDLY, system_info_url)
    request_started_at: float = perf_counter()

    try:
        req = Request(system_info_url, method="GET")
        req.add_header("Content-Type", "application/json")
        with urlopen(req, timeout=TEMPORAL_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                logger.error("--> %s system info returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={system_info_url}; system info returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            server_version = data.get("serverVersion")
            capabilities = data.get("capabilities")

            if not isinstance(server_version, str) or not server_version.strip():
                logger.error("--> %s system info missing valid serverVersion", COMPONENT_NAME_FRIENDLY)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={system_info_url}; missing or invalid serverVersion",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            if not isinstance(capabilities, dict) or not capabilities:
                logger.error("--> %s system info missing non-empty capabilities", COMPONENT_NAME_FRIENDLY)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={system_info_url}; missing or invalid capabilities payload",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            logger.debug("%s server version: %s", COMPONENT_NAME_FRIENDLY, server_version)
            logger.debug("%s capabilities: %s", COMPONENT_NAME_FRIENDLY, capabilities)
            logger.debug("%s full system info: %s", COMPONENT_NAME_FRIENDLY, json.dumps(data, indent=2))

        logger.debug("--> %s system info check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={system_info_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s system info check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={system_info_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s system info check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={system_info_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s system info check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={system_info_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_list_namespaces(test_case: str = "TC-PRIVATE-TEMPORAL-002") -> None:
    """List all namespaces registered in the Temporal cluster.

    The /api/v1/namespaces endpoint returns all available namespaces.

    Security note: Read-only request to internal API endpoint.
    """
    namespaces_url: str = f"{TEMPORAL_ENDPOINT}/api/v1/namespaces"
    FUNCTION_NAME: Final[str] = "Namespace Listing"

    logger.info("===> Listing %s namespaces at %s <===", COMPONENT_NAME_FRIENDLY, namespaces_url)
    request_started_at: float = perf_counter()

    try:
        req = Request(namespaces_url, method="GET")
        req.add_header("Content-Type", "application/json")
        with urlopen(req, timeout=TEMPORAL_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                logger.error("--> %s namespace listing returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={namespaces_url}; namespace listing returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            namespaces: list = data.get("namespaces", [])
            ns_names: list[str] = [
                ns.get("namespaceInfo", {}).get("name", "unknown") for ns in namespaces
            ]

            if TEMPORAL_NAMESPACE not in ns_names:
                logger.error(
                    "--> %s configured namespace '%s' not found in namespace list: %s",
                    COMPONENT_NAME_FRIENDLY,
                    TEMPORAL_NAMESPACE,
                    ns_names,
                )
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={namespaces_url}; configured namespace '{TEMPORAL_NAMESPACE}' not found",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            logger.debug("%s has %d namespace(s): %s", COMPONENT_NAME_FRIENDLY, len(namespaces), ns_names)

        logger.debug("--> %s namespace listing check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={namespaces_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s namespace listing failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={namespaces_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s namespace listing failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={namespaces_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s namespace listing failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={namespaces_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_namespace(test_case: str = "TC-PRIVATE-TEMPORAL-003") -> None:
    """Verify the configured Temporal namespace is accessible via the HTTP API.

    The /api/v1/namespaces/{namespace} endpoint returns namespace details.

    Security note: Read-only request to internal API endpoint.
    """
    namespace_url: str = f"{TEMPORAL_ENDPOINT}/api/v1/namespaces/{TEMPORAL_NAMESPACE}"
    FUNCTION_NAME: Final[str] = "Namespace Check"

    logger.info("===> Checking %s namespace '%s' at %s <===", COMPONENT_NAME_FRIENDLY, TEMPORAL_NAMESPACE, namespace_url)
    request_started_at: float = perf_counter()

    try:
        req = Request(namespace_url, method="GET")
        req.add_header("Content-Type", "application/json")
        with urlopen(req, timeout=TEMPORAL_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                logger.error("--> %s namespace check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={namespace_url}; namespace check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            ns_info: dict = data.get("namespaceInfo", {})
            ns_name: str = ns_info.get("name", "unknown")
            ns_state: str = ns_info.get("state", "unknown")
            config: dict = data.get("config", {})
            retention: str = config.get("workflowExecutionRetentionTtl", "unknown")

            if ns_name != TEMPORAL_NAMESPACE:
                logger.error(
                    "--> %s namespace payload mismatch: expected '%s', got '%s'",
                    COMPONENT_NAME_FRIENDLY,
                    TEMPORAL_NAMESPACE,
                    ns_name,
                )
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={namespace_url}; namespace payload mismatch: expected={TEMPORAL_NAMESPACE}, got={ns_name}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            normalized_state: str = str(ns_state).strip().lower()
            if normalized_state not in TEMPORAL_ACCEPTED_NAMESPACE_STATES:
                logger.error(
                    "--> %s namespace '%s' is in unexpected state '%s'",
                    COMPONENT_NAME_FRIENDLY,
                    ns_name,
                    ns_state,
                )
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={namespace_url}; unexpected namespace state: {ns_state}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            logger.debug("%s namespace: %s (state: %s)", COMPONENT_NAME_FRIENDLY, ns_name, ns_state)
            logger.debug("%s namespace retention: %s", COMPONENT_NAME_FRIENDLY, retention)
            logger.debug("%s namespace full details: %s", COMPONENT_NAME_FRIENDLY, json.dumps(data, indent=2))

        logger.debug("--> %s namespace check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={namespace_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s namespace check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={namespace_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s namespace check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={namespace_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s namespace check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={namespace_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_workflow_visibility_read(test_case: str = "TC-PRIVATE-TEMPORAL-004") -> None:
    """Verify read-only workflow visibility endpoint is reachable for the namespace.

    This check validates that workflow listing can be queried without mutating state.
    An empty result set is acceptable and still considered a successful read.
    """
    workflows_url: str = f"{TEMPORAL_ENDPOINT}/api/v1/namespaces/{TEMPORAL_NAMESPACE}/workflows?page_size=1"
    FUNCTION_NAME: Final[str] = "Workflow Visibility Read"

    logger.info("===> Checking %s workflow visibility read at %s <===", COMPONENT_NAME_FRIENDLY, workflows_url)
    request_started_at: float = perf_counter()

    try:
        req = Request(workflows_url, method="GET")
        req.add_header("Content-Type", "application/json")
        with urlopen(req, timeout=TEMPORAL_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                logger.error("--> %s workflow visibility returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={workflows_url}; workflow visibility returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            payload = json.loads(body)
            if not isinstance(payload, (dict, list)):
                logger.error("--> %s workflow visibility response is not valid JSON object/list", COMPONENT_NAME_FRIENDLY)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={workflows_url}; unexpected JSON payload type: {type(payload).__name__}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            logger.debug("%s workflow visibility payload sample: %s", COMPONENT_NAME_FRIENDLY, payload)

        logger.debug("--> %s workflow visibility read check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={workflows_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)

        # Some Temporal deployments do not expose workflow visibility on this HTTP surface.
        if e.code in {404, 405, 501}:
            logger.info(
                "--> %s workflow visibility endpoint not exposed on current HTTP API surface (HTTP %d); skipping",
                COMPONENT_NAME_FRIENDLY,
                e.code,
            )
            logger.debug("Response details: %s", masked_body)
            results.add_skipped(
                FUNCTION_NAME,
                f"endpoint={workflows_url}; endpoint not exposed on current HTTP API surface (HTTP {e.code})",
                response_time_ms,
                test_case=test_case,
            )
            return

        logger.error("--> %s workflow visibility read failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={workflows_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s workflow visibility read failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={workflows_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error("--> %s workflow visibility read failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"endpoint={workflows_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def temporal_sanity_main() -> None:
    """Main function for the Temporal sanity script.

        Steps:
        1. Fetch cluster system info (version, capabilities) via /api/v1/system-info
        2. List all namespaces via /api/v1/namespaces and verify configured namespace exists
        3. Verify the configured namespace via /api/v1/namespaces/{namespace} and validate state
        4. Attempt workflow visibility read via /api/v1/namespaces/{namespace}/workflows?page_size=1

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: System info (also serves as health check - verifies Temporal is reachable)
    check_system_info()

    # Step 2: List namespaces
    check_list_namespaces()

    # Step 3: Namespace check
    check_namespace()

    # Step 4: Workflow visibility read check
    check_workflow_visibility_read()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(temporal_sanity_main))
