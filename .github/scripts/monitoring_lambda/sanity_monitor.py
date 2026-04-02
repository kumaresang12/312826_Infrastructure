"""Sanity checks for publicly exposed APIs.

This script validates multiple internet-facing health endpoints.
"""

import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import json                                     # noqa: E402  # pylint: disable=wrong-import-position
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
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
from litellm.litellm_sanity import check_public_model_hub_info as litellm_check_public_model_hub_info  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_health_cluster as minio_check_health_cluster  # noqa: E402  # pylint: disable=wrong-import-position,import-error
from minio.minio_sanity import check_health_live as minio_check_health_live  # noqa: E402  # pylint: disable=wrong-import-position,import-error

COMPONENT_NAME: Final[str] = "public_api_sanity"

_base: SanityBase = SanityBase(COMPONENT_NAME, "DNS resolution and public APIs", use_cloudwatch_logs=True, cloud_provider=CloudProvider.AWS)
logger = _base.logger
results = _base.results

OPA_PUBLIC_HEALTH_ENDPOINT: Final[str] = os.getenv(
    "OPA_PUBLIC_HEALTH_ENDPOINT",
    f"https://{_base.ENVIRONMENT_NAME}.riai-le.accenture.com/api/security-api/v1/policies/health",
).strip()

OPA_EXPECTED_STATUS: Final[str] = "healthy"
OPA_EXPECTED_DEPENDENCIES: Final[dict[str, str]] = {"opa": "up", "jwt_mapper": "up"}


MINIO_PUBLIC_BASE_ENDPOINT: Final[str] = os.getenv(
    "MINIO_PUBLIC_BASE_ENDPOINT",
    f"http://{_base.ENVIRONMENT_NAME}-minio.riai-le.accenture.com",
).strip()


KEYCLOAK_PUBLIC_BASE_URL: Final[str] = os.getenv(
    "KEYCLOAK_PUBLIC_BASE_URL",
    f"https://{_base.ENVIRONMENT_NAME}.riai-le.accenture.com/keycloak",
).strip()
KEYCLOAK_REALM: Final[str] = os.getenv("KEYCLOAK_REALM", "riai-sec").strip()


LITELLM_PUBLIC_BASE_ENDPOINT: Final[str] = os.getenv(
    "LITELLM_PUBLIC_BASE_ENDPOINT",
    f"http://{_base.ENVIRONMENT_NAME}.riai-le.accenture.com",
).strip()


SIMULATED_FAILURE: Final[bool] = parse_bool_env("SIMULATED_FAILURE", default=False)

#    https://devops11.riai-le.accenture.com/api/v1/system-info


# Use the same connection timeout for both OPA and MinIO checks since they are expected to be similarly responsive.
REQUEST_TIMEOUT_SECONDS: Final[int] = int(
    os.getenv("PUBLIC_API_CONNECTION_TIMEOUT", os.getenv("CONNECTION_TIMEOUT", "15"))
)


def check_opa_public_health_endpoint() -> None:
    """Call the OPA public health endpoint and validate response code and payload."""
    function_name: Final[str] = "OPA [Public Health Endpoint]"

    logger.info("===> Checking OPA public endpoint health at %s <===", OPA_PUBLIC_HEALTH_ENDPOINT)

    try:
        request = Request(OPA_PUBLIC_HEALTH_ENDPOINT, method="GET")
        with urlopen(request, timeout=REQUEST_TIMEOUT_SECONDS) as response:
            status_code = response.status
            body = response.read().decode("utf-8")

        if status_code != 200:
            results.add_failed(
                function_name,
                f"endpoint={OPA_PUBLIC_HEALTH_ENDPOINT}; expected HTTP 200, got HTTP {status_code}",
            )
            return

        payload = json.loads(body)

        status_value = payload.get("status")
        timestamp_value = payload.get("timestamp")
        dependencies_value = payload.get("dependencies")

        if status_value != OPA_EXPECTED_STATUS:
            results.add_failed(
                function_name,
                f"endpoint={OPA_PUBLIC_HEALTH_ENDPOINT}; unexpected status value: {status_value}",
            )
            return

        if not isinstance(timestamp_value, int) or timestamp_value <= 0:
            results.add_failed(
                function_name,
                f"endpoint={OPA_PUBLIC_HEALTH_ENDPOINT}; unexpected timestamp value: {timestamp_value}",
            )
            return

        if dependencies_value != OPA_EXPECTED_DEPENDENCIES:
            results.add_failed(
                function_name,
                f"endpoint={OPA_PUBLIC_HEALTH_ENDPOINT}; unexpected dependencies value: {dependencies_value}",
            )
            return

        logger.debug("--> OPA public endpoint payload is valid: %s", payload)
        results.add_passed(function_name, f"endpoint={OPA_PUBLIC_HEALTH_ENDPOINT}")

    except HTTPError as exc:
        results.add_failed(function_name, f"endpoint={OPA_PUBLIC_HEALTH_ENDPOINT}; HTTPError: {exc}")
        logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        results.add_failed(function_name, f"endpoint={OPA_PUBLIC_HEALTH_ENDPOINT}; URLError: {exc.reason}")
        logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        results.add_failed(
            function_name,
            f"endpoint={OPA_PUBLIC_HEALTH_ENDPOINT}; {type(exc).__name__}: {exc}",
        )
        logger.debug("Traceback details:", exc_info=True)


def check_minio_public_health_endpoint() -> None:
    """Validate MinIO public liveness and cluster health using reusable MinIO checks."""
    minio_check_health_live(
        minio_endpoint=MINIO_PUBLIC_BASE_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly="MINIO",
        run_logger=logger,
        run_results=results,
    )

    minio_check_health_cluster(
        minio_endpoint=MINIO_PUBLIC_BASE_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly="MINIO",
        run_logger=logger,
        run_results=results,
    )


def check_keycloak_public_endpoints() -> None:
    """Validate Keycloak public endpoints using reusable keycloak_sanity checks."""
    keycloak_check_health(
        keycloak_base_url=KEYCLOAK_PUBLIC_BASE_URL,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly="KeyCloak",
        run_logger=logger,
        run_results=results
    )

    keycloak_check_openid_configuration(
        keycloak_base_url=KEYCLOAK_PUBLIC_BASE_URL,
        keycloak_realm=KEYCLOAK_REALM,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly="KeyCloak",
        run_logger=logger,
        run_results=results,
        expected_issuer_suffix=f"/realms/{KEYCLOAK_REALM}",
    )

    keycloak_check_realm_info(
        keycloak_base_url=KEYCLOAK_PUBLIC_BASE_URL,
        keycloak_realm=KEYCLOAK_REALM,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly="KeyCloak",
        run_logger=logger,
        run_results=results,
    )


def check_litellm_public_model_hub_info() -> None:
    """Validate LiteLLM public model hub info endpoint using reusable LiteLLM sanity check."""
    litellm_check_public_model_hub_info(
        litellm_endpoint=LITELLM_PUBLIC_BASE_ENDPOINT,
        timeout_seconds=REQUEST_TIMEOUT_SECONDS,
        component_name_friendly="LITELLM",
        run_logger=logger,
        run_results=results,
    )


def check_simulated_failure() -> None:
    """Simulate a failure case for testing purposes."""
    function_name: Final[str] = "Simulated Failure [Only Test]"

    logger.info("===> Running simulated failure check <===")

    errors: list[tuple[str, str]] = [
        ("Simulated failure #1", "Status Code error: Endpoint returned unexpected status code 511 instead of 200"),
        ("Simulated failure #2", "Field error: Response payload is missing expected fields 'agent_name' - unable to parse response"),
        ("Simulated failure #3", "Unexpected: Unable to connect to endpoint due to network error; connection refused with no response received"),
        ("Simulated failure #4", "Time out: Response time exceeded threshold; endpoint is too slow or unresponsive; the request timed out after waiting for 30 seconds without a response"),
        ("Simulated failure #5", "Critical: Unexpected error occurred while calling endpoint; JSON decode error due to malformed response body that is not valid JSON"),
        ("Simulated failure #6", "Auth error: Authentication failed when accessing endpoint; received HTTP 401 Unauthorized, indicating invalid credentials or missing authentication token"),
    ]

    error_idx: int = random.randint(0, len(errors) - 1)  # Randomly pick an error reason

    logger.error("Simulated failure occurred: %s, details: %s", errors[error_idx][0], errors[error_idx][1])

    results.add_failed(function_name, f"Simulated failure for testing purposes: {errors[error_idx][0]}")
    results.add_skipped("Simulated Dependent Check [Only Test]", f"Dependent check skipped due to {errors[error_idx][0]}")


def sanity_monitor_main(simulated_failure: bool = SIMULATED_FAILURE) -> None:
    """Run monitor sanity checks and print summary results."""
    _base.context_info()
    check_opa_public_health_endpoint()
    check_minio_public_health_endpoint()
    check_keycloak_public_endpoints()
    check_litellm_public_model_hub_info()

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
