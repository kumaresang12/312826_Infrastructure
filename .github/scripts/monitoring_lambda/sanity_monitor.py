"""Sanity checks for publicly exposed APIs.

This script validates multiple internet-facing health endpoints.
"""

import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import json                                     # noqa: E402  # pylint: disable=wrong-import-position
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                   # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError    # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import Request, urlopen     # noqa: E402  # pylint: disable=wrong-import-position

from utilities.k8s_command_helpers import CloudProvider # noqa: E402  # pylint: disable=import-error
from utilities.log_formatters import JsonLogFormatter   # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.sanity_base import SanityBase            # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.utility import parse_bool_env            # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.test_result import TestResult            # noqa: E402  # pylint: disable=wrong-import-position,import-error
from keycloak.keycloak_sanity import check_health as keycloak_check_health  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from keycloak.keycloak_sanity import check_openid_configuration as keycloak_check_openid_configuration  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from keycloak.keycloak_sanity import check_realm_info as keycloak_check_realm_info  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from canvas.canvas_backend_sanity import check_canvas_backend_root_endpoint as canvas_check_root_endpoint  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from canvas.canvas_backend_sanity import check_canvas_backend_simple_health_endpoint as canvas_check_simple_health_endpoint  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from canvas.canvas_backend_sanity import check_canvas_backend_health_endpoint as canvas_check_health_endpoint  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from canvas.canvas_backend_sanity import check_canvas_backend_health_db_endpoint as canvas_check_health_db_endpoint  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from canvas.canvas_backend_sanity import check_canvas_backend_health_ready_endpoint as canvas_check_health_ready_endpoint  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from litellm.litellm_sanity import check_public_model_hub_info as litellm_check_public_model_hub_info  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from litellm.litellm_sanity import check_health as litellm_check_health  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_console as minio_check_console  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_health_cluster as minio_check_health_cluster  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_health_live as minio_check_health_live  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_public_console_redirect as minio_check_public_console_redirect  # noqa: E402  # pylint: disable=wrong-import-position,import-error

COMPONENT_NAME: Final[str] = "public_api_sanity"

_base: SanityBase = SanityBase(COMPONENT_NAME, "DNS resolution and public APIs", use_cloudwatch_logs=True, cloud_provider=CloudProvider.AWS)
logger = _base.logger
results = _base.results

BASE_URL: Final[str] = f"https://{_base.ENVIRONMENT_NAME}.riai-le.accenture.com"
BASE_RIAI_URL: Final[str] = f"https://{_base.ENVIRONMENT_NAME}.riai-le.accenture.com/riai"

CANVAS_BACKEND_PUBLIC_ENDPOINT: Final[str] = os.getenv(
    "CANVAS_BACKEND_PUBLIC_ENDPOINT",
    f"{BASE_RIAI_URL}/canvas-backend",
).strip()


SEC_API_PUBLIC_HEALTH_ENDPOINT: Final[str] = os.getenv(
    "SEC_API_PUBLIC_HEALTH_ENDPOINT",
    f"{BASE_URL}/api/security-api/v1/policies/health",
).strip()

SEC_API_EXPECTED_STATUS: Final[str] = "healthy"
SEC_API_EXPECTED_DEPENDENCIES: Final[dict[str, str]] = {"opa": "up", "jwt_mapper": "up"}


MINIO_PUBLIC_BASE_ENDPOINT: Final[str] = os.getenv(
    "MINIO_PUBLIC_BASE_ENDPOINT",
    f"https://{_base.ENVIRONMENT_NAME}-minio.riai-le.accenture.com",
).strip()

MINIO_PUBLIC_CONSOLE_ENDPOINT: Final[str] = os.getenv(
    "MINIO_PUBLIC_CONSOLE_ENDPOINT",
    f"{MINIO_PUBLIC_BASE_ENDPOINT}/minio-console/login",
).strip()

MINIO_PUBLIC_CONSOLE_REDIRECT_SOURCE_ENDPOINT: Final[str] = os.getenv(
    "MINIO_PUBLIC_CONSOLE_REDIRECT_SOURCE_ENDPOINT",
    f"{MINIO_PUBLIC_BASE_ENDPOINT}/minio",
).strip()

MINIO_PUBLIC_CONSOLE_REDIRECT_TARGET_ENDPOINT: Final[str] = os.getenv(
    "MINIO_PUBLIC_CONSOLE_REDIRECT_TARGET_ENDPOINT",
    f"{BASE_URL}/minio-console",
).strip()



KEYCLOAK_PUBLIC_BASE_URL: Final[str] = os.getenv(
    "KEYCLOAK_PUBLIC_BASE_URL",
    f"{BASE_URL}/keycloak",
).strip()
KEYCLOAK_REALM: Final[str] = os.getenv("KEYCLOAK_REALM", "riai-sec").strip()


LITELLM_PUBLIC_BASE_ENDPOINT: Final[str] = os.getenv(
    "LITELLM_PUBLIC_BASE_ENDPOINT",
    f"{BASE_URL}/litellm",
).strip()


TEMPORAL_PUBLIC_BASE_URL: Final[str] = os.getenv(
    "TEMPORAL_PUBLIC_BASE_URL",
    f"{BASE_URL}/temporal",
).strip()


SIMULATED_FAILURE: Final[bool] = parse_bool_env("SIMULATED_FAILURE", default=False)


# Use the same connection timeout for both SEC API and MinIO checks since they are expected to be similarly responsive.
REQUEST_TIMEOUT_SECONDS: Final[int] = int(os.getenv("CONNECTION_TIMEOUT", "15"))


BROWSER_LIKE_REQUEST_HEADERS: Final[dict[str, str]] = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/123.0.0.0 Safari/537.36"
    ),
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "en-US,en;q=0.9",
}


def check_base_url() -> None:
    """Validate base URL exposure behavior (expected HTTP 404)."""
    FUNCTION_NAME: Final[str] = "Base URL [Exposure Check]"
    TEST_CASE: Final[str] = "TC-PUB-BASE-URL-001"

    logger.info("===> [%s] Checking base URL endpoint at %s (expecting HTTP 404) <===", TEST_CASE, BASE_URL)

    request_started_at: float = perf_counter()

    try:
        request = Request(BASE_URL, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 404:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={BASE_URL}; expected HTTP 404, got HTTP {status_code}",
                response_time_ms,
                test_case=TEST_CASE,
            )
            return

        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={BASE_URL}, HTTP status={status_code}",
            response_time_ms,
            test_case=TEST_CASE,
        )

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)

        if exc.code == 404:
            logger.debug("--> Base URL exposure check passed via HTTPError 404 (Response time: %d ms)", response_time_ms)
            results.add_passed(
                FUNCTION_NAME,
                f"endpoint={BASE_URL}, HTTP status={exc.code}",
                response_time_ms,
                test_case=TEST_CASE,
            )
            return

        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={BASE_URL}; expected HTTP 404, got HTTPError {exc.code}: {exc}",
            response_time_ms,
            test_case=TEST_CASE,
        )
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={BASE_URL}; URLError: {exc.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=TEST_CASE,
        )
        logger.debug("Traceback details:", exc_info=True)
    except OSError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={BASE_URL}; {type(exc).__name__}: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=TEST_CASE,
        )
        logger.debug("Traceback details:", exc_info=True)


def check_base_riai_url() -> None:
    """Validate /riai URL exposure behavior (expected HTTP 404)."""
    FUNCTION_NAME: Final[str] = "RIAI Base URL [Exposure Check]"
    TEST_CASE: Final[str] = "TC-PUB-BASE-RIAI-URL-001"

    logger.info(
        "===> [%s] Checking base RIAI URL endpoint at %s (expecting HTTP 404) <===",
        TEST_CASE,
        BASE_RIAI_URL,
    )

    request_started_at: float = perf_counter()

    try:
        request = Request(BASE_RIAI_URL, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 404:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={BASE_RIAI_URL}; expected HTTP 404, got HTTP {status_code}",
                response_time_ms,
                test_case=TEST_CASE,
            )
            return

        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={BASE_RIAI_URL}, HTTP status={status_code}",
            response_time_ms,
            test_case=TEST_CASE,
        )

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)

        if exc.code == 404:
            logger.debug("--> Base RIAI URL exposure check passed via HTTPError 404 (Response time: %d ms)", response_time_ms)
            results.add_passed(
                FUNCTION_NAME,
                f"endpoint={BASE_RIAI_URL}, HTTP status={exc.code}",
                response_time_ms,
                test_case=TEST_CASE,
            )
            return

        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={BASE_RIAI_URL}; expected HTTP 404, got HTTPError {exc.code}: {exc}",
            response_time_ms,
            test_case=TEST_CASE,
        )
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={BASE_RIAI_URL}; URLError: {exc.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=TEST_CASE,
        )
        logger.debug("Traceback details:", exc_info=True)
    except OSError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={BASE_RIAI_URL}; {type(exc).__name__}: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=TEST_CASE,
        )
        logger.debug("Traceback details:", exc_info=True)


def check_canvas_backend_public_endpoints() -> None:
    """Validate Canvas backend public endpoints using reusable Canvas checks."""

    COMPONENT_NAME_FRIENDLY: Final[str] = "CANVAS"

    # TC-PUB-CANVAS-001 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/
    canvas_check_root_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_PUBLIC_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )

    # TC-PUB-CANVAS-002 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/health
    canvas_check_simple_health_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_PUBLIC_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )

    # TC-PUB-CANVAS-003 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/v1/health/
    canvas_check_health_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_PUBLIC_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )

    # TC-PUB-CANVAS-004 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/v1/health/db
    canvas_check_health_db_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_PUBLIC_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )

    # TC-PUB-CANVAS-005 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/v1/health/ready
    canvas_check_health_ready_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_PUBLIC_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )


def check_sec_api_public_health_endpoint(test_case: str = "TC-PUB-SEC-API-001") -> None:
    """Call the SEC API public health endpoint and validate response code and payload."""
    FUNCTION_NAME: Final[str] = "SEC API [Public Health Endpoint]"

    logger.info(
        "===> [%s] Checking SEC API public endpoint health at %s <===",
        test_case,
        SEC_API_PUBLIC_HEALTH_ENDPOINT,
    )

    request_started_at: float = perf_counter()

    try:
        request = Request(SEC_API_PUBLIC_HEALTH_ENDPOINT, method="GET")
        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={SEC_API_PUBLIC_HEALTH_ENDPOINT}; expected HTTP 200, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        payload = json.loads(body)

        status_value = payload.get("status")
        timestamp_value = payload.get("timestamp")
        dependencies_value = payload.get("dependencies")

        if status_value != SEC_API_EXPECTED_STATUS:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={SEC_API_PUBLIC_HEALTH_ENDPOINT}; unexpected status value: {status_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        if not isinstance(timestamp_value, int) or timestamp_value <= 0:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={SEC_API_PUBLIC_HEALTH_ENDPOINT}; unexpected timestamp value: {timestamp_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        if dependencies_value != SEC_API_EXPECTED_DEPENDENCIES:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={SEC_API_PUBLIC_HEALTH_ENDPOINT}; unexpected dependencies value: {dependencies_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        logger.debug("--> SEC API public endpoint payload check passed (Response time: %d ms)!", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={SEC_API_PUBLIC_HEALTH_ENDPOINT}, status={status_value}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={SEC_API_PUBLIC_HEALTH_ENDPOINT}; HTTPError: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={SEC_API_PUBLIC_HEALTH_ENDPOINT}; URLError: {exc.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={SEC_API_PUBLIC_HEALTH_ENDPOINT}; {type(exc).__name__}: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)


def check_minio_public_health_endpoint() -> None:
    """Validate MinIO public health and console reachability using reusable MinIO checks."""
    
    COMPONENT_NAME_FRIENDLY: Final[str] = "MinIO"
    
    # TC-PUB-MINIO-001 - Endpoint: {MINIO_PUBLIC_BASE_ENDPOINT}/minio/health/live
    minio_check_health_live(
        minio_endpoint=MINIO_PUBLIC_BASE_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
    )

    # TC-PUB-MINIO-002 - Endpoint: {MINIO_PUBLIC_BASE_ENDPOINT}/minio/health/cluster
    minio_check_health_cluster(
        minio_endpoint=MINIO_PUBLIC_BASE_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
    )

    # TC-PUB-MINIO-003 - Endpoint: {MINIO_PUBLIC_CONSOLE_ENDPOINT}
    minio_check_console(
        minio_console_endpoint=MINIO_PUBLIC_CONSOLE_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
    )

    # Additional check to validate that the /minio/ path correctly redirects to the public console login page
    # and that the login page loads successfully.
    # TC-PUB-MINIO-004 - Endpoint: {MINIO_PUBLIC_CONSOLE_REDIRECT_SOURCE_ENDPOINT} -> {MINIO_PUBLIC_CONSOLE_REDIRECT_TARGET_ENDPOINT}
    minio_check_public_console_redirect(
        minio_console_redirect_source_endpoint=MINIO_PUBLIC_CONSOLE_REDIRECT_SOURCE_ENDPOINT,
        minio_console_redirect_target_endpoint=MINIO_PUBLIC_CONSOLE_REDIRECT_TARGET_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
        request_headers=BROWSER_LIKE_REQUEST_HEADERS,
    )


def check_keycloak_public_endpoints() -> None:
    """Validate Keycloak public endpoints using reusable keycloak_sanity checks."""
    
    COMPONENT_NAME_FRIENDLY: Final[str] = "KeyCloak"
    
    # TC-PUB-KEYCLOAK-001 - Endpoint: {KEYCLOAK_PUBLIC_BASE_URL}/health/ready and /health/live
    keycloak_check_health(
        keycloak_base_url=KEYCLOAK_PUBLIC_BASE_URL,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
    )

    # TC-PUB-KEYCLOAK-002 - Endpoint: {KEYCLOAK_PUBLIC_BASE_URL}/realms/{KEYCLOAK_REALM}/.well-known/openid-configuration
    keycloak_check_openid_configuration(
        keycloak_base_url=KEYCLOAK_PUBLIC_BASE_URL,
        keycloak_realm=KEYCLOAK_REALM,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
        expected_issuer_suffix=f"/realms/{KEYCLOAK_REALM}",
    )

    # TC-PUB-KEYCLOAK-003 - Endpoint: {KEYCLOAK_PUBLIC_BASE_URL}/admin/realms/{KEYCLOAK_REALM}
    keycloak_check_realm_info(
        keycloak_base_url=KEYCLOAK_PUBLIC_BASE_URL,
        keycloak_realm=KEYCLOAK_REALM,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
    )


def check_litellm_public_endpoints() -> None:
    """Validate LiteLLM public endpoints using reusable LiteLLM sanity checks."""
    
    COMPONENT_NAME_FRIENDLY: Final[str] = "LiteLLM"
    
    # TC-PUB-LITELLM-001 - Endpoint: {LITELLM_PUBLIC_BASE_ENDPOINT}/litellm/public/model_hub/info
    litellm_check_public_model_hub_info(
        litellm_endpoint=LITELLM_PUBLIC_BASE_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
    )

    # TC-PUB-LITELLM-002 - Endpoint: {LITELLM_PUBLIC_BASE_ENDPOINT}/litellm/health/liveliness and /litellm/health/readiness
    litellm_check_health(
        litellm_endpoint=LITELLM_PUBLIC_BASE_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
    )


def check_temporal_public_endpoint(test_case: str = "TC-PUB-TEMPORAL-001") -> None:
    """Validate that the Temporal public login endpoint is reachable and returns HTTP 200."""
    FUNCTION_NAME: Final[str] = "Temporal [Login Endpoint]"

    logger.info("===> [%s] Checking Temporal public login endpoint at %s <===", test_case, TEMPORAL_PUBLIC_BASE_URL)

    request_started_at: float = perf_counter()

    try:
        request = Request(TEMPORAL_PUBLIC_BASE_URL, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={TEMPORAL_PUBLIC_BASE_URL}; expected HTTP 200, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        logger.debug("--> Temporal public login endpoint check passed (Response time: %d ms)", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={TEMPORAL_PUBLIC_BASE_URL}, HTTP status={status_code}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TEMPORAL_PUBLIC_BASE_URL}; HTTPError: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TEMPORAL_PUBLIC_BASE_URL}; URLError: {exc.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError) as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TEMPORAL_PUBLIC_BASE_URL}; {type(exc).__name__}: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)


def check_simulated_failure(test_case: str = "TC-SIM-FAIL-001") -> None:
    """Simulate a failure case for testing purposes."""
    FUNCTION_NAME: Final[str] = "Simulated Failure [Only Test]"

    logger.info("===> [%s] Running simulated failure check <===", test_case)

    errors: list[tuple[str, str]] = [
        ("Simulated failure #1", "Status Code error: Endpoint returned unexpected status code 511 instead of 200"),
        ("Simulated failure #2", "Field error: Response payload is missing expected fields 'agent_name' - unable to parse response"),
        ("Simulated failure #3", "Unexpected: Unable to connect to endpoint due to network error; connection refused with no response received"),
        ("Simulated failure #4", "Time out: Response time exceeded threshold; endpoint is too slow or unresponsive; the request timed out after waiting for 30 seconds without a response"),
        ("Simulated failure #5", "Critical: Unexpected error occurred while calling endpoint; JSON decode error due to malformed response body that is not valid JSON"),
        ("Simulated failure #6", "Auth error: Authentication failed when accessing endpoint; received HTTP 401 Unauthorized, indicating invalid credentials or missing authentication token"),
    ]

    error_idx: int = random.randint(0, len(errors) - 1)  # Randomly pick an error reason
    response_time_ms: int = random.randint(10, 500)  # Simulate a response time between 10ms and 500ms

    logger.error("Simulated failure occurred: %s, details: %s", errors[error_idx][0], errors[error_idx][1])

    results.add_failed(
        FUNCTION_NAME,
        f"Simulated failure for testing purposes: {errors[error_idx][0]}",
        response_time_ms,
        test_case=test_case,
    )
    results.add_skipped(
        "Simulated Dependent Check [Only Test]",
        f"Dependent check skipped due to {errors[error_idx][0]}",
        response_time_ms,
        test_case=test_case,
    )


def sanity_monitor_main(simulated_failure: bool = SIMULATED_FAILURE) -> None:
    """Run monitor sanity checks and print summary results."""
    
    _base.context_info()

    # Exclude devops11 from base URL exposure checks since it has a known exception due to hosting configuration
    # which exposes LiteLLM directly at the root domain and does not return HTTP 404 for the base URL.
    # This is a known and accepted exception for this specific environment.
    if _base.ENVIRONMENT_NAME.lower() != "devops11":
        check_base_url()
        check_base_riai_url()
    else:
        logger.info("Skipping base URL exposure checks for environment: %s", _base.ENVIRONMENT_NAME)

    check_canvas_backend_public_endpoints()
    check_sec_api_public_health_endpoint()
    check_minio_public_health_endpoint()
    check_keycloak_public_endpoints()
    check_litellm_public_endpoints()
    check_temporal_public_endpoint()

    # Optionally run a simulated failure to validate alerting and downstream processing.
    logger.info("Simulated failure flag is set to: %s", simulated_failure)
    if simulated_failure:
        check_simulated_failure()

    results.print_results()


def run_sanity_monitor(run_id: str | None = None) -> tuple[str, str, TestResult]:
    """Execute sanity checks and return full result object for downstream summary handling."""
    
    # If a run ID is provided, ensure it's included in JSON-formatted monitoring logs.
    if run_id:
        for handler in logger.handlers:
            formatter = handler.formatter
            if isinstance(formatter, JsonLogFormatter):
                formatter.set_default_run_id(run_id)

    # Run the main sanity monitor function which executes all checks and populates results.
    sanity_monitor_main()
    
    return _base.ENVIRONMENT_NAME, _base.REGION_NAME, results


if __name__ == "__main__":
    sanity_results = run_sanity_monitor()
    sys.exit(sanity_results[2].get_return_code())
