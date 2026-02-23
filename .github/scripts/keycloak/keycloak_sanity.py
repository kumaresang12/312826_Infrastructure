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
from typing import Final                          # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request       # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError      # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import log_file, mask_sensitive_data  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult                 # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Context information for logging
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "unknown-region")
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "unknown-environment")

# Keycloak configuration - reads from environment variables with fallback defaults
# Keycloak HTTP service typically runs on port 8080/TCP
# KEYCLOAK_CONTEXT_PATH: set to "/keycloak", "/auth", or "" depending on your deployment
KEYCLOAK_ENDPOINT: Final[str] = os.getenv("KEYCLOAK_ENDPOINT", "http://127.0.0.1:8080")
KEYCLOAK_CONTEXT_PATH: Final[str] = os.getenv("KEYCLOAK_CONTEXT_PATH", "/keycloak")
KEYCLOAK_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("KEYCLOAK_CONNECTION_TIMEOUT", "15"))
KEYCLOAK_REALM: Final[str] = os.getenv("KEYCLOAK_REALM", "riai-sec")
KEYCLOAK_BASE_URL: Final[str] = f"{KEYCLOAK_ENDPOINT}{KEYCLOAK_CONTEXT_PATH}"

# Initialize the log file path using the component name
COMPONENT_NAME: Final[str] = "keycloak"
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


def check_health() -> None:
    """Check Keycloak health via its /health endpoints.

    Keycloak exposes health checks at /health/ready and /health/live
    (provided the health feature is enabled).

    Security note: Only connects to the configured internal endpoint. No authentication required.
    """
    ready_url: str = f"{KEYCLOAK_BASE_URL}/health/ready"
    live_url: str = f"{KEYCLOAK_BASE_URL}/health/live"
    FUNCTION_NAME: Final[str] = "Health Check"

    logger.info("===> Checking %s health at %s <===", COMPONENT_NAME_FRIENDLY, ready_url)

    try:
        # Readiness check
        req = Request(ready_url, method="GET")
        with urlopen(req, timeout=KEYCLOAK_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("%s /health/ready responded with HTTP %d: %s", COMPONENT_NAME_FRIENDLY, status_code, body)

            if status_code != 200:
                logger.error("--> %s readiness check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"readiness check returned non-200 status: {status_code}")
                return

            data: dict = json.loads(body)
            status: str = data.get("status", "unknown")
            if status.upper() != "UP":
                logger.error("--> %s readiness status is '%s' (expected 'UP')", COMPONENT_NAME_FRIENDLY, status)
                results.add_failed(FUNCTION_NAME, f"readiness status is '{status}' (expected 'UP')")
                return

        # Liveness check
        logger.debug("Checking %s liveness at %s", COMPONENT_NAME_FRIENDLY, live_url)
        req = Request(live_url, method="GET")
        with urlopen(req, timeout=KEYCLOAK_CONNECTION_TIMEOUT) as response:
            status_code = response.status
            body = response.read().decode("utf-8").strip()
            logger.debug("%s /health/live responded with HTTP %d: %s", COMPONENT_NAME_FRIENDLY, status_code, body)

            if status_code != 200:
                logger.error("--> %s liveness check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"liveness check returned non-200 status: {status_code}")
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

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_openid_configuration() -> None:
    """Verify the OpenID Connect discovery endpoint for the configured realm.

    Fetches the .well-known/openid-configuration and validates that essential
    fields (issuer, authorization_endpoint, token_endpoint) are present.

    Security note: Read-only request to a public discovery endpoint.
    """
    oidc_url: str = f"{KEYCLOAK_BASE_URL}/realms/{KEYCLOAK_REALM}/.well-known/openid-configuration"
    FUNCTION_NAME: Final[str] = "OIDC Discovery"

    logger.info("===> Checking %s OpenID Connect configuration at %s <===", COMPONENT_NAME_FRIENDLY, oidc_url)

    try:
        req = Request(oidc_url, method="GET")
        with urlopen(req, timeout=KEYCLOAK_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                logger.error("--> %s OIDC discovery returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"OIDC discovery returned non-200 status: {status_code}")
                return

            data: dict = json.loads(body)

            # Validate essential OIDC fields
            required_fields: list[str] = ["issuer", "authorization_endpoint", "token_endpoint", "jwks_uri"]
            missing_fields: list[str] = [f for f in required_fields if f not in data]

            if missing_fields:
                logger.error("--> %s OIDC configuration missing required fields: %s", COMPONENT_NAME_FRIENDLY, missing_fields)
                results.add_failed(FUNCTION_NAME, f"OIDC configuration missing required fields: {missing_fields}")
                return

            logger.debug("%s OIDC issuer: %s", COMPONENT_NAME_FRIENDLY, data.get("issuer"))
            logger.debug("%s OIDC token endpoint: %s", COMPONENT_NAME_FRIENDLY, data.get("token_endpoint"))
            logger.debug("%s OIDC supported grant_types: %s", COMPONENT_NAME_FRIENDLY, data.get("grant_types_supported", []))
            logger.debug("%s OIDC full configuration: %s", COMPONENT_NAME_FRIENDLY, json.dumps(data, indent=2))

        logger.debug("--> %s OpenID Connect configuration check passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s OIDC discovery failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s OIDC discovery failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s OIDC discovery failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_realm_info() -> None:
    """Fetch basic realm information from the Keycloak realm endpoint.

    The /realms/{realm} endpoint returns public realm metadata without authentication.

    Security note: Read-only request to a public realm metadata endpoint.
    """
    realm_url: str = f"{KEYCLOAK_BASE_URL}/realms/{KEYCLOAK_REALM}"
    FUNCTION_NAME: Final[str] = "Realm Info"

    logger.info("===> Checking %s realm info at %s <===", COMPONENT_NAME_FRIENDLY, realm_url)

    try:
        req = Request(realm_url, method="GET")
        with urlopen(req, timeout=KEYCLOAK_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                logger.error("--> %s realm endpoint returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"realm endpoint returned non-200 status: {status_code}")
                return

            data: dict = json.loads(body)
            realm_name: str = data.get("realm", "unknown")
            public_key: str = data.get("public_key", "N/A")[:20] + "..."  # Truncate for logging
            token_service: str = data.get("token-service", "N/A")

            logger.debug("%s realm: %s", COMPONENT_NAME_FRIENDLY, realm_name)
            logger.debug("%s realm public key (truncated): %s", COMPONENT_NAME_FRIENDLY, public_key)
            logger.debug("%s realm token-service: %s", COMPONENT_NAME_FRIENDLY, token_service)

        logger.debug("--> %s realm info check passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s realm info check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s realm info check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s realm info check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def keycloak_sanity_main() -> TestResult:
    """Main function for the Keycloak sanity script.

        Steps:
        1. Check Keycloak health (readiness + liveness) via /health
        2. Verify OpenID Connect discovery document via /realms/{realm}/.well-known/openid-configuration
        3. Fetch realm metadata via /realms/{realm}

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    logger.info("=" * 60)
    logger.info("Environment: %s | Region: %s", ENVIRONMENT_NAME, REGION_NAME)
    logger.info("Component: %s | Endpoint: %s", COMPONENT_NAME_FRIENDLY, KEYCLOAK_BASE_URL)
    logger.info("=" * 60)
    logger.info("Running sanity script for '%s' in region '%s' and environment '%s'", COMPONENT_NAME_FRIENDLY, REGION_NAME, ENVIRONMENT_NAME)
    logger.debug("Logs will be written to: %s", LOG_FILE)

    # Step 1: Health check (readiness + liveness)
    check_health()

    # Step 2: OIDC discovery
    check_openid_configuration()

    # Step 3: Realm info
    check_realm_info()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()

    return results


if __name__ == "__main__":

    sanity_result: TestResult = keycloak_sanity_main()
    return_code: int = sanity_result.get_return_code()

    logger.debug("%s sanity script completed with return code %d.", COMPONENT_NAME_FRIENDLY, return_code)

    sys.exit(return_code)
