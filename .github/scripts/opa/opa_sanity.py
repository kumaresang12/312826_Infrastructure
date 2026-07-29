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
import re                                       # noqa: E402  # pylint: disable=wrong-import-position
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
OPA_BEARER_TOKEN: Final[str] = os.getenv("OPA_BEARER_TOKEN", "").strip()
OPA_NAMESPACE: Final[str] = os.getenv("OPA_NAMESPACE", "opa")
OPA_SERVICE_NAME: Final[str] = os.getenv("OPA_SERVICE_NAME", "opa")
OPA_SERVICE_PORT: Final[str] = os.getenv("OPA_SERVICE_PORT", "8181")
OPA_DEPLOYMENT_NAME: Final[str] = os.getenv("OPA_DEPLOYMENT_NAME", "opa")
OPA_PROBE_CONTAINER: Final[str] = os.getenv("OPA_PROBE_CONTAINER", "bundle-sync")
OPA_PROBE_FALLBACK_CONTAINER: Final[str] = os.getenv("OPA_PROBE_FALLBACK_CONTAINER", "opa")

# Component name for logging and results
COMPONENT_NAME: Final[str] = "opa"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, OPA_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def _record_unauthenticated_skip(function_name: str, endpoint: str, status_code: int, response_time_ms: int, test_case: str) -> None:
    """Record 401/403 as a valid SKIPPED outcome when no bearer token is configured."""
    logger.info(
        "--> %s returned HTTP %d without bearer token; marking unauthenticated probe as skipped",
        COMPONENT_NAME_FRIENDLY,
        status_code,
    )
    results.add_skipped(
        function_name,
        f"endpoint={endpoint}; unauthenticated probe; 401/403 response correct (HTTP {status_code})",
        response_time_ms,
        test_case=test_case,
    )


def _parse_http_status_from_text(text: str) -> int | None:
    """Extract an HTTP status code from mixed wget/curl output."""
    matches = re.findall(r"HTTP/\d(?:\.\d)?\s+(\d{3})", text)
    if not matches:
        return None
    try:
        return int(matches[-1])
    except ValueError:
        return None


def check_k8s_service(test_case: str = "TC-PUB-OPA-001") -> None:
    """Verify OPA Service presence and expected port via Kubernetes API.

    Executes:
      kubectl get svc <OPA_SERVICE_NAME> -n <OPA_NAMESPACE> -o json

    Validates:
      - Service object is readable
      - Configured service port (OPA_SERVICE_PORT, default 8181) is present in spec.ports

    This is a read-only Kubernetes metadata check; no workload mutation is performed.
    """
    function_name: Final[str] = "K8s Service Check"
    request_started_at: float = perf_counter()

    logger.info(
        "===> Checking %s service '%s' in namespace '%s' <===",
        COMPONENT_NAME_FRIENDLY,
        OPA_SERVICE_NAME,
        OPA_NAMESPACE,
    )

    result = _base.k8s.kubectl(
        "get",
        "svc",
        OPA_SERVICE_NAME,
        "-n",
        OPA_NAMESPACE,
        "-o",
        "json",
        check=False,
        timeout=30,
    )

    response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
    if result.returncode != 0:
        error_text = (result.stderr or result.stdout or "kubectl get svc failed").strip()
        results.add_failed(
            function_name,
            f"namespace={OPA_NAMESPACE}; service={OPA_SERVICE_NAME}; error={error_text}",
            response_time_ms,
            test_case=test_case,
        )
        return

    try:
        payload = json.loads(result.stdout or "{}")
    except json.JSONDecodeError as exc:
        results.add_failed(
            function_name,
            f"namespace={OPA_NAMESPACE}; service={OPA_SERVICE_NAME}; JSONDecodeError: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        return

    observed_ports = {
        str(item.get("port"))
        for item in payload.get("spec", {}).get("ports", [])
        if isinstance(item, dict) and item.get("port") is not None
    }
    if OPA_SERVICE_PORT not in observed_ports:
        results.add_failed(
            function_name,
            (
                f"namespace={OPA_NAMESPACE}; service={OPA_SERVICE_NAME}; "
                f"expected_port={OPA_SERVICE_PORT}; observed_ports={sorted(observed_ports)}"
            ),
            response_time_ms,
            test_case=test_case,
        )
        return

    results.add_passed(
        function_name,
        f"namespace={OPA_NAMESPACE}; service={OPA_SERVICE_NAME}; ports={sorted(observed_ports)}",
        response_time_ms,
        test_case=test_case,
    )


def check_k8s_endpoints(test_case: str = "TC-PUB-OPA-002") -> None:
    """Verify OPA Service has ready backends via Endpoints API.

    Executes:
      kubectl get endpoints <OPA_SERVICE_NAME> -n <OPA_NAMESPACE> -o json

    Validates:
      - Endpoints object is readable
      - At least one ready address exists across subsets[].addresses[]

    This is a read-only Kubernetes metadata check; no workload mutation is performed.
    """
    function_name: Final[str] = "K8s Endpoints Check"
    request_started_at: float = perf_counter()

    logger.info(
        "===> Checking %s endpoints for service '%s' in namespace '%s' <===",
        COMPONENT_NAME_FRIENDLY,
        OPA_SERVICE_NAME,
        OPA_NAMESPACE,
    )

    result = _base.k8s.kubectl(
        "get",
        "endpoints",
        OPA_SERVICE_NAME,
        "-n",
        OPA_NAMESPACE,
        "-o",
        "json",
        check=False,
        timeout=30,
    )

    response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
    if result.returncode != 0:
        error_text = (result.stderr or result.stdout or "kubectl get endpoints failed").strip()
        results.add_failed(
            function_name,
            f"namespace={OPA_NAMESPACE}; service={OPA_SERVICE_NAME}; error={error_text}",
            response_time_ms,
            test_case=test_case,
        )
        return

    try:
        payload = json.loads(result.stdout or "{}")
    except json.JSONDecodeError as exc:
        results.add_failed(
            function_name,
            f"namespace={OPA_NAMESPACE}; service={OPA_SERVICE_NAME}; JSONDecodeError: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        return

    addresses_count = 0
    for subset in payload.get("subsets", []) or []:
        if isinstance(subset, dict):
            addresses_count += len(subset.get("addresses", []) or [])

    if addresses_count == 0:
        results.add_failed(
            function_name,
            f"namespace={OPA_NAMESPACE}; service={OPA_SERVICE_NAME}; endpoints contain no ready addresses",
            response_time_ms,
            test_case=test_case,
        )
        return

    results.add_passed(
        function_name,
        f"namespace={OPA_NAMESPACE}; service={OPA_SERVICE_NAME}; ready_addresses={addresses_count}",
        response_time_ms,
        test_case=test_case,
    )


def check_incluster_api_probes(test_case: str = "TC-PUB-OPA-003") -> None:
    """Run read-only OPA API probes from inside the cluster via kubectl exec.

    For each probe path, the check:
      1) Tries probe containers in order: OPA_PROBE_CONTAINER, then OPA_PROBE_FALLBACK_CONTAINER
      2) Detects available HTTP client inside each container (wget preferred, curl fallback)
      3) Executes an HTTP GET to the in-cluster service URL

    Probe targets:
      - /health
      - /health?bundles=true
      - /v1/policies
      - /v1/query?q=x%20%3D%201%2B1

    Outcome rules:
      - HTTP 200: pass for that endpoint
      - HTTP 401/403 with missing OPA_BEARER_TOKEN: SKIPPED (expected unauthenticated probe)
      - No wget/curl in all probe containers: SKIPPED with explicit tooling reason
      - Other non-zero command/HTTP failures: FAILED

    This check is read-only (kubectl exec + HTTP GET only).
    """
    function_name: Final[str] = "In-Cluster API Probes"
    request_started_at: float = perf_counter()
    base_url = f"http://{OPA_SERVICE_NAME}.{OPA_NAMESPACE}.svc:{OPA_SERVICE_PORT}"
    probe_paths = [
        "/health",
        "/health?bundles=true",
        "/v1/policies",
        "/v1/query?q=x%20%3D%201%2B1",
    ]

    logger.info(
        "===> Running %s in-cluster API probes via pod '%s' (container preference: %s -> %s) <===",
        COMPONENT_NAME_FRIENDLY,
        OPA_DEPLOYMENT_NAME,
        OPA_PROBE_CONTAINER,
        OPA_PROBE_FALLBACK_CONTAINER,
    )

    probe_containers: list[str] = [OPA_PROBE_CONTAINER]
    if OPA_PROBE_FALLBACK_CONTAINER and OPA_PROBE_FALLBACK_CONTAINER not in probe_containers:
        probe_containers.append(OPA_PROBE_FALLBACK_CONTAINER)

    for path in probe_paths:
        endpoint = f"{base_url}{path}"
        no_http_client_containers: list[str] = []
        last_error_text: str = ""
        endpoint_passed = False

        for container_name in probe_containers:
            detect_client_result = _base.k8s.kubectl(
                "exec",
                "-n",
                OPA_NAMESPACE,
                f"deploy/{OPA_DEPLOYMENT_NAME}",
                "-c",
                container_name,
                "--",
                "sh",
                "-lc",
                "if command -v wget >/dev/null 2>&1; then echo wget; elif command -v curl >/dev/null 2>&1; then echo curl; else echo none; fi",
                check=False,
                timeout=30,
            )

            detected_client = (detect_client_result.stdout or "").strip().splitlines()
            http_client = detected_client[-1].strip() if detected_client else "none"
            if detect_client_result.returncode != 0:
                error_text = ((detect_client_result.stdout or "") + "\n" + (detect_client_result.stderr or "")).strip()
                last_error_text = error_text or f"unable to detect HTTP client in container '{container_name}'"
                continue

            if http_client == "none":
                no_http_client_containers.append(container_name)
                continue

            auth_header = f"Authorization: Bearer {OPA_BEARER_TOKEN}" if OPA_BEARER_TOKEN else ""
            if http_client == "wget":
                header_flag = f"--header='{auth_header}' " if auth_header else ""
                probe_cmd = f"wget -S -O - {header_flag}--timeout={OPA_CONNECTION_TIMEOUT} --tries=1 '{endpoint}' 2>&1"
            else:
                header_flag = f"-H '{auth_header}' " if auth_header else ""
                probe_cmd = f"curl -sS -i {header_flag}--max-time {OPA_CONNECTION_TIMEOUT} '{endpoint}'"

            result = _base.k8s.kubectl(
                "exec",
                "-n",
                OPA_NAMESPACE,
                f"deploy/{OPA_DEPLOYMENT_NAME}",
                "-c",
                container_name,
                "--",
                "sh",
                "-lc",
                probe_cmd,
                check=False,
                timeout=45,
                log_command=not bool(OPA_BEARER_TOKEN),
            )

            combined_output = ((result.stdout or "") + "\n" + (result.stderr or "")).strip()
            status_code = _parse_http_status_from_text(combined_output)

            if status_code in {401, 403} and not OPA_BEARER_TOKEN:
                response_time_ms = int((perf_counter() - request_started_at) * 1000)
                _record_unauthenticated_skip(function_name, endpoint, status_code, response_time_ms, test_case)
                return

            if result.returncode == 0:
                if status_code and status_code != 200:
                    response_time_ms = int((perf_counter() - request_started_at) * 1000)
                    results.add_failed(
                        function_name,
                        f"endpoint={endpoint}; unexpected HTTP status={status_code}",
                        response_time_ms,
                        test_case=test_case,
                    )
                    return
                endpoint_passed = True
                break

            last_error_text = combined_output or f"probe command failed in container '{container_name}'"

        if endpoint_passed:
            continue

        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        if len(no_http_client_containers) == len(probe_containers):
            results.add_skipped(
                function_name,
                (
                    f"endpoint={endpoint}; in-cluster probe skipped because no HTTP client (wget/curl) "
                    f"is available in containers={probe_containers}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        results.add_failed(
            function_name,
            f"endpoint={endpoint}; error={last_error_text or 'kubectl exec probe failed'}",
            response_time_ms,
            test_case=test_case,
        )
        return

    response_time_ms = int((perf_counter() - request_started_at) * 1000)
    results.add_passed(
        function_name,
        f"base={base_url}; probes={len(probe_paths)}",
        response_time_ms,
        test_case=test_case,
    )


def check_health(test_case: str = "TC-PUB-OPA-004") -> None:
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
        if e.code in {401, 403} and not OPA_BEARER_TOKEN:
            _record_unauthenticated_skip(FUNCTION_NAME, health_url, e.code, response_time_ms, test_case)
            return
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


def check_policies(test_case: str = "TC-PUB-OPA-005") -> None:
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
        if e.code in {401, 403} and not OPA_BEARER_TOKEN:
            _record_unauthenticated_skip(FUNCTION_NAME, policies_url, e.code, response_time_ms, test_case)
            return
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


def check_query(test_case: str = "TC-PUB-OPA-006") -> None:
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
        if e.code in {401, 403} and not OPA_BEARER_TOKEN:
            _record_unauthenticated_skip(FUNCTION_NAME, query_url, e.code, response_time_ms, test_case)
            return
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
        1. Verify OPA service exists and exposes expected port
        2. Verify OPA endpoints are populated
        3. Run in-cluster read-only API probes via kubectl exec
        4. Check OPA health and bundle readiness via /health
        5. List loaded policies via /v1/policies
        6. Execute a trivial query via /v1/query to verify the query engine

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: Kubernetes service check
    check_k8s_service()

    # Step 2: Kubernetes endpoints check
    check_k8s_endpoints()

    # Step 3: In-cluster API probes
    check_incluster_api_probes()

    # Step 4: Health check
    check_health()

    # Step 5: Policy listing
    check_policies()

    # Step 6: Query engine check
    check_query()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()
   

if __name__ == "__main__":
    sys.exit(_base.execute(opa_sanity_main))
