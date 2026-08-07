"""Reusable Canvas front-end sanity checks.

Provides parameterized endpoint checks so callers can reuse them for internal
or public routes.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import logging                                       # noqa: E402  # pylint: disable=wrong-import-position
import os                                            # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                             # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError         # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import Request, urlopen          # noqa: E402  # pylint: disable=wrong-import-position

from utilities.sanity_base import SanityBase         # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.test_result import TestResult         # noqa: E402  # pylint: disable=wrong-import-position,import-error


CANVAS_FRONT_END_ENDPOINT: Final[str] = os.getenv("CANVAS_FRONT_END_ENDPOINT", "http://127.0.0.1:8080").strip()
CANVAS_FRONT_END_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("CONNECTION_TIMEOUT", "15"))

COMPONENT_NAME: Final[str] = "canvas-front-end"

_base: SanityBase = SanityBase(COMPONENT_NAME, CANVAS_FRONT_END_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results

BROWSER_LIKE_REQUEST_HEADERS: Final[dict[str, str]] = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/123.0.0.0 Safari/537.36"
    ),
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "en-US,en;q=0.9",
}


def check_canvas_front_end_root_endpoint(
    canvas_front_end_endpoint: str = CANVAS_FRONT_END_ENDPOINT,
    timeout_seconds: int = CANVAS_FRONT_END_CONNECTION_TIMEOUT,
    expected_http_status: int = 200,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-CANVAS-WEB-001",
) -> None:
    """Validate Canvas front-end root endpoint returns expected HTTP status."""
    function_name: Final[str] = f"{component_name_friendly} [Root Endpoint]"
    endpoint: str = canvas_front_end_endpoint

    run_logger.info("===> [%s] Checking %s root endpoint at %s <===", test_case, component_name_friendly, endpoint)
    request_started_at: float = perf_counter()

    try:
        request = Request(endpoint, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=timeout_seconds) as response:
            status_code = response.status
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != expected_http_status:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; expected HTTP {expected_http_status}, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        run_logger.debug(
            "--> %s Canvas front-end root endpoint check passed (HTTP %d; Response time: %d ms)!",
            component_name_friendly,
            status_code,
            response_time_ms,
        )
        run_results.add_passed(
            function_name,
            f"endpoint={endpoint}; HTTP status={status_code}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if exc.code == expected_http_status:
            run_logger.debug(
                "--> %s Canvas front-end root endpoint check passed via HTTPError %d (Response time: %d ms)!",
                component_name_friendly,
                exc.code,
                response_time_ms,
            )
            run_results.add_passed(
                function_name,
                f"endpoint={endpoint}; HTTP status={exc.code}",
                response_time_ms,
                test_case=test_case,
            )
            return
        run_results.add_failed(
            function_name,
            f"endpoint={endpoint}; HTTPError: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        run_results.add_failed(
            function_name,
            f"endpoint={endpoint}; URLError: {exc.reason}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)
    except OSError as exc:
        run_results.add_failed(
            function_name,
            f"endpoint={endpoint}; {type(exc).__name__}: {exc}",
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)
