"""Reusable Canvas backend sanity checks.

Provides parameterized endpoint checks so callers can reuse them for internal
or public routes.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import json                                          # noqa: E402  # pylint: disable=wrong-import-position
import logging                                       # noqa: E402  # pylint: disable=wrong-import-position
import os                                            # noqa: E402  # pylint: disable=wrong-import-position
import re                                            # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                             # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError         # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import Request, urlopen          # noqa: E402  # pylint: disable=wrong-import-position

from utilities.sanity_base import SanityBase         # noqa: E402  # pylint: disable=wrong-import-position,import-error
from utilities.test_result import TestResult         # noqa: E402  # pylint: disable=wrong-import-position,import-error


CANVAS_BACKEND_ENDPOINT: Final[str] = os.getenv("CANVAS_BACKEND_ENDPOINT", "http://127.0.0.1:8080").strip()
CANVAS_BACKEND_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("CONNECTION_TIMEOUT", "15"))

COMPONENT_NAME: Final[str] = "canvas-backend"

_base: SanityBase = SanityBase(COMPONENT_NAME, CANVAS_BACKEND_ENDPOINT)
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

# Example: 2024-06-17T21:45:30.123456Z
CANVAS_CHECKED_AT_ZULU_PATTERN: Final[re.Pattern[str]] = re.compile(
    r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z$"
)

# Example: 2024-06-17T21:45:30.123456+00:00
CANVAS_CHECKED_AT_OFFSET_PATTERN: Final[re.Pattern[str]] = re.compile(
    r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}[+-]\d{2}:\d{2}$"
)


def check_canvas_backend_root_endpoint(
    canvas_backend_endpoint: str = CANVAS_BACKEND_ENDPOINT,
    timeout_seconds: int = CANVAS_BACKEND_CONNECTION_TIMEOUT,
    expected_http_status: int = 401,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-CANVAS-BACKEND-001"
) -> None:
    """Validate Canvas backend root endpoint returns expected message payload."""
    function_name: Final[str] = f"{component_name_friendly} [Root Endpoint]"
    endpoint: str = canvas_backend_endpoint

    run_logger.info("===> [%s] Checking %s root endpoint at %s <===", test_case, component_name_friendly, endpoint)
    request_started_at: float = perf_counter()

    try:
        request = Request(endpoint, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=timeout_seconds) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != expected_http_status:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; expected HTTP {expected_http_status}, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case
            )
            return

        if expected_http_status != 200:
            run_logger.debug(
                "--> %s Canvas backend root endpoint check passed (HTTP %d; Response time: %d ms)!",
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
            return

        payload = json.loads(body)
        expected_payload: dict[str, str] = {"message": "Server successfully running"}
        if payload != expected_payload:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; unexpected payload: {payload}",
                response_time_ms,
                test_case=test_case
            )
            return

        run_logger.debug("--> %s Canvas backend root endpoint check passed (HTTP %d; Response time: %d ms)!", component_name_friendly, status_code, response_time_ms)
        run_results.add_passed(function_name, f"endpoint={endpoint}; response={payload['message']}", response_time_ms, test_case=test_case)

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if exc.code == expected_http_status:
            run_logger.debug(
                "--> %s Canvas backend root endpoint check passed via HTTPError %d (Response time: %d ms)!",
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
        run_results.add_failed(function_name, f"endpoint={endpoint}; HTTPError: {exc}", response_time_ms, test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; URLError: {exc.reason}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; {type(exc).__name__}: {exc}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)


def check_canvas_backend_simple_health_endpoint(
    canvas_backend_endpoint: str = CANVAS_BACKEND_ENDPOINT,
    timeout_seconds: int = CANVAS_BACKEND_CONNECTION_TIMEOUT,
    expected_http_status: int = 401,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-CANVAS-BACKEND-002"
) -> None:
    """Validate Canvas backend /health endpoint returns status ok payload."""
    function_name: Final[str] = f"{component_name_friendly} [Simple Health Endpoint]"
    endpoint: str = f"{canvas_backend_endpoint.rstrip('/')}/health"

    run_logger.info("===> [%s] Checking %s simple health endpoint at %s <===", test_case, component_name_friendly, endpoint)
    request_started_at: float = perf_counter()

    try:
        request = Request(endpoint, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=timeout_seconds) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != expected_http_status:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; expected HTTP {expected_http_status}, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case
            )
            return

        if expected_http_status != 200:
            run_logger.debug(
                "--> %s Canvas backend /health endpoint check passed (HTTP %d; Response time: %d ms)!",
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
            return

        payload = json.loads(body)
        expected_payload: dict[str, str] = {"status": "ok"}
        if payload != expected_payload:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; unexpected payload: {payload}",
                response_time_ms,
                test_case=test_case
            )
            return

        run_logger.debug("--> %s Canvas backend /health endpoint check passed (HTTP %d; Response time: %d ms)!", component_name_friendly, status_code, response_time_ms)
        run_results.add_passed(function_name, f"endpoint={endpoint}; status={payload['status']}", response_time_ms, test_case=test_case)

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if exc.code == expected_http_status:
            run_logger.debug(
                "--> %s Canvas backend /health endpoint check passed via HTTPError %d (Response time: %d ms)!",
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
        run_results.add_failed(function_name, f"endpoint={endpoint}; HTTPError: {exc}", response_time_ms, test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; URLError: {exc.reason}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; {type(exc).__name__}: {exc}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)


def check_canvas_backend_health_endpoint(
    canvas_backend_endpoint: str = CANVAS_BACKEND_ENDPOINT,
    timeout_seconds: int = CANVAS_BACKEND_CONNECTION_TIMEOUT,
    expected_http_status: int = 401,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-CANVAS-BACKEND-003"
) -> None:
    """Validate Canvas backend /v1/health endpoint returns expected status payload."""
    function_name: Final[str] = f"{component_name_friendly} [Health Endpoint]"
    endpoint: str = f"{canvas_backend_endpoint.rstrip('/')}/v1/health/"

    run_logger.info("===> [%s] Checking %s health endpoint at %s <===", test_case, component_name_friendly, endpoint)
    request_started_at: float = perf_counter()

    try:
        request = Request(endpoint, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=timeout_seconds) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != expected_http_status:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; expected HTTP {expected_http_status}, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case
            )
            return

        if expected_http_status != 200:
            run_logger.debug(
                "--> %s Canvas backend /v1/health endpoint check passed (HTTP %d; Response time: %d ms)!",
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
            return

        payload = json.loads(body)
        if payload.get("status") != "ok":
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; unexpected status value: {payload.get('status')}",
                response_time_ms,
                test_case=test_case
            )
            return

        checked_at = payload.get("checked_at")
        if not isinstance(checked_at, str) or not CANVAS_CHECKED_AT_ZULU_PATTERN.match(checked_at):
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={endpoint}; unexpected checked_at value: {checked_at}; "
                    "expected pattern YYYY-MM-DDTHH:MM:SS.ffffffZ"
                ),
                response_time_ms,
                test_case=test_case
            )
            return

        run_logger.debug("--> %s Canvas backend /v1/health endpoint check passed (HTTP %d; Response time: %d ms)!", component_name_friendly, status_code, response_time_ms)
        run_results.add_passed(function_name, f"endpoint={endpoint}; status={payload['status']}", response_time_ms, test_case=test_case)

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if exc.code == expected_http_status:
            run_logger.debug(
                "--> %s Canvas backend /v1/health endpoint check passed via HTTPError %d (Response time: %d ms)!",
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
        run_results.add_failed(function_name, f"endpoint={endpoint}; HTTPError: {exc}", response_time_ms, test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; URLError: {exc.reason}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; {type(exc).__name__}: {exc}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)


def check_canvas_backend_health_db_endpoint(
    canvas_backend_endpoint: str = CANVAS_BACKEND_ENDPOINT,
    timeout_seconds: int = CANVAS_BACKEND_CONNECTION_TIMEOUT,
    expected_http_status: int = 401,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-CANVAS-BACKEND-004"
) -> None:
    """Validate Canvas backend /v1/health/db endpoint returns expected DB health payload."""
    function_name: Final[str] = f"{component_name_friendly} [Health DB Endpoint]"
    endpoint: str = f"{canvas_backend_endpoint.rstrip('/')}/v1/health/db"

    run_logger.info("===> [%s] Checking %s DB health endpoint at %s <===", test_case, component_name_friendly, endpoint)
    request_started_at: float = perf_counter()

    try:
        request = Request(endpoint, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=timeout_seconds) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != expected_http_status:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; expected HTTP {expected_http_status}, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case
            )
            return

        if expected_http_status != 200:
            run_logger.debug(
                "--> %s Canvas backend /v1/health/db endpoint check passed (HTTP %d; Response time: %d ms)!",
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
            return

        payload = json.loads(body)
        if payload.get("status") != "ok":
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; unexpected status value: {payload.get('status')}",
                response_time_ms,
                test_case=test_case
            )
            return

        if payload.get("db") != "connected":
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; unexpected db value: {payload.get('db')}",
                response_time_ms,
                test_case=test_case
            )
            return

        checked_at = payload.get("checked_at")
        if not isinstance(checked_at, str) or not CANVAS_CHECKED_AT_OFFSET_PATTERN.match(checked_at):
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={endpoint}; unexpected checked_at value: {checked_at}; "
                    "expected pattern YYYY-MM-DDTHH:MM:SS.ffffff+HH:MM"
                ),
                response_time_ms,
                test_case=test_case
            )
            return

        run_logger.debug("--> %s Canvas backend /v1/health/db endpoint check passed (HTTP %d; Response time: %d ms)!", component_name_friendly, status_code, response_time_ms)
        run_results.add_passed(function_name, f"endpoint={endpoint}; status={payload['status']}; db={payload['db']}", response_time_ms, test_case=test_case)

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if exc.code == expected_http_status:
            run_logger.debug(
                "--> %s Canvas backend /v1/health/db endpoint check passed via HTTPError %d (Response time: %d ms)!",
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
        run_results.add_failed(function_name, f"endpoint={endpoint}; HTTPError: {exc}", response_time_ms, test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; URLError: {exc.reason}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; {type(exc).__name__}: {exc}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)


def check_canvas_backend_health_ready_endpoint(
    canvas_backend_endpoint: str = CANVAS_BACKEND_ENDPOINT,
    timeout_seconds: int = CANVAS_BACKEND_CONNECTION_TIMEOUT,
    expected_http_status: int = 401,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-CANVAS-BACKEND-005"
) -> None:
    """Validate Canvas backend /v1/health/ready endpoint returns expected readiness payload."""
    function_name: Final[str] = f"{component_name_friendly} [Health Ready Endpoint]"
    endpoint: str = f"{canvas_backend_endpoint.rstrip('/')}/v1/health/ready"

    run_logger.info("===> [%s] Checking %s readiness endpoint at %s <===", test_case, component_name_friendly, endpoint)
    request_started_at: float = perf_counter()

    try:
        request = Request(endpoint, method="GET", headers=BROWSER_LIKE_REQUEST_HEADERS)
        with urlopen(request, timeout=timeout_seconds) as response:
            status_code = response.status
            body = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != expected_http_status:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; expected HTTP {expected_http_status}, got HTTP {status_code}",
                response_time_ms,
                test_case=test_case
            )
            return

        if expected_http_status != 200:
            run_logger.debug(
                "--> %s Canvas backend /v1/health/ready endpoint check passed (HTTP %d; Response time: %d ms)!",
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
            return

        payload = json.loads(body)
        if payload.get("status") != "ready":
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; unexpected status value: {payload.get('status')}",
                response_time_ms,
                test_case=test_case
            )
            return

        checks_value = payload.get("checks")
        if not isinstance(checks_value, dict) or checks_value.get("database") is not True:
            run_results.add_failed(
                function_name,
                f"endpoint={endpoint}; unexpected checks value: {checks_value}",
                response_time_ms,
                test_case=test_case
            )
            return

        run_logger.debug("--> %s Canvas backend /v1/health/ready endpoint check passed (HTTP %d; Response time: %d ms)!", component_name_friendly, status_code, response_time_ms)
        run_results.add_passed(function_name, f"endpoint={endpoint}; status={payload['status']}", response_time_ms, test_case=test_case)

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if exc.code == expected_http_status:
            run_logger.debug(
                "--> %s Canvas backend /v1/health/ready endpoint check passed via HTTPError %d (Response time: %d ms)!",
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
        run_results.add_failed(function_name, f"endpoint={endpoint}; HTTPError: {exc}", response_time_ms, test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; URLError: {exc.reason}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError, json.JSONDecodeError) as exc:
        run_results.add_failed(function_name, f"endpoint={endpoint}; {type(exc).__name__}: {exc}", int((perf_counter() - request_started_at) * 1000), test_case=test_case)
        run_logger.debug("Traceback details:", exc_info=True)
