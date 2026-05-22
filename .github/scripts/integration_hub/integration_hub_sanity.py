"""Integration Hub public/API sanity script.

Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
Debugging: Can be run locally standalone with Python 3.10+ and network access
to the Integration Hub public endpoint.

Checks are strictly read-only:
  1. DNS resolution for the endpoint host
  2. Safe public route probe (base Integration Hub route)

Accepted HTTP statuses for route-exists/auth-enforced behaviour:
  - PASS: 200, 401, 403
  - WARN: 301, 302, 307, 308, 405, 429
  - FAIL: 404, 5xx, connectivity/timeout/DNS errors, unexpected statuses

Exit code convention:
  0 = PASS
  1 = PASS WITH WARNINGS
  2 = FAIL
"""
# ---------------------------------------------------------------------------
# sys.path setup - must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os                                     # noqa: E402  # pylint: disable=wrong-import-position
import socket                                 # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                 # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                      # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError  # noqa: E402  # pylint: disable=wrong-import-position
from urllib.parse import urlparse             # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import HTTPRedirectHandler, Request, build_opener  # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

DEFAULT_INTEGRATION_HUB_ENDPOINT: Final[str] = (
    f"https://{os.getenv('ENVIRONMENT_NAME', 'unknown-environment')}.riai-le.accenture.com"
    "/riai/integration-hub"
)

INTEGRATION_HUB_ENDPOINT: Final[str] = os.getenv(
    "INTEGRATION_HUB_ENDPOINT",
    DEFAULT_INTEGRATION_HUB_ENDPOINT,
).rstrip("/")

INTEGRATION_HUB_CONNECTION_TIMEOUT: Final[int] = int(
    os.getenv("INTEGRATION_HUB_CONNECTION_TIMEOUT", "15")
)

COMPONENT_NAME: Final[str] = "integration-hub"

PASS_STATUSES: Final[set[int]] = {200, 401, 403}
WARN_STATUSES: Final[set[int]] = {301, 302, 307, 308, 405, 429}

REQUEST_HEADERS: Final[dict[str, str]] = {
    "Connection": "close",
    "User-Agent": "riai-integration-hub-sanity/1.0",
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
}


# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, INTEGRATION_HUB_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


class ExitState:
    """Tracks overall script outcome for 0/1/2 exit code convention."""

    def __init__(self) -> None:
        self.has_failures: bool = False
        self.has_warnings: bool = False

    def mark_failed(self) -> None:
        self.has_failures = True

    def mark_warned(self) -> None:
        self.has_warnings = True

    def exit_code(self) -> int:
        if self.has_failures:
            return 2
        if self.has_warnings:
            return 1
        return 0


_exit_state = ExitState()


# ==========================================================================
# Checks
# ==========================================================================

def check_domain_resolution(test_case: str = "TC-PUB-INT-HUB-001") -> None:
    """Validate DNS resolution for the Integration Hub endpoint host."""
    function_name: Final[str] = "Domain Resolution"
    parsed = urlparse(INTEGRATION_HUB_ENDPOINT)
    host = parsed.hostname
    request_started_at = perf_counter()

    if not host:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        details = f"endpoint={INTEGRATION_HUB_ENDPOINT}; cannot parse hostname"
        logger.error("--> %s DNS check failed: %s", COMPONENT_NAME_FRIENDLY, details)
        results.add_failed(function_name, details, response_time_ms, test_case=test_case)
        _exit_state.mark_failed()
        return

    logger.info("===> [%s] Resolving domain for %s host '%s' <===", test_case, COMPONENT_NAME_FRIENDLY, host)

    try:
        addr_info = socket.getaddrinfo(host, None)
        resolved_ips = sorted({entry[4][0] for entry in addr_info if entry and entry[4]})
        response_time_ms = int((perf_counter() - request_started_at) * 1000)

        if not resolved_ips:
            details = f"endpoint={INTEGRATION_HUB_ENDPOINT}; host={host}; no IPs resolved"
            logger.error("--> %s DNS check failed: %s", COMPONENT_NAME_FRIENDLY, details)
            results.add_failed(function_name, details, response_time_ms, test_case=test_case)
            _exit_state.mark_failed()
            return

        logger.info("--> %s DNS resolution passed (host=%s; ips=%s)", COMPONENT_NAME_FRIENDLY, host, ",".join(resolved_ips))
        results.add_passed(
            function_name,
            f"endpoint={INTEGRATION_HUB_ENDPOINT}; host={host}; ips={','.join(resolved_ips)}",
            response_time_ms,
            test_case=test_case,
        )

    except socket.gaierror as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        details = f"endpoint={INTEGRATION_HUB_ENDPOINT}; host={host}; DNS resolution failed: {exc}"
        logger.error("--> %s DNS check failed: %s", COMPONENT_NAME_FRIENDLY, details)
        results.add_failed(function_name, details, response_time_ms, test_case=test_case)
        _exit_state.mark_failed()

    except OSError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        details = f"endpoint={INTEGRATION_HUB_ENDPOINT}; host={host}; {type(exc).__name__}: {exc}"
        logger.error("--> %s DNS check failed: %s", COMPONENT_NAME_FRIENDLY, details)
        results.add_failed(function_name, details, response_time_ms, test_case=test_case)
        _exit_state.mark_failed()


def check_required_route(test_case: str = "TC-PUB-INT-HUB-002") -> None:
    """Probe Integration Hub base route and validate safe status expectations."""
    function_name: Final[str] = "Public Route Probe"
    route_url = INTEGRATION_HUB_ENDPOINT
    request_started_at = perf_counter()

    logger.info(
        "===> [%s] Probing %s route at %s (accept: 200/401/403) <===",
        test_case,
        COMPONENT_NAME_FRIENDLY,
        route_url,
    )

    try:
        class _NoRedirect(HTTPRedirectHandler):
            """Disable automatic redirect following so 3xx responses remain observable."""

            def redirect_request(self, req, fp, code, msg, headers, newurl):
                return None

        request = Request(route_url, method="GET", headers=REQUEST_HEADERS)
        route_opener = build_opener(_NoRedirect())
        with route_opener.open(request, timeout=INTEGRATION_HUB_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            _ = response.read()

        response_time_ms = int((perf_counter() - request_started_at) * 1000)

        if status_code in PASS_STATUSES:
            results.add_passed(
                function_name,
                f"url={route_url}; HTTP {status_code} accepted (route exists)",
                response_time_ms,
                test_case=test_case,
            )
            return

        if status_code in WARN_STATUSES:
            results.add_warned(
                function_name,
                f"url={route_url}; HTTP {status_code} accepted with warning (route exists but non-ideal response)",
                response_time_ms,
                test_case=test_case,
            )
            _exit_state.mark_warned()
            return

        results.add_failed(
            function_name,
            f"url={route_url}; unexpected HTTP {status_code}",
            response_time_ms,
            test_case=test_case,
        )
        _exit_state.mark_failed()

    except HTTPError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        response_body = exc.read().decode("utf-8", errors="replace") if exc.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)

        if exc.code in PASS_STATUSES:
            results.add_passed(
                function_name,
                f"url={route_url}; HTTP {exc.code} accepted (route exists/auth enforced)",
                response_time_ms,
                test_case=test_case,
            )
            return

        if exc.code in WARN_STATUSES:
            results.add_warned(
                function_name,
                f"url={route_url}; HTTP {exc.code} accepted with warning (route exists but non-ideal response)",
                response_time_ms,
                test_case=test_case,
            )
            _exit_state.mark_warned()
            logger.debug("Response details: %s", masked_body)
            return

        if exc.code == 404:
            details = f"url={route_url}; required route not found (HTTP 404)"
        elif exc.code >= 500:
            details = f"url={route_url}; upstream/server error (HTTP {exc.code})"
        else:
            details = f"url={route_url}; unexpected HTTPError {exc.code}: {exc}"

        logger.error("--> %s route probe failed: %s", COMPONENT_NAME_FRIENDLY, details)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, details, response_time_ms, test_case=test_case)
        _exit_state.mark_failed()

    except URLError as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        details = f"url={route_url}; connection failure: {exc.reason}"
        logger.error("--> %s route probe failed: %s", COMPONENT_NAME_FRIENDLY, details)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, details, response_time_ms, test_case=test_case)
        _exit_state.mark_failed()

    except (OSError, ValueError, TimeoutError) as exc:
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        details = f"url={route_url}; {type(exc).__name__}: {exc}"
        logger.error("--> %s route probe failed: %s", COMPONENT_NAME_FRIENDLY, details)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, details, response_time_ms, test_case=test_case)
        _exit_state.mark_failed()


# ==========================================================================
# Main
# ==========================================================================

def integration_hub_sanity_main() -> None:
    """Run Integration Hub public/API sanity checks."""
    _base.context_info()
    check_domain_resolution()
    check_required_route()
    results.print_results()


if __name__ == "__main__":
    integration_hub_sanity_main()
    return_code = _exit_state.exit_code()

    if return_code == 0:
        logger.info("'%s' sanity script completed with return code 0 (PASS).", COMPONENT_NAME_FRIENDLY)
    elif return_code == 1:
        logger.info("'%s' sanity script completed with return code 1 (PASS WITH WARNINGS).", COMPONENT_NAME_FRIENDLY)
    else:
        logger.info("'%s' sanity script completed with return code 2 (FAIL).", COMPONENT_NAME_FRIENDLY)

    sys.exit(return_code)
