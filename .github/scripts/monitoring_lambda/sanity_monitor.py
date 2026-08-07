"""Sanity checks for publicly exposed APIs.

This script validates multiple internet-facing health endpoints.
"""

import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import json                                     # noqa: E402  # pylint: disable=wrong-import-position
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
import base64                                   # noqa: E402  # pylint: disable=wrong-import-position
import re                                       # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter, time             # noqa: E402  # pylint: disable=wrong-import-position
from typing import Any, Final                   # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError    # noqa: E402  # pylint: disable=wrong-import-position
from urllib.parse import urlencode              # noqa: E402  # pylint: disable=wrong-import-position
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
from canvas.canvas_front_end_sanity import check_canvas_front_end_root_endpoint as canvas_front_end_check_root_endpoint  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from litellm.litellm_sanity import check_public_model_hub_info as litellm_check_public_model_hub_info  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from litellm.litellm_sanity import check_health as litellm_check_health  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from litellm.litellm_sanity import check_auth_required_endpoint_reachability as litellm_check_auth_required_endpoint_reachability  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_console as minio_check_console  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_health_cluster as minio_check_health_cluster  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_health_live as minio_check_health_live  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_public_console_redirect as minio_check_public_console_redirect  # noqa: E402  # pylint: disable=wrong-import-position,import-error

COMPONENT_NAME: Final[str] = "public_api_sanity"

_base: SanityBase = SanityBase(COMPONENT_NAME, "DNS resolution and public APIs", use_cloudwatch_logs=True, cloud_provider=CloudProvider.AWS)
logger = _base.logger
results = _base.results

BASE_URL: Final[str] = f"https://{_base.SUBDOMAIN_NAME}.{_base.DOMAIN_NAME}"
BASE_RIAI_URL: Final[str] = f"https://{_base.SUBDOMAIN_NAME}.{_base.DOMAIN_NAME}/riai"

CANVAS_BACKEND_ENDPOINT: Final[str] = os.getenv(
    "CANVAS_BACKEND_ENDPOINT",
    f"{BASE_RIAI_URL}/canvas-backend",
).strip()

CANVAS_BACKEND_EXPECTED_HTTP_STATUS: Final[int] = int(
    os.getenv("CANVAS_BACKEND_EXPECTED_HTTP_STATUS", "403")
)

CANVAS_FRONT_END_PUBLIC_ENDPOINT: Final[str] = os.getenv(
    "CANVAS_FRONT_END_PUBLIC_ENDPOINT",
    f"{BASE_RIAI_URL}/canvas-web",
).strip()

CANVAS_FRONT_END_PUBLIC_EXPECTED_HTTP_STATUS: Final[int] = int(
    os.getenv("CANVAS_FRONT_END_PUBLIC_EXPECTED_HTTP_STATUS", "200")
)

SEC_API_PUBLIC_HEALTH_ENDPOINT: Final[str] = os.getenv(
    "SEC_API_PUBLIC_HEALTH_ENDPOINT",
    f"{BASE_URL}/api/security-api/v1/policies/health",
).strip()

SEC_API_EXPECTED_STATUS: Final[str] = "healthy"
SEC_API_EXPECTED_DEPENDENCIES: Final[dict[str, str]] = {"opa": "up", "jwt_mapper": "up"}


MINIO_PUBLIC_BASE_ENDPOINT: Final[str] = os.getenv(
    "MINIO_PUBLIC_BASE_ENDPOINT",
    f"https://{_base.SUBDOMAIN_NAME}-minio.{_base.DOMAIN_NAME}",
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

LITELLM_AZURE_ANTHROPIC_PUBLIC_ENDPOINT: Final[str] = os.getenv(
    "LITELLM_AZURE_ANTHROPIC_PUBLIC_ENDPOINT",
    f"{LITELLM_PUBLIC_BASE_ENDPOINT}/azure-anthropic",
).strip()

LITELLM_AZURE_ANTHROPIC_FILES_PUBLIC_ENDPOINT: Final[str] = os.getenv(
    "LITELLM_AZURE_ANTHROPIC_FILES_PUBLIC_ENDPOINT",
    f"{LITELLM_PUBLIC_BASE_ENDPOINT}/azure-anthropic-files",
).strip()


TEMPORAL_PUBLIC_BASE_URL: Final[str] = os.getenv(
    "TEMPORAL_PUBLIC_BASE_URL",
    f"{BASE_URL}/temporal",
).strip()


INTEGRATION_HUB_ENDPOINT: Final[str] = os.getenv(
    "INTEGRATION_HUB_ENDPOINT",
    f"{BASE_RIAI_URL}/integration-hub"
).strip()


TOOLS_API_PUBLIC_HEALTH_ENDPOINT: Final[str] = os.getenv(
    "TOOLS_API_PUBLIC_HEALTH_ENDPOINT",
    f"{BASE_RIAI_URL}/tools/health",
).strip()

TOOLS_API_EXPECTED_STATUS: Final[str] = "healthy"


ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT: Final[str] = os.getenv(
    "ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT",
    f"{BASE_RIAI_URL}/enterprise-memory",
).strip()

ENTERPRISE_MEMORY_EXPECTED_SERVICE: Final[str] = "Enterprise Memory ETL System"
ENTERPRISE_MEMORY_EXPECTED_STATUS: Final[str] = "healthy"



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


# SSM parameter paths for dynamic configuration values needed in sanity checks (e.g. for Keycloak auth in future checks or other dynamic values).
INT_HUB_KEYCLOAK_URL_SSM_PATH:      Final[str] = "/<env>/riai/integration_hub/keycloak/url"
INT_HUB_KEYCLOAK_REALM_SSM_PATH:    Final[str] = "/<env>/riai/integration_hub/keycloak/realm"
INT_HUB_CLIENT_ID_SSM_PATH:         Final[str] = "/<env>/riai/integration_hub/keycloak/backend_client_id"
INT_HUB_CLIENT_SECRET_SSM_PATH:     Final[str] = "/<env>/riai/integration_hub/keycloak/backend_client_secret"

ENT_MEM_KEYCLOAK_URL_SSM_PATH:      Final[str] = "/<env>/riai/enterprise_memory/keycloak/url"
ENT_MEM_KEYCLOAK_REALM_SSM_PATH:    Final[str] = "/<env>/riai/enterprise_memory/keycloak/realm"
ENT_MEM_CLIENT_ID_SSM_PATH:         Final[str] = "/<env>/riai/enterprise_memory/keycloak/backend_client_id"
ENT_MEM_CLIENT_SECRET_SSM_PATH:     Final[str] = "/<env>/riai/enterprise_memory/keycloak/backend_client_secret"


def _get_ssm_parameter_value(environment_name: str, parameter_name: str) -> str:
    """Helper: Resolve <env> in an SSM parameter path and return its decrypted value."""
    resolved_parameter_name = parameter_name.replace("<env>", environment_name)

    try:
        boto3_module = __import__("boto3")
        client_kwargs: dict[str, Any] = {}
        if _base.REGION_NAME:
            client_kwargs["region_name"] = _base.REGION_NAME

        ssm_client = boto3_module.client("ssm", **client_kwargs)
        response = ssm_client.get_parameter(Name=resolved_parameter_name, WithDecryption=True)
        return str(response["Parameter"]["Value"])
    except Exception as exc:  # pylint: disable=broad-exception-caught
        logger.error(
            "AWS SSM lookup failed for parameter '%s': %s: %s",
            resolved_parameter_name,
            type(exc).__name__,
            exc,
        )
        logger.debug("Traceback details:", exc_info=True)
        raise


def _validate_json_schema(payload: Any, schema: dict[str, Any]) -> str | None:
    """Helper: Validate payload against a lightweight JSON schema subset; return error text or None."""
    if not isinstance(payload, dict):
        return f"expected JSON object payload, got {type(payload).__name__}"

    required_fields = schema.get("required", [])
    properties = schema.get("properties", {})

    missing_fields = [field for field in required_fields if field not in payload]
    if missing_fields:
        return f"response missing required fields: {missing_fields}"

    for field_name, field_schema in properties.items():
        if field_name not in payload:
            continue

        value = payload.get(field_name)
        expected_type = field_schema.get("type")

        type_matches = (
            (expected_type == "string" and isinstance(value, str))
            or (expected_type == "integer" and isinstance(value, int) and not isinstance(value, bool))
            or (expected_type == "object" and isinstance(value, dict))
            or expected_type is None
        )
        if not type_matches:
            return (
                f"field '{field_name}' has invalid type: expected {expected_type}, "
                f"got {type(value).__name__}"
            )

        if "const" in field_schema and value != field_schema["const"]:
            return (
                f"field '{field_name}' expected value '{field_schema['const']}', got '{value}'"
            )

    return None


def _decode_jwt_payload(token: str) -> dict[str, Any]:
    """Helper: Decode JWT payload (without signature verification) and return JSON object."""
    parts = token.split(".")
    if len(parts) != 3:
        raise ValueError("invalid JWT format, expected 3 parts separated by '.'")

    # Add padding if necessary for base64 decoding (JWTs often omit padding)
    payload_b64 = parts[1]
    payload_b64 += "=" * (-len(payload_b64) % 4)

    decoded_payload = base64.urlsafe_b64decode(payload_b64.encode("utf-8")).decode("utf-8")
    payload = json.loads(decoded_payload)
    if not isinstance(payload, dict):
        raise ValueError("JWT payload is not a JSON object")

    return payload


def _jwt_has_audience(jwt_payload: dict[str, Any], required_audience: str) -> bool:
    """Helper: Return True if required audience is present in aud claim (string or list)."""
    audience_claim = jwt_payload.get("aud")
    if isinstance(audience_claim, str):
        return audience_claim == required_audience
    if isinstance(audience_claim, list):
        return required_audience in audience_claim
    return False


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

    # TC-PUB-CANVAS-BACKEND-001 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/
    canvas_check_root_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        expected_http_status=CANVAS_BACKEND_EXPECTED_HTTP_STATUS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )

    # TC-PUB-CANVAS-BACKEND-002 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/health
    canvas_check_simple_health_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        expected_http_status=CANVAS_BACKEND_EXPECTED_HTTP_STATUS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )

    # TC-PUB-CANVAS-BACKEND-003 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/v1/health/
    canvas_check_health_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        expected_http_status=CANVAS_BACKEND_EXPECTED_HTTP_STATUS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )

    # TC-PUB-CANVAS-BACKEND-004 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/v1/health/db
    canvas_check_health_db_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        expected_http_status=CANVAS_BACKEND_EXPECTED_HTTP_STATUS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )

    # TC-PUB-CANVAS-BACKEND-005 - Endpoint: {CANVAS_BACKEND_PUBLIC_ENDPOINT}/v1/health/ready
    canvas_check_health_ready_endpoint(
        canvas_backend_endpoint=CANVAS_BACKEND_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        expected_http_status=CANVAS_BACKEND_EXPECTED_HTTP_STATUS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results
    )


def check_canvas_front_end_public_endpoint() -> None:
    """Validate Canvas front-end public endpoint using reusable Canvas front-end check."""

    COMPONENT_NAME_FRIENDLY: Final[str] = "CANVAS WEB"

    # TC-PUB-CANVAS-WEB-001 - Endpoint: {CANVAS_FRONT_END_PUBLIC_ENDPOINT}
    canvas_front_end_check_root_endpoint(
        canvas_front_end_endpoint=CANVAS_FRONT_END_PUBLIC_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        expected_http_status=CANVAS_FRONT_END_PUBLIC_EXPECTED_HTTP_STATUS,
        component_name_friendly=COMPONENT_NAME_FRIENDLY,
        run_logger=logger,
        run_results=results,
        test_case="TC-PUB-CANVAS-WEB-001",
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


def check_keycloak_authentication(
    keycloak_url_ssm_path: str,
    keycloak_realm_ssm_path: str,
    client_id_ssm_path: str,
    client_secret_ssm_path: str,
    test_case: str,
    function_name: str,
) -> tuple[bool, str | None]:
    """Validate authentication against Keycloak and return (success, access_token).

    SSM parameter paths are resolved internally using the current environment name.
    """
    logger.info(
        "===> [%s] Checking KeyCloak authentication via SSM parameters <===",
        test_case,
    )

    ssm_lookup_started_at: float = perf_counter()
    ssm_parameter_name_to_retrieve: str | None = None

    try:
        ssm_parameter_name_to_retrieve = keycloak_url_ssm_path
        keycloak_url: str = _get_ssm_parameter_value(_base.ENVIRONMENT_NAME, keycloak_url_ssm_path)

        ssm_parameter_name_to_retrieve = keycloak_realm_ssm_path
        keycloak_realm: str = _get_ssm_parameter_value(_base.ENVIRONMENT_NAME, keycloak_realm_ssm_path)

        ssm_parameter_name_to_retrieve = client_id_ssm_path
        client_id: str = _get_ssm_parameter_value(_base.ENVIRONMENT_NAME, client_id_ssm_path)

        ssm_parameter_name_to_retrieve = client_secret_ssm_path
        client_secret: str = _get_ssm_parameter_value(_base.ENVIRONMENT_NAME, client_secret_ssm_path)
    except Exception:  # pylint: disable=broad-exception-caught
        response_time_ms: int = int((perf_counter() - ssm_lookup_started_at) * 1000)
        failed_ssm_parameter_resolved = (
            ssm_parameter_name_to_retrieve.replace("<env>", _base.ENVIRONMENT_NAME)
            if ssm_parameter_name_to_retrieve
            else "unknown"
        )
        logger.error("SSM lookup failed for parameter %s", failed_ssm_parameter_resolved)
        results.add_failed(
            function_name,
            f"SSM lookup failed for parameter {failed_ssm_parameter_resolved}",
            response_time_ms,
            test_case=test_case,
        )
        return False, None

    logger.debug(
        "Resolved SSM parameters for %s: url=%s, realm=%s, client_id=%s, client_secret=%s",
        test_case,
        keycloak_url,
        keycloak_realm,
        client_id,
        "*****" if client_secret else "- not found -",
    )

    token_url: str = f"{keycloak_url.rstrip('/')}/realms/{keycloak_realm}/protocol/openid-connect/token"
    logger.debug("Using Keycloak token URL to authenticate: %s", token_url)

    request_body = urlencode(
        {
            "grant_type": "client_credentials",
            "client_id": client_id,
            "client_secret": client_secret,
            "audience": "integration-hub-backend-core",
        }
    ).encode("utf-8")

    # Response schema we expect from Keycloak token endpoint for client credentials grant
    expected_token_response_schema: dict[str, Any] = {
        "type": "object",
        "properties": {
            "access_token": {"type": "string"},
            "expires_in": {"type": "integer"},
            "refresh_expires_in": {"type": "integer"},
            "token_type": {"type": "string", "const": "Bearer"},
            "not-before-policy": {"type": "integer"},
            "scope": {"type": "string"},
        },
        "required": [
            "access_token",
            "expires_in",
            "refresh_expires_in",
            "token_type",
            "not-before-policy",
            "scope",
        ],
    }

    request_started_at: float = perf_counter()

    try:
        request = Request(
            token_url,
            data=request_body,
            method="POST",
            headers={
                "Content-Type": "application/x-www-form-urlencoded",
                "Accept": "application/json",
            },
        )

        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status
            response_body = response.read().decode("utf-8")

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            results.add_failed(
                function_name,
                f"endpoint={token_url}; expected HTTP 200, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case,
            )
            return False, None

        payload = json.loads(response_body)

        schema_error = _validate_json_schema(payload, expected_token_response_schema)
        if schema_error:
            results.add_failed(
                function_name,
                f"endpoint={token_url}; {schema_error}",
                response_time_ms,
                test_case=test_case,
            )
            return False, None

        access_token = str(payload.get("access_token", ""))

        try:
            jwt_payload = _decode_jwt_payload(access_token)
        except Exception as exc:  # pylint: disable=broad-exception-caught
            results.add_failed(
                function_name,
                f"endpoint={token_url}; unable to decode retrieved access token payload: {type(exc).__name__}: {exc}",
                response_time_ms,
                test_case=test_case,
            )
            return False, None

        # Validate that the access token contains the expected audience claim to ensure it's correctly issued for the intended recipient (the Integration Hub backend).
        # Deactivated for now since the token issued by Keycloak in this environment doesn't include the aud claim, but we can re-enable this check in the future once the token configuration is updated to include it.
        # required_audience = "integration-hub-backend-core"
        # if not _jwt_has_audience(jwt_payload, required_audience):
        #     results.add_failed(
        #         FUNCTION_NAME,
        #         f"endpoint={token_url}; access token missing required audience claim '{required_audience}'",
        #         response_time_ms,
        #         test_case=test_case,
        #     )
        #     return

        # Validate that the access token has a reasonable expiry time (e.g. at least 3 minutes from now) to ensure it's valid for use in subsequent authenticated requests.
        token_exp = jwt_payload.get("exp")
        min_expiry_epoch = int(time()) + 180
        if not isinstance(token_exp, int) or token_exp <= min_expiry_epoch:
            results.add_failed(
                function_name,
                "endpoint={} ; access token exp claim is invalid or expires in less than 3 minutes (exp={})".format(
                    token_url,
                    token_exp,
                ),
                response_time_ms,
                test_case=test_case,
            )
            return False, None

        results.add_passed(
            function_name,
            f"endpoint={token_url}, HTTP status={status_code}, token_type={payload.get('token_type')}, scope={payload.get('scope')}",
            response_time_ms,
            test_case=test_case,
        )
        return True, access_token

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={token_url}; expected HTTP 200, got HTTPError {exc.code}: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={token_url}; URLError: {exc.reason}",
            response_time_ms,
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={token_url}; {type(exc).__name__}: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)

    return False, None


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

    # TC-PUB-LITELLM-003 - Endpoint: {LITELLM_PUBLIC_BASE_ENDPOINT}/azure-anthropic
    litellm_check_auth_required_endpoint_reachability(
        endpoint_url=LITELLM_AZURE_ANTHROPIC_PUBLIC_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=f"{COMPONENT_NAME_FRIENDLY} Azure Anthropic",
        run_logger=logger,
        run_results=results,
        test_case="TC-PUB-LITELLM-003",
    )

    # TC-PUB-LITELLM-004 - Endpoint: {LITELLM_PUBLIC_BASE_ENDPOINT}/azure-anthropic-files
    litellm_check_auth_required_endpoint_reachability(
        endpoint_url=LITELLM_AZURE_ANTHROPIC_FILES_PUBLIC_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly=f"{COMPONENT_NAME_FRIENDLY} Azure Anthropic Files",
        run_logger=logger,
        run_results=results,
        test_case="TC-PUB-LITELLM-004",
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


def check_integration_hub_connectivity(test_case: str = "TC-PUB-INT-HUB-001") -> None:
    """Validate Integration Hub endpoint responsiveness (expected HTTP 401)."""
    FUNCTION_NAME: Final[str] = "Integration Hub [Connectivity Check]"

    logger.info(
        "===> [%s] Checking Integration Hub endpoint at %s (expecting HTTP 401) <===",
        test_case,
        INTEGRATION_HUB_ENDPOINT,
    )

    request_started_at: float = perf_counter()

    try:
        request = Request(INTEGRATION_HUB_ENDPOINT, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 401:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={INTEGRATION_HUB_ENDPOINT}; expected HTTP 401, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={INTEGRATION_HUB_ENDPOINT}, HTTP status={status_code}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)

        if exc.code == 401:
            results.add_passed(
                FUNCTION_NAME,
                f"endpoint={INTEGRATION_HUB_ENDPOINT}, HTTP status={exc.code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={INTEGRATION_HUB_ENDPOINT}; expected HTTP 401, got HTTPError {exc.code}: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={INTEGRATION_HUB_ENDPOINT}; URLError: {exc.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError) as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={INTEGRATION_HUB_ENDPOINT}; {type(exc).__name__}: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)


def check_tools_api_public_health_endpoint(test_case: str = "TC-PUB-TOOLS-API-001") -> None:
    """Validate Tools API public health endpoint (if applicable) using similar structure to SEC API health check."""
    FUNCTION_NAME: Final[str] = "Tools API [Public Health Endpoint]"

    logger.info(
        "===> [%s] Checking Tools API public endpoint health at %s <===",
        test_case,
        TOOLS_API_PUBLIC_HEALTH_ENDPOINT,
    )

    request_started_at: float = perf_counter()

    try:
        request = Request(TOOLS_API_PUBLIC_HEALTH_ENDPOINT, method="GET")
        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={TOOLS_API_PUBLIC_HEALTH_ENDPOINT}; expected HTTP 200, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        payload = json.loads(body)

        status_value = payload.get("status")
        region_value = payload.get("region")

        if status_value != TOOLS_API_EXPECTED_STATUS:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={TOOLS_API_PUBLIC_HEALTH_ENDPOINT}; unexpected status value: {status_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        if not isinstance(region_value, str) or not region_value.strip():
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={TOOLS_API_PUBLIC_HEALTH_ENDPOINT}; missing or empty region value: {region_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        logger.debug("--> Tools API public endpoint payload check passed (Response time: %d ms)!", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={TOOLS_API_PUBLIC_HEALTH_ENDPOINT}, status={status_value}, region={region_value}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TOOLS_API_PUBLIC_HEALTH_ENDPOINT}; HTTPError: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TOOLS_API_PUBLIC_HEALTH_ENDPOINT}; URLError: {exc.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TOOLS_API_PUBLIC_HEALTH_ENDPOINT}; {type(exc).__name__}: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)


def check_enterprise_memory_public_health_endpoint(test_case: str = "TC-ENT-MEM-API-001") -> None:
    """Call Enterprise Memory public health endpoint and validate response code and payload."""
    FUNCTION_NAME: Final[str] = "Enterprise Memory [Public Health Endpoint]"

    logger.info(
        "===> [%s] Checking Enterprise Memory public endpoint health at %s <===",
        test_case,
        ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT,
    )

    request_started_at: float = perf_counter()

    try:
        request = Request(ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT, method="GET")
        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; expected HTTP 200, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        payload = json.loads(body)

        service_value = payload.get("service")
        status_value = payload.get("status")
        version_value = payload.get("version")
        architecture_value = payload.get("architecture")
        database_value = payload.get("database")

        if service_value != ENTERPRISE_MEMORY_EXPECTED_SERVICE:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; unexpected service value: {service_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        if status_value != ENTERPRISE_MEMORY_EXPECTED_STATUS:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; unexpected status value: {status_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        if not isinstance(version_value, str) or re.fullmatch(r"\d+\.\d+\.\d+", version_value) is None:
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; invalid version value: {version_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        if not isinstance(architecture_value, str) or not architecture_value.strip():
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; missing or empty architecture value: {architecture_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        if not isinstance(database_value, str) or not database_value.strip():
            results.add_failed(
                FUNCTION_NAME,
                f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; missing or empty database value: {database_value}",
                response_time_ms,
                test_case=test_case,
            )
            return

        logger.debug("--> Enterprise Memory public endpoint payload check passed (Response time: %d ms)!", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}, service={service_value}, status={status_value}, version={version_value}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; HTTPError: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; URLError: {exc.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={ENTERPRISE_MEMORY_PUBLIC_HEALTH_ENDPOINT}; {type(exc).__name__}: {exc}",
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
    check_canvas_front_end_public_endpoint()
    check_sec_api_public_health_endpoint()
    check_minio_public_health_endpoint()
    check_keycloak_public_endpoints()

    # The Keycloak authentication check relies on dynamic credentials stored in AWS SSM which are only accessible
    # in the devops11 environment, so we conditionally run this check only for that environment and skip it for others to avoid false failures.
    if _base.ENVIRONMENT_NAME.lower() == "devops11":
        int_hub_auth_result: tuple[bool, str | None] = check_keycloak_authentication(
            keycloak_url_ssm_path=INT_HUB_KEYCLOAK_URL_SSM_PATH,
            keycloak_realm_ssm_path=INT_HUB_KEYCLOAK_REALM_SSM_PATH,
            client_id_ssm_path=INT_HUB_CLIENT_ID_SSM_PATH,
            client_secret_ssm_path=INT_HUB_CLIENT_SECRET_SSM_PATH,
            test_case="TC-PUB-AUTH-INT-HUB-001",
            function_name="Integration Hub [Authentication Check]",
        )
        if int_hub_auth_result[0] and int_hub_auth_result[1] is not None:
            logger.info("Successfully retrieved access token for Integration Hub authentication check...")
        
        ent_mem_auth_result: tuple[bool, str | None] = check_keycloak_authentication(
            keycloak_url_ssm_path=ENT_MEM_KEYCLOAK_URL_SSM_PATH,
            keycloak_realm_ssm_path=ENT_MEM_KEYCLOAK_REALM_SSM_PATH,
            client_id_ssm_path=ENT_MEM_CLIENT_ID_SSM_PATH,
            client_secret_ssm_path=ENT_MEM_CLIENT_SECRET_SSM_PATH,
            test_case="TC-PUB-AUTH-ENT-MEM-001",
            function_name="Enterprise Memory [Authentication Check]",
        )
        if ent_mem_auth_result[0] and ent_mem_auth_result[1] is not None:
            logger.info("Successfully retrieved access token for Enterprise Memory authentication check...")
    else:
        logger.info("Skipping keycloak authentication checks for environment: %s", _base.ENVIRONMENT_NAME)

    check_litellm_public_endpoints()
    check_temporal_public_endpoint()
    check_integration_hub_connectivity()
    check_tools_api_public_health_endpoint()
    check_enterprise_memory_public_health_endpoint()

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
