"""Minimal Keycloak sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection to the Keycloak server."""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                       # noqa: E402  # pylint: disable=wrong-import-position
import logging                                    # noqa: E402  # pylint: disable=wrong-import-position
import os                                         # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                     # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                          # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request       # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError      # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Keycloak configuration - reads from environment variables with fallback defaults
# Keycloak HTTP service typically runs on port 8080/TCP
# KEYCLOAK_CONTEXT_PATH: set to "/keycloak", "/auth", or "" depending on your deployment
KEYCLOAK_ENDPOINT: Final[str] = os.getenv("KEYCLOAK_ENDPOINT", "http://127.0.0.1:8080")
KEYCLOAK_CONTEXT_PATH: Final[str] = os.getenv("KEYCLOAK_CONTEXT_PATH", "/keycloak")
KEYCLOAK_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("KEYCLOAK_CONNECTION_TIMEOUT", "15"))
KEYCLOAK_REALM: Final[str] = os.getenv("KEYCLOAK_REALM", "riai-sec")
KEYCLOAK_BASE_URL: Final[str] = f"{KEYCLOAK_ENDPOINT}{KEYCLOAK_CONTEXT_PATH}"
KEYCLOAK_EXPECTED_OIDC_DISCOVERY_FIELDS: Final[list[str]] = ["issuer", "authorization_endpoint", "token_endpoint", "jwks_uri"]

# Component name for logging and results
COMPONENT_NAME: Final[str] = "keycloak"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, KEYCLOAK_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def check_health(
    keycloak_base_url: str = KEYCLOAK_BASE_URL,
    timeout_seconds: int = KEYCLOAK_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-KEYCLOAK-001",
) -> None:
    """Check Keycloak health via its /health endpoints.

    Keycloak exposes health checks at /health/ready and /health/live
    (provided the health feature is enabled).

    Security note: Only connects to the configured internal endpoint. No authentication required.
    """
    ready_url: str = f"{keycloak_base_url}/health/ready"
    live_url: str = f"{keycloak_base_url}/health/live"
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [Health Check]"

    run_logger.info(
        "===> [%s] Checking %s health at %s <===",
        test_case,
        component_name_friendly,
        ready_url,
    )
    request_started_at: float = perf_counter()

    try:
        # Readiness check
        req = Request(ready_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            run_logger.debug("%s /health/ready responded with HTTP %d: %s", component_name_friendly, status_code, body)

            if status_code != 200:
                run_logger.error("--> %s readiness check returned non-200 status: %d", component_name_friendly, status_code)
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={ready_url}; readiness check returned non-200 status: {status_code}",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)

            status: str = str(data.get("status", "unknown"))
            if status.upper() != "UP":
                run_logger.error(
                    "--> %s readiness status is '%s' (expected 'UP')",
                    component_name_friendly,
                    status,
                )
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={ready_url}; readiness status is '{status}' (expected 'UP')",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

            checks_value = data.get("checks", data.get("events"))
            if checks_value is None or not isinstance(checks_value, list):
                run_logger.error(
                    "--> %s readiness payload missing required list field ('checks' or 'events'). payload=%s",
                    component_name_friendly,
                    data,
                )
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={ready_url}; readiness payload missing required list field ('checks' or 'events')",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

        # Liveness check
        run_logger.debug("Checking %s liveness at %s", component_name_friendly, live_url)
        req = Request(live_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code = response.status
            body = response.read().decode("utf-8").strip()
            run_logger.debug("%s /health/live responded with HTTP %d: %s", component_name_friendly, status_code, body)

            if status_code != 200:
                run_logger.error("--> %s liveness check returned non-200 status: %d", component_name_friendly, status_code)
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={live_url}; liveness check returned non-200 status: {status_code}",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

            live_data: dict = json.loads(body)

            live_status: str = str(live_data.get("status", "unknown"))
            if live_status.upper() != "UP":
                run_logger.error(
                    "--> %s liveness status is '%s' (expected 'UP')",
                    component_name_friendly,
                    live_status,
                )
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={live_url}; liveness status is '{live_status}' (expected 'UP')",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

            live_checks_value = live_data.get("checks", live_data.get("events"))
            if live_checks_value is None or not isinstance(live_checks_value, list):
                run_logger.error(
                    "--> %s liveness payload missing required list field ('checks' or 'events'). payload=%s",
                    component_name_friendly,
                    live_data,
                )
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={live_url}; liveness payload missing required list field ('checks' or 'events')",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.debug("--> %s health checks passed successfully (Response time: %d ms)!", component_name_friendly, response_time_ms)
        run_results.add_passed(
            FUNCTION_NAME,
            f"ready_endpoint={ready_url}; live_endpoint={live_url}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as e:
        run_logger.error("--> %s health check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"ready_endpoint={ready_url}; live_endpoint={live_url}; HTTPError: {e}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )

    except URLError as e:
        run_logger.error("--> %s health check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"ready_endpoint={ready_url}; live_endpoint={live_url}; URLError: {e.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )

    except (OSError, ValueError, json.JSONDecodeError) as e:
        run_logger.error("--> %s health check failed with %s: %s", component_name_friendly, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"ready_endpoint={ready_url}; live_endpoint={live_url}; {type(e).__name__}: {e}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )


def check_openid_configuration(
    keycloak_base_url: str = KEYCLOAK_BASE_URL,
    keycloak_realm: str = KEYCLOAK_REALM,
    timeout_seconds: int = KEYCLOAK_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    required_fields: list[str] | None = None,
    expected_issuer_suffix: str | None = None,
    test_case: str = "TC-PUB-KEYCLOAK-002",
) -> None:
    """Verify the OpenID Connect discovery endpoint for the configured realm.

    Fetches the .well-known/openid-configuration and validates that essential
    fields (issuer, authorization_endpoint, token_endpoint) are present.

    Security note: Read-only request to a public discovery endpoint.
    """
    oidc_url: str = f"{keycloak_base_url}/realms/{keycloak_realm}/.well-known/openid-configuration"
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [OIDC Discovery]"

    run_logger.info(
        "===> [%s] Checking %s OpenID Connect configuration at %s <===",
        test_case,
        component_name_friendly,
        oidc_url,
    )
    request_started_at: float = perf_counter()

    try:
        req = Request(oidc_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                run_logger.error("--> %s OIDC discovery returned non-200 status: %d", component_name_friendly, status_code)
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={oidc_url}; OIDC discovery returned non-200 status: {status_code}",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)

            # Validate essential OIDC fields
            effective_required_fields: list[str] = (
                required_fields if required_fields is not None else ["issuer", "authorization_endpoint", "token_endpoint", "jwks_uri"]
            )
            missing_fields: list[str] = [f for f in effective_required_fields if f not in data]

            if missing_fields:
                run_logger.error("--> %s OIDC configuration missing required fields: %s", component_name_friendly, missing_fields)
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={oidc_url}; OIDC configuration missing required fields: {missing_fields}",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

            effective_expected_issuer_suffix = (
                expected_issuer_suffix
                if expected_issuer_suffix is not None
                else f"/realms/{keycloak_realm}"
            )
            issuer_value: str = str(data.get("issuer", ""))
            if not issuer_value.endswith(effective_expected_issuer_suffix):
                run_logger.error(
                    "--> %s OIDC issuer mismatch. expected suffix='%s', actual='%s'",
                    component_name_friendly,
                    effective_expected_issuer_suffix,
                    issuer_value,
                )
                run_results.add_failed(
                    FUNCTION_NAME,
                    (
                        f"endpoint={oidc_url}; unexpected issuer: {issuer_value}; "
                        f"expected suffix: {effective_expected_issuer_suffix}"
                    ),
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

            run_logger.debug("%s OIDC issuer: %s", component_name_friendly, data.get("issuer"))
            run_logger.debug("%s OIDC token endpoint: %s", component_name_friendly, data.get("token_endpoint"))
            run_logger.debug("%s OIDC supported grant_types: %s", component_name_friendly, data.get("grant_types_supported", []))
            run_logger.debug("%s OIDC full configuration: %s", component_name_friendly, json.dumps(data, indent=2))

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.debug("--> %s OpenID Connect configuration check passed (Response time: %d ms)!", component_name_friendly, response_time_ms)
        run_results.add_passed(
            FUNCTION_NAME,
            f"endpoint={oidc_url}, HTTP status={status_code}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as e:
        run_logger.error("--> %s OIDC discovery failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"endpoint={oidc_url}; HTTPError: {e}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )

    except URLError as e:
        run_logger.error("--> %s OIDC discovery failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"endpoint={oidc_url}; URLError: {e.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )

    except (OSError, ValueError, json.JSONDecodeError) as e:
        run_logger.error("--> %s OIDC discovery failed with %s: %s", component_name_friendly, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"endpoint={oidc_url}; {type(e).__name__}: {e}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )


def check_realm_info(
    keycloak_base_url: str = KEYCLOAK_BASE_URL,
    keycloak_realm: str = KEYCLOAK_REALM,
    timeout_seconds: int = KEYCLOAK_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-KEYCLOAK-003",
) -> None:
    """Fetch basic realm information from the Keycloak realm endpoint.

    The /realms/{realm} endpoint returns public realm metadata without authentication.

    Security note: Read-only request to a public realm metadata endpoint.
    """
    realm_url: str = f"{keycloak_base_url}/realms/{keycloak_realm}"
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [Realm Info]"

    run_logger.info(
        "===> [%s] Checking %s realm info at %s <===",
        test_case,
        component_name_friendly,
        realm_url,
    )
    request_started_at: float = perf_counter()

    try:
        req = Request(realm_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                run_logger.error("--> %s realm endpoint returned non-200 status: %d", component_name_friendly, status_code)
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={realm_url}; realm endpoint returned non-200 status: {status_code}",
                    int((perf_counter() - request_started_at) * 1000),
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            realm_name: str = data.get("realm", "unknown")
            public_key: str = data.get("public_key", "N/A")[:20] + "..."  # Truncate for logging
            token_service: str = data.get("token-service", "N/A")

            run_logger.debug("%s realm: %s", component_name_friendly, realm_name)
            run_logger.debug("%s realm public key (truncated): %s", component_name_friendly, public_key)
            run_logger.debug("%s realm token-service: %s", component_name_friendly, token_service)

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.debug("--> %s realm info check passed (Response time: %d ms)!", component_name_friendly, response_time_ms)
        run_results.add_passed(
            FUNCTION_NAME,
            f"endpoint={realm_url}, HTTP status={status_code}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as e:
        run_logger.error("--> %s realm info check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"endpoint={realm_url}; HTTPError: {e}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )

    except URLError as e:
        run_logger.error("--> %s realm info check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"endpoint={realm_url}; URLError: {e.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )

    except (OSError, ValueError, json.JSONDecodeError) as e:
        run_logger.error("--> %s realm info check failed with %s: %s", component_name_friendly, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"endpoint={realm_url}; {type(e).__name__}: {e}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )


def keycloak_sanity_main() -> None:
    """Main function for the Keycloak sanity script.

        Steps:
        1. Check Keycloak health (readiness + liveness) via /health
        2. Verify OpenID Connect discovery document via /realms/{realm}/.well-known/openid-configuration
        3. Fetch realm metadata via /realms/{realm}

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: Health check (readiness + liveness)
    check_health()

    # Step 2: OIDC discovery
    check_openid_configuration(expected_issuer_suffix=f"/realms/{KEYCLOAK_REALM}")

    # Step 3: Realm info
    check_realm_info()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(keycloak_sanity_main))
