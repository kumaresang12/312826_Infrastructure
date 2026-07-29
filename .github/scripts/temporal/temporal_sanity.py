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
TEMPORAL_K8S_NAMESPACE: Final[str] = os.getenv("TEMPORAL_K8S_NAMESPACE", "temporal")
TEMPORAL_FRONTEND_SERVICE: Final[str] = os.getenv("TEMPORAL_FRONTEND_SERVICE", "temporal-frontend")
TEMPORAL_ADMINTOOLS_DEPLOYMENT: Final[str] = os.getenv("TEMPORAL_ADMINTOOLS_DEPLOYMENT", "temporal-admintools")
TEMPORAL_GRPC_ADDRESS: Final[str] = os.getenv(
    "TEMPORAL_GRPC_ADDRESS",
    f"{TEMPORAL_FRONTEND_SERVICE}.{TEMPORAL_K8S_NAMESPACE}:7233",
)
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


def check_k8s_frontend_service(test_case: str = "TC-PRIVATE-TEMPORAL-001") -> None:
    """Verify Temporal frontend service exists and exposes expected read ports."""
    function_name: Final[str] = "K8s Frontend Service"
    request_started_at: float = perf_counter()

    logger.info(
        "===> Checking %s frontend service '%s' in namespace '%s' <===",
        COMPONENT_NAME_FRIENDLY,
        TEMPORAL_FRONTEND_SERVICE,
        TEMPORAL_K8S_NAMESPACE,
    )

    result = _base.k8s.kubectl(
        "get",
        "svc",
        TEMPORAL_FRONTEND_SERVICE,
        "-n",
        TEMPORAL_K8S_NAMESPACE,
        "-o",
        "json",
        check=False,
        timeout=30,
    )

    response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
    if result.returncode != 0:
        error_text = (result.stderr or result.stdout or "kubectl get svc failed").strip()
        logger.error("--> %s frontend service check failed: %s", COMPONENT_NAME_FRIENDLY, error_text)
        results.add_failed(
            function_name,
            f"namespace={TEMPORAL_K8S_NAMESPACE}; service={TEMPORAL_FRONTEND_SERVICE}; error={error_text}",
            response_time_ms,
            test_case=test_case,
        )
        return

    try:
        payload = json.loads(result.stdout or "{}")
    except json.JSONDecodeError as exc:
        logger.error("--> %s frontend service JSON parse failed: %s", COMPONENT_NAME_FRIENDLY, exc)
        results.add_failed(
            function_name,
            f"namespace={TEMPORAL_K8S_NAMESPACE}; service={TEMPORAL_FRONTEND_SERVICE}; JSONDecodeError: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        return

    ports_raw = payload.get("spec", {}).get("ports", [])
    ports = {
        item.get("port")
        for item in ports_raw
        if isinstance(item, dict)
    }
    expected_ports = {7233, 7243}
    if not expected_ports.issubset(ports):
        logger.error(
            "--> %s frontend service missing required ports. expected=%s observed=%s",
            COMPONENT_NAME_FRIENDLY,
            sorted(expected_ports),
            sorted(port for port in ports if isinstance(port, int)),
        )
        results.add_failed(
            function_name,
            (
                f"namespace={TEMPORAL_K8S_NAMESPACE}; service={TEMPORAL_FRONTEND_SERVICE}; "
                f"missing_ports={sorted(expected_ports - ports)}; observed_ports={sorted(port for port in ports if isinstance(port, int))}"
            ),
            response_time_ms,
            test_case=test_case,
        )
        return

    logger.debug(
        "%s frontend service ports validated: %s",
        COMPONENT_NAME_FRIENDLY,
        sorted(port for port in ports if isinstance(port, int)),
    )
    results.add_passed(
        function_name,
        (
            f"namespace={TEMPORAL_K8S_NAMESPACE}; service={TEMPORAL_FRONTEND_SERVICE}; "
            f"ports={sorted(port for port in ports if isinstance(port, int))}"
        ),
        response_time_ms,
        test_case=test_case,
    )


def check_cli_namespace_describe(test_case: str = "TC-PRIVATE-TEMPORAL-002") -> None:
    """Use in-cluster temporal CLI to read namespace metadata via gRPC."""
    function_name: Final[str] = "CLI Namespace Describe"
    request_started_at: float = perf_counter()

    logger.info(
        "===> Checking %s namespace describe via temporal CLI (namespace=%s, address=%s) <===",
        COMPONENT_NAME_FRIENDLY,
        TEMPORAL_NAMESPACE,
        TEMPORAL_GRPC_ADDRESS,
    )

    result = _base.k8s.kubectl(
        "exec",
        "-n",
        TEMPORAL_K8S_NAMESPACE,
        f"deploy/{TEMPORAL_ADMINTOOLS_DEPLOYMENT}",
        "--",
        "temporal",
        "operator",
        "namespace",
        "describe",
        "--namespace",
        TEMPORAL_NAMESPACE,
        "--address",
        TEMPORAL_GRPC_ADDRESS,
        check=False,
        timeout=60,
    )

    response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
    if result.returncode != 0:
        error_text = (result.stderr or result.stdout or "temporal operator namespace describe failed").strip()
        logger.error("--> %s CLI namespace describe failed: %s", COMPONENT_NAME_FRIENDLY, error_text)
        results.add_failed(
            function_name,
            f"namespace={TEMPORAL_NAMESPACE}; address={TEMPORAL_GRPC_ADDRESS}; error={error_text}",
            response_time_ms,
            test_case=test_case,
        )
        return

    output = (result.stdout or "").strip()
    if "NamespaceInfo.Name" not in output or TEMPORAL_NAMESPACE not in output:
        logger.error("--> %s CLI namespace describe output did not include expected namespace '%s'", COMPONENT_NAME_FRIENDLY, TEMPORAL_NAMESPACE)
        results.add_failed(
            function_name,
            f"namespace={TEMPORAL_NAMESPACE}; address={TEMPORAL_GRPC_ADDRESS}; unexpected describe output",
            response_time_ms,
            test_case=test_case,
        )
        return

    logger.debug("%s CLI namespace describe succeeded for namespace '%s'", COMPONENT_NAME_FRIENDLY, TEMPORAL_NAMESPACE)
    results.add_passed(
        function_name,
        f"namespace={TEMPORAL_NAMESPACE}; address={TEMPORAL_GRPC_ADDRESS}",
        response_time_ms,
        test_case=test_case,
    )


def check_cli_workflow_list(test_case: str = "TC-PRIVATE-TEMPORAL-003") -> None:
    """Use in-cluster temporal CLI to read visibility list (empty list is valid)."""
    function_name: Final[str] = "CLI Workflow List"
    request_started_at: float = perf_counter()

    logger.info(
        "===> Checking %s workflow list via temporal CLI (namespace=%s, address=%s) <===",
        COMPONENT_NAME_FRIENDLY,
        TEMPORAL_NAMESPACE,
        TEMPORAL_GRPC_ADDRESS,
    )

    result = _base.k8s.kubectl(
        "exec",
        "-n",
        TEMPORAL_K8S_NAMESPACE,
        f"deploy/{TEMPORAL_ADMINTOOLS_DEPLOYMENT}",
        "--",
        "temporal",
        "workflow",
        "list",
        "--namespace",
        TEMPORAL_NAMESPACE,
        "--address",
        TEMPORAL_GRPC_ADDRESS,
        "--limit",
        "1",
        "--output",
        "json",
        check=False,
        timeout=60,
    )

    response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
    if result.returncode != 0:
        error_text = (result.stderr or result.stdout or "temporal workflow list failed").strip()
        logger.error("--> %s CLI workflow list failed: %s", COMPONENT_NAME_FRIENDLY, error_text)
        results.add_failed(
            function_name,
            f"namespace={TEMPORAL_NAMESPACE}; address={TEMPORAL_GRPC_ADDRESS}; error={error_text}",
            response_time_ms,
            test_case=test_case,
        )
        return

    output = (result.stdout or "").strip()
    try:
        payload = json.loads(output or "[]")
    except json.JSONDecodeError as exc:
        logger.error("--> %s CLI workflow list JSON parse failed: %s", COMPONENT_NAME_FRIENDLY, exc)
        results.add_failed(
            function_name,
            f"namespace={TEMPORAL_NAMESPACE}; address={TEMPORAL_GRPC_ADDRESS}; JSONDecodeError: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        return

    if isinstance(payload, list):
        logger.debug("%s CLI workflow list returned %d item(s)", COMPONENT_NAME_FRIENDLY, len(payload))
        details = f"namespace={TEMPORAL_NAMESPACE}; address={TEMPORAL_GRPC_ADDRESS}; items={len(payload)}"
    else:
        logger.debug("%s CLI workflow list returned payload type=%s", COMPONENT_NAME_FRIENDLY, type(payload).__name__)
        details = (
            f"namespace={TEMPORAL_NAMESPACE}; address={TEMPORAL_GRPC_ADDRESS}; "
            f"payload_type={type(payload).__name__}"
        )

    results.add_passed(function_name, details, response_time_ms, test_case=test_case)


def check_system_info(test_case: str = "TC-PRIVATE-TEMPORAL-004") -> None:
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


def check_list_namespaces(test_case: str = "TC-PRIVATE-TEMPORAL-005") -> None:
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


def check_namespace(test_case: str = "TC-PRIVATE-TEMPORAL-006") -> None:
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


def check_workflow_visibility_read(test_case: str = "TC-PRIVATE-TEMPORAL-007") -> None:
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
        1. Verify Temporal frontend Kubernetes service exposes expected read ports
        2. Verify in-cluster temporal CLI can describe the configured namespace
        3. Verify in-cluster temporal CLI can list workflow visibility entries
        4. Fetch cluster system info (version, capabilities) via /api/v1/system-info
        5. List all namespaces via /api/v1/namespaces and verify configured namespace exists
        6. Verify the configured namespace via /api/v1/namespaces/{namespace} and validate state
        7. Attempt workflow visibility read via /api/v1/namespaces/{namespace}/workflows?page_size=1

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: Kubernetes frontend service check (read-only via kubectl helper)
    check_k8s_frontend_service()

    # Step 2: In-cluster temporal CLI namespace describe (read-only)
    check_cli_namespace_describe()

    # Step 3: In-cluster temporal CLI workflow list (read-only)
    check_cli_workflow_list()

    # Step 4: System info (also serves as health check - verifies Temporal is reachable)
    check_system_info()

    # Step 5: List namespaces
    check_list_namespaces()

    # Step 6: Namespace check
    check_namespace()

    # Step 7: Workflow visibility read check
    check_workflow_visibility_read()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(temporal_sanity_main))
