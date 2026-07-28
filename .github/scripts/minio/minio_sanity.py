"""Minimal MinIO sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection to the MinIO server.

   MinIO exposes an S3-compatible API on port 9000 and a web console on port 9001.
   Health endpoints (no authentication required):
     - /minio/health/live     — liveness probe  (HTTP 200 when alive)
     - /minio/health/cluster  — cluster health   (HTTP 200 when write-quorum exists)
"""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import argparse                                 # noqa: E402  # pylint: disable=wrong-import-position
import hashlib                                  # noqa: E402  # pylint: disable=wrong-import-position
import hmac                                     # noqa: E402  # pylint: disable=wrong-import-position
import json                                     # noqa: E402  # pylint: disable=wrong-import-position
import logging                                  # noqa: E402  # pylint: disable=wrong-import-position
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
import uuid                                     # noqa: E402  # pylint: disable=wrong-import-position
from datetime import datetime, timezone         # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                   # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.parse import quote, urlparse, urljoin      # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request, build_opener, HTTPRedirectHandler  # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError    # noqa: E402  # pylint: disable=wrong-import-position
import xml.etree.ElementTree as ET              # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# MinIO configuration — reads from environment variables with fallback defaults
# S3 API on port 9000, Console on port 9001
MINIO_ENDPOINT: Final[str] = os.getenv("MINIO_ENDPOINT", "http://127.0.0.1:9000")
MINIO_CONSOLE_ENDPOINT: Final[str] = os.getenv("MINIO_CONSOLE_ENDPOINT", "http://127.0.0.1:9001")
MINIO_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("MINIO_CONNECTION_TIMEOUT", "15"))
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "us-east-1") # Used for AWS Signature V4 when signing S3 API requests; does not affect MinIO behavior

# MinIO S3 credentials — used for authenticated S3 API check (list buckets)
# If either value is empty or unset, the S3 API check falls back to an
# unauthenticated request (expects HTTP 403 to confirm the API is alive).
MINIO_ROOT_USER: Final[str] = os.getenv("MINIO_ROOT_USER", "")
MINIO_ROOT_PASSWORD: Final[str] = os.getenv("MINIO_ROOT_PASSWORD", "")

# Component name for logging and results
COMPONENT_NAME: Final[str] = "minio"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, MINIO_ENDPOINT)
IS_PRODUCTION: Final[bool] = _base.is_production()
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results

# Public endpoint for external access (init after _base to ensure ENVIRONMENT_NAME is loaded)
MINIO_PUBLIC_ENDPOINT: Final[str] = os.getenv(
    "MINIO_PUBLIC_ENDPOINT",
    f"http://{_base.SUBDOMAIN_NAME}-minio.{_base.DOMAIN_NAME}",
)

BROWSER_LIKE_REQUEST_HEADERS: Final[dict[str, str]] = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/123.0.0.0 Safari/537.36"
    ),
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "en-US,en;q=0.9",
}

def check_health_live(
    minio_endpoint: str = MINIO_ENDPOINT,
    timeout_seconds: int = MINIO_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    function_name_suffix: str = "",
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-MINIO-001",
) -> None:
    """Check MinIO liveness via its /minio/health/live endpoint.

    The /minio/health/live endpoint returns HTTP 200 when the MinIO server is running.

    Security note: Only connects to the configured endpoint; no authentication required.
    """
    health_url: str = f"{minio_endpoint}/minio/health/live"
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [Health Check (Liveness){function_name_suffix}]"

    run_logger.info(
        "===> [%s] Checking %s liveness at %s <===",
        test_case,
        component_name_friendly,
        health_url,
    )
    request_started_at: float = perf_counter()

    try:
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug(
                "%s /minio/health/live responded with HTTP %d: %s",
                component_name_friendly,
                status_code,
                body or "(empty - healthy)",
            )

            if status_code != 200:
                run_logger.error(
                    "--> %s liveness check returned non-200 status: %d",
                    component_name_friendly,
                    status_code,
                )
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={health_url}; liveness check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        run_logger.debug("--> %s liveness check passed successfully (Response time: %d ms)!", component_name_friendly, response_time_ms)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={health_url}, HTTP status={status_code}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s liveness check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s liveness check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error(
            "--> %s liveness check failed with %s: %s",
            component_name_friendly,
            type(e).__name__,
            e,
        )
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_health_cluster(
    minio_endpoint: str = MINIO_ENDPOINT,
    function_name_suffix: str = "",
    timeout_seconds: int = MINIO_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-MINIO-002",
) -> None:
    """Check MinIO cluster health via its /minio/health/cluster endpoint.

    The /minio/health/cluster endpoint returns HTTP 200 when the MinIO cluster
    has write quorum and is ready to serve requests.

    Security note: Only connects to the configured endpoint; no authentication required.
    """
    cluster_url: str = f"{minio_endpoint}/minio/health/cluster"
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [Health Check (Cluster){function_name_suffix}]"

    run_logger.info(
        "===> [%s] Checking %s cluster health at %s <===",
        test_case,
        component_name_friendly,
        cluster_url,
    )
    request_started_at: float = perf_counter()

    try:
        req = Request(cluster_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug(
                "%s /minio/health/cluster responded with HTTP %d: %s",
                component_name_friendly,
                status_code,
                body or "(empty - cluster healthy)",
            )

            if status_code != 200:
                run_logger.error(
                    "--> %s cluster health check returned non-200 status: %d",
                    component_name_friendly,
                    status_code,
                )
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={cluster_url}; cluster health check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        run_logger.debug("--> %s cluster health check passed successfully (Response time: %d ms)!", component_name_friendly, response_time_ms)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={cluster_url}, HTTP status={status_code}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s cluster health check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={cluster_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s cluster health check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={cluster_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error(
            "--> %s cluster health check failed with %s: %s",
            component_name_friendly,
            type(e).__name__,
            e,
        )
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={cluster_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_console(
    minio_console_endpoint: str = MINIO_CONSOLE_ENDPOINT,
    timeout_seconds: int = MINIO_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-MINIO-003",
) -> None:
    """Check that the MinIO Console (web UI) is reachable on its dedicated port.

    The console serves its web assets from the root endpoint.  A successful
    HTTP response (any 2xx/3xx) proves the console process is alive.

    Security note: Only performs a read-only GET; no authentication or state mutation.
    """
    console_url: str = f"{minio_console_endpoint}/"
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [Console Check]"

    run_logger.info(
        "===> [%s] Checking %s Console at %s <===",
        test_case,
        component_name_friendly,
        console_url,
    )
    request_started_at: float = perf_counter()

    try:
        req = Request(console_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug(
                "%s Console responded with HTTP %d (length %d)",
                component_name_friendly,
                status_code,
                len(body),
            )

            if not 200 <= status_code < 400:
                run_logger.error(
                    "--> %s Console check returned non-2xx/3xx status: %d",
                    component_name_friendly,
                    status_code,
                )
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={console_url}; Console returned non-2xx/3xx status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        run_logger.debug("--> %s Console check passed successfully (HTTP code: %d; Response time: %d ms)!", component_name_friendly, status_code, response_time_ms)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={console_url}, HTTP status={status_code}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        # Some console versions redirect or return 307/401 — still proves it's alive
        if e.code in (301, 302, 307, 308, 401):
            run_logger.debug(
                "%s Console returned HTTP %d — console process is alive (redirect or auth required).",
                component_name_friendly,
                e.code,
            )
            run_logger.debug("--> %s Console check passed!", component_name_friendly)
            run_results.add_passed(
                FUNCTION_NAME,
                f"endpoint={console_url}; expected status in [301,302,307,308,401], got {e.code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        run_logger.error("--> %s Console check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={console_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s Console check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={console_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error(
            "--> %s Console check failed with %s: %s",
            component_name_friendly,
            type(e).__name__,
            e,
        )
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={console_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_public_console_redirect(
    minio_console_redirect_source_endpoint: str,
    minio_console_redirect_target_endpoint: str,
    timeout_seconds: int = MINIO_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    request_headers: dict[str, str] | None = None,
    test_case: str = "TC-PUB-MINIO-004",
) -> None:
    """Validate that /minio/ redirects to the public console login page and loads successfully."""
    function_name: Final[str] = f"{component_name_friendly} [Console Redirect to Login]"

    run_logger.info(
        "===> [%s] Checking %s console redirect from %s to %s <===",
        test_case,
        component_name_friendly,
        minio_console_redirect_source_endpoint,
        minio_console_redirect_target_endpoint,
    )

    # Keep comparison stable even if callers configure these URLs with or without trailing slashes.
    source_url: str = minio_console_redirect_source_endpoint.rstrip("/") + "/"
    expected_target_url: str = minio_console_redirect_target_endpoint.rstrip("/")
    headers_to_use: dict[str, str] = request_headers or BROWSER_LIKE_REQUEST_HEADERS

    class _NoRedirect(HTTPRedirectHandler):
        """Disable automatic redirect following so we can validate Location explicitly."""

        def redirect_request(self, req, fp, code, msg, headers, newurl):
            return None

    request_started_at: float = perf_counter()
    try:
        source_request = Request(source_url, method="GET", headers=headers_to_use)
        source_opener = build_opener(_NoRedirect())

        try:
            source_response = source_opener.open(source_request, timeout=timeout_seconds)
            redirect_status_code = source_response.status
            location_header = source_response.headers.get("Location", "")
        except HTTPError as exc:
            redirect_status_code = exc.code
            location_header = exc.headers.get("Location", "")

        if redirect_status_code not in (301, 302, 303, 307, 308):
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_results.add_failed(
                function_name,
                (
                    f"source={source_url}; expected redirect status [301,302,303,307,308], "
                    f"got HTTP {redirect_status_code}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        if not location_header:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_results.add_failed(
                function_name,
                f"source={source_url}; redirect response missing Location header",
                response_time_ms,
                test_case=test_case,
            )
            return

        redirected_url: str = urljoin(source_url, location_header).rstrip("/")

        if redirected_url != expected_target_url:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_results.add_failed(
                function_name,
                (
                    f"source={source_url}; expected redirect target {expected_target_url}, "
                    f"got {redirected_url}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        # Follow the redirect manually to validate the target page loads successfully (HTTP 200).
        # Reset the timer to measure the target page load time separately from the initial redirect response.
        request_started_at: float = perf_counter()
        target_request = Request(redirected_url, method="GET", headers=headers_to_use)
        with urlopen(target_request, timeout=timeout_seconds) as target_response:
            target_status_code = target_response.status

        if target_status_code != 200:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_results.add_failed(
                function_name,
                (
                    f"source={source_url}; redirect_target={redirected_url}; "
                    f"expected HTTP 200 on login page, got HTTP {target_status_code}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.debug("--> %s Console redirect check passed successfully (HTTP code: %d; Response time: %d ms)!", component_name_friendly, target_status_code, response_time_ms)
        run_results.add_passed(
            function_name,
            (
                f"source={source_url}; redirect_target={redirected_url}; "
                f"redirect_status={redirect_status_code}; target_status={target_status_code}"
            ),
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if exc.code in (401, 403):
            run_results.add_passed(
                function_name,
                (
                    f"source={source_url}; redirect_target={expected_target_url}; "
                    f"target returned HTTP {exc.code} (auth/protection enforced)"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return
        run_results.add_failed(
            function_name,
            f"source={source_url}; expected_target={expected_target_url}; HTTPError: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)
    except URLError as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_results.add_failed(
            function_name,
            f"source={source_url}; expected_target={expected_target_url}; URLError: {exc.reason}",
            response_time_ms,
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)
    except (OSError, ValueError) as exc:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_results.add_failed(
            function_name,
            f"source={source_url}; expected_target={expected_target_url}; {type(exc).__name__}: {exc}",
            response_time_ms,
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)


def _sign_s3_request(
    method: str,
    url: str,
    access_key: str,
    secret_key: str,
    region_name: str,
    payload: bytes = b"",
) -> dict[str, str]:
    """Helper function: Compute AWS Signature V4 headers for an S3 request (stdlib only).

    Returns a dict of headers to add to the request (Authorization,
    x-amz-date, x-amz-content-sha256, Host).

    Reference: https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-header-based-auth.html
    """
    service = "s3"

    parsed = urlparse(url)
    host: str = parsed.hostname or "localhost"
    if parsed.port and parsed.port not in (80, 443):
        host = f"{host}:{parsed.port}"
    uri = parsed.path or "/"
    query_string = parsed.query or ""

    now = datetime.now(timezone.utc)
    amz_date = now.strftime("%Y%m%dT%H%M%SZ")
    date_stamp = now.strftime("%Y%m%d")

    payload_hash = hashlib.sha256(payload).hexdigest()

    # --- Step 1: Canonical request -------------------------------------------
    canonical_headers = f"host:{host}\nx-amz-content-sha256:{payload_hash}\nx-amz-date:{amz_date}\n"
    signed_headers = "host;x-amz-content-sha256;x-amz-date"

    canonical_request = "\n".join([
        method,
        uri,
        query_string,
        canonical_headers,
        signed_headers,
        payload_hash,
    ])

    # --- Step 2: String to sign ----------------------------------------------
    credential_scope = f"{date_stamp}/{region_name}/{service}/aws4_request"
    string_to_sign = "\n".join([
        "AWS4-HMAC-SHA256",
        amz_date,
        credential_scope,
        hashlib.sha256(canonical_request.encode("utf-8")).hexdigest(),
    ])

    # --- Step 3: Signing key -------------------------------------------------
    def _hmac_sha256(key: bytes, msg: str) -> bytes:
        return hmac.new(key, msg.encode("utf-8"), hashlib.sha256).digest()

    signing_key = _hmac_sha256(
        _hmac_sha256(
            _hmac_sha256(
                _hmac_sha256(("AWS4" + secret_key).encode("utf-8"), date_stamp),
                region_name,
            ),
            service,
        ),
        "aws4_request",
    )

    # --- Step 4: Signature ---------------------------------------------------
    signature = hmac.new(signing_key, string_to_sign.encode("utf-8"), hashlib.sha256).hexdigest()

    authorization = (
        f"AWS4-HMAC-SHA256 "
        f"Credential={access_key}/{credential_scope}, "
        f"SignedHeaders={signed_headers}, "
        f"Signature={signature}"
    )

    return {
        "Authorization": authorization,
        "x-amz-date": amz_date,
        "x-amz-content-sha256": payload_hash,
        "Host": host,
    }


def _parse_first_bucket_name(list_buckets_xml: str) -> str | None:
    """Extract the first bucket name from S3 ListBuckets XML."""
    try:
        root = ET.fromstring(list_buckets_xml)
    except ET.ParseError:
        return None

    bucket_elements = root.findall(".//{*}Buckets/{*}Bucket/{*}Name")
    for element in bucket_elements:
        if element.text and element.text.strip():
            return element.text.strip()
    return None


def _resolve_target_bucket(
    minio_endpoint: str,
    timeout_seconds: int,
    minio_root_user: str,
    minio_root_password: str,
    region_name: str,
) -> tuple[str | None, str]:
    """Resolve bucket for object lifecycle checks.

    Priority:
      1. MINIO_SANITY_BUCKET env var
      2. First bucket returned by authenticated ListBuckets
    """
    configured_bucket = os.getenv("MINIO_SANITY_BUCKET", "").strip()
    if configured_bucket:
        return configured_bucket, "MINIO_SANITY_BUCKET"

    s3_url = f"{minio_endpoint}/"
    request = Request(s3_url, method="GET")
    headers = _sign_s3_request(
        "GET",
        s3_url,
        minio_root_user,
        minio_root_password,
        region_name,
    )
    for header_name, header_value in headers.items():
        request.add_header(header_name, header_value)

    with urlopen(request, timeout=timeout_seconds) as response:
        body = response.read().decode("utf-8")

    first_bucket = _parse_first_bucket_name(body)
    if not first_bucket:
        return None, "no buckets available and MINIO_SANITY_BUCKET not set"
    return first_bucket, "first bucket from ListBuckets"


def _verify_s3_object_absent(
    object_url: str,
    timeout_seconds: int,
    access_key: str,
    secret_key: str,
    region_name: str,
) -> bool:
    """Return True only when a signed post-delete GET proves absence."""
    request = Request(object_url, method="GET")
    for header_name, header_value in _sign_s3_request(
            "GET", object_url, access_key, secret_key, region_name).items():
        request.add_header(header_name, header_value)
    try:
        with urlopen(request, timeout=timeout_seconds) as response:
            response.read()
        return False
    except HTTPError as exc:
        try:
            if exc.code in (404, 410):
                return True
            raise
        finally:
            exc.close()


def check_s3_object_lifecycle(
    minio_endpoint: str = MINIO_ENDPOINT,
    timeout_seconds: int = MINIO_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    minio_root_user: str = MINIO_ROOT_USER,
    minio_root_password: str = MINIO_ROOT_PASSWORD,
    region_name: str = REGION_NAME,
    test_case: str = "TC-PRIVATE-MINIO-006",
    bucket_name: str | None = None,
    run_id: str | None = None,
    key_prefix: str = "riai/sanity/minio",
    require_explicit_bucket: bool = False,
) -> dict[str, object]:
    """Reversible object lifecycle check: PUT -> GET -> DELETE.

    This helper is intentionally separated so it can be reused by future
    MinIO integration scenarios.
    """
    function_name: Final[str] = f"{component_name_friendly} [S3 Object Lifecycle Check]"
    request_started_at: float = perf_counter()
    lifecycle_result: dict[str, object] = {
        "component": COMPONENT_NAME,
        "test_case": test_case,
        "bucket": bucket_name,
        "run_id": run_id,
        "key": None,
        "put_attempted": False,
        "checksum_verified": False,
        "cleanup_attempted": False,
        "cleanup_verified": False,
        "status": "FAILED",
    }

    run_logger.info(
        "===> [%s] Running %s S3 object lifecycle check (PUT/GET/DELETE) at %s <===",
        test_case,
        component_name_friendly,
        minio_endpoint,
    )

    has_credentials: bool = bool(
        minio_root_user and minio_root_user.strip() and
        minio_root_password and minio_root_password.strip()
    )
    if not has_credentials:
        run_results.add_skipped(
            function_name,
            "S3 object lifecycle requires MINIO_ROOT_USER and MINIO_ROOT_PASSWORD",
            None,
            test_case=test_case,
        )
        lifecycle_result["status"] = "SKIPPED"
        lifecycle_result["reason"] = "credentials unavailable"
        return lifecycle_result

    bucket_source = "explicit argument"
    if not bucket_name:
        if require_explicit_bucket:
            run_results.add_failed(
                function_name,
                "An explicit bucket is required for Enterprise Memory integration",
                None,
                test_case=test_case,
            )
            lifecycle_result["reason"] = "explicit bucket required"
            return lifecycle_result
        try:
            bucket_name, bucket_source = _resolve_target_bucket(
                minio_endpoint=minio_endpoint,
                timeout_seconds=timeout_seconds,
                minio_root_user=minio_root_user,
                minio_root_password=minio_root_password,
                region_name=region_name,
            )
        except (HTTPError, URLError, OSError, ValueError) as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_results.add_failed(
                function_name,
                f"Failed resolving target bucket for object lifecycle: {type(e).__name__}: {e}",
                response_time_ms,
                test_case=test_case,
            )
            lifecycle_result["reason"] = f"{type(e).__name__}: {e}"
            return lifecycle_result

    if not bucket_name:
        run_results.add_skipped(
            function_name,
            "No target bucket available (configure MINIO_SANITY_BUCKET or create at least one bucket)",
            None,
            test_case=test_case,
        )
        lifecycle_result["status"] = "SKIPPED"
        lifecycle_result["reason"] = "no target bucket"
        return lifecycle_result

    run_logger.debug(
        "Target bucket resolved: bucket='%s', source='%s'",
        bucket_name,
        bucket_source,
    )
    run_logger.debug(
        "Using MinIO bucket '%s' (source: %s) for object lifecycle test",
        bucket_name,
        bucket_source,
    )

    run_id = (run_id or uuid.uuid4().hex).strip()
    normalized_prefix = key_prefix.strip().strip("/")
    if not run_id or not normalized_prefix or ".." in normalized_prefix.split("/"):
        run_results.add_failed(
            function_name,
            "run_id and strict test key prefix are required",
            None,
            test_case=test_case,
        )
        lifecycle_result["reason"] = "invalid run_id or key prefix"
        return lifecycle_result
    object_key = f"{normalized_prefix}/{test_case}/{run_id}.json"
    lifecycle_result.update(
        bucket=bucket_name, run_id=run_id, key=object_key)
    payload = {
        "component": COMPONENT_NAME,
        "test_case": test_case,
        "run_id": run_id,
        "environment": _base.ENVIRONMENT_NAME,
        "created_at_utc": datetime.now(timezone.utc).isoformat(),
    }
    payload_bytes = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
    expected_sha256 = hashlib.sha256(payload_bytes).hexdigest()

    object_path = f"/{bucket_name}/{quote(object_key, safe='/-_.~')}"
    object_url = f"{minio_endpoint}{object_path}"

    run_logger.debug("Prepared object key: %s", object_key)
    run_logger.debug("Prepared payload bytes: %d", len(payload_bytes))
    run_logger.debug("Expected payload sha256: %s", expected_sha256)

    put_attempted = False
    try:
        if not _verify_s3_object_absent(
                object_url, timeout_seconds, minio_root_user,
                minio_root_password, region_name):
            raise ValueError(
                "Refusing to overwrite a pre-existing object for this run ID")

        # PUT object
        put_request = Request(object_url, data=payload_bytes, method="PUT")
        put_headers = _sign_s3_request(
            "PUT",
            object_url,
            minio_root_user,
            minio_root_password,
            region_name,
            payload=payload_bytes,
        )
        for header_name, header_value in put_headers.items():
            put_request.add_header(header_name, header_value)
        put_request.add_header("Content-Type", "application/json")

        # Mark before I/O: a timeout or broken response can still mean MinIO
        # persisted the object, so cleanup must run after ambiguous PUTs.
        put_attempted = True
        lifecycle_result["put_attempted"] = True
        with urlopen(put_request, timeout=timeout_seconds) as put_response:
            if not 200 <= put_response.status < 300:
                raise ValueError(f"PUT returned HTTP {put_response.status}")
            run_logger.debug("PUT succeeded for key '%s' with HTTP %d", object_key, put_response.status)
        # GET object and verify checksum
        get_request = Request(object_url, method="GET")
        get_headers = _sign_s3_request(
            "GET",
            object_url,
            minio_root_user,
            minio_root_password,
            region_name,
        )
        for header_name, header_value in get_headers.items():
            get_request.add_header(header_name, header_value)

        with urlopen(get_request, timeout=timeout_seconds) as get_response:
            if get_response.status != 200:
                raise ValueError(f"GET returned HTTP {get_response.status}")
            response_bytes = get_response.read()
            run_logger.debug(
                "GET succeeded for key '%s' with HTTP %d (bytes=%d)",
                object_key,
                get_response.status,
                len(response_bytes),
            )

        actual_sha256 = hashlib.sha256(response_bytes).hexdigest()
        run_logger.debug("Actual payload sha256: %s", actual_sha256)
        if actual_sha256 != expected_sha256:
            raise ValueError(
                "Object checksum mismatch after GET "
                f"(expected={expected_sha256}, actual={actual_sha256})"
            )
        run_logger.debug("Content verification passed for key '%s'", object_key)
        lifecycle_result["checksum_verified"] = True

        # DELETE object
        delete_request = Request(object_url, method="DELETE")
        delete_headers = _sign_s3_request(
            "DELETE",
            object_url,
            minio_root_user,
            minio_root_password,
            region_name,
        )
        for header_name, header_value in delete_headers.items():
            delete_request.add_header(header_name, header_value)

        with urlopen(delete_request, timeout=timeout_seconds) as delete_response:
            if not 200 <= delete_response.status < 300:
                raise ValueError(f"DELETE returned HTTP {delete_response.status}")
            run_logger.debug("DELETE succeeded for key '%s' with HTTP %d", object_key, delete_response.status)

        if not _verify_s3_object_absent(
                object_url, timeout_seconds, minio_root_user,
                minio_root_password, region_name):
            raise ValueError(
                "Object still present after DELETE (post-delete GET succeeded)")
        lifecycle_result["cleanup_attempted"] = True
        lifecycle_result["cleanup_verified"] = True
        lifecycle_result["status"] = "PASSED"

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.debug(
            "--> %s S3 object lifecycle check passed (Response time: %d ms)!",
            component_name_friendly,
            response_time_ms,
        )
        run_results.add_passed(
            function_name,
            (
                f"bucket={bucket_name}; key={object_key}; "
                f"PUT/GET/DELETE validated; sha256={expected_sha256}"
            ),
            response_time_ms,
            test_case=test_case,
        )

    except (HTTPError, URLError, OSError, ValueError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_results.add_failed(
            function_name,
            f"bucket={bucket_name}; key={object_key}; {type(e).__name__}: {e}",
            response_time_ms,
            test_case=test_case,
        )
        lifecycle_result["reason"] = f"{type(e).__name__}: {e}"

    finally:
        # Cleanup is mandatory after every attempted PUT, including ambiguous
        # timeout/connection failures where persistence is unknown.
        if put_attempted:
            lifecycle_result["cleanup_attempted"] = True
            try:
                cleanup_request = Request(object_url, method="DELETE")
                cleanup_headers = _sign_s3_request(
                    "DELETE",
                    object_url,
                    minio_root_user,
                    minio_root_password,
                    region_name,
                )
                for header_name, header_value in cleanup_headers.items():
                    cleanup_request.add_header(header_name, header_value)
                with urlopen(cleanup_request, timeout=timeout_seconds):
                    run_logger.debug("Final cleanup DELETE attempted for key '%s'", object_key)
                if not _verify_s3_object_absent(
                        object_url, timeout_seconds, minio_root_user,
                        minio_root_password, region_name):
                    raise ValueError(
                        "object still present after final cleanup DELETE")
                lifecycle_result["cleanup_verified"] = True
            except (HTTPError, URLError, OSError, ValueError) as cleanup_error:
                run_logger.warning(
                    "Cleanup warning for MinIO object '%s' in bucket '%s': %s",
                    object_key,
                    bucket_name,
                    cleanup_error,
                )
                lifecycle_result["cleanup_verified"] = False
                lifecycle_result["status"] = "FAILED"
                lifecycle_result["cleanup_error"] = (
                    f"{type(cleanup_error).__name__}: {cleanup_error}")
                response_time_ms = int(
                    (perf_counter() - request_started_at) * 1000)
                run_results.add_failed(
                    function_name,
                    f"bucket={bucket_name}; key={object_key}; cleanup "
                    f"verification failed: {type(cleanup_error).__name__}: "
                    f"{cleanup_error}",
                    response_time_ms,
                    test_case=test_case,
                )
    return lifecycle_result


def check_s3_api(
    minio_endpoint: str = MINIO_ENDPOINT,
    timeout_seconds: int = MINIO_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    minio_root_user: str = MINIO_ROOT_USER,
    minio_root_password: str = MINIO_ROOT_PASSWORD,
    region_name: str = REGION_NAME,
    test_case: str = "TC-PRIVATE-MINIO-005",
) -> None:
    """Verify the MinIO S3-compatible API is responding on the root endpoint.

    If MINIO_ROOT_USER and MINIO_ROOT_PASSWORD are set, sends an
    authenticated ListBuckets request (GET /) using AWS Signature V4.
    A successful HTTP 200 response with bucket XML confirms the API is
    fully operational.

    If credentials are *not* set, falls back to an unauthenticated GET.
    An unauthenticated request returns HTTP 403 (AccessDenied), which
    still confirms the S3 API is up and processing requests.

    Security note: Performs a read-only request with no side effects.
    """
    s3_url: str = f"{minio_endpoint}/"
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [S3 API Check]"

    has_credentials: bool = bool(minio_root_user and minio_root_user.strip()
                                 and minio_root_password and minio_root_password.strip())

    auth_mode = "authenticated" if has_credentials else "unauthenticated"
    run_logger.info(
        "===> [%s] Running %s S3 API check at %s (%s) <===",
        test_case,
        component_name_friendly,
        s3_url,
        auth_mode,
    )
    request_started_at: float = perf_counter()

    try:
        req = Request(s3_url, method="GET")

        # Add SigV4 auth headers when credentials are available
        if has_credentials:
            auth_headers = _sign_s3_request("GET", s3_url, minio_root_user, minio_root_password, region_name)
            for header_name, header_value in auth_headers.items():
                req.add_header(header_name, header_value)

        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug(
                "%s S3 root responded with HTTP %d (length %d)",
                component_name_friendly,
                status_code,
                len(body),
            )

        # Any 2xx/3xx response means the API is up
        run_logger.debug("--> %s S3 API check passed (HTTP code: %d; Response time: %d ms)!", component_name_friendly, status_code, response_time_ms)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={s3_url}; S3 API responded with HTTP {status_code}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        # HTTP 403 (AccessDenied) on an *unauthenticated* request is expected
        # and proves the S3 API is running.
        if e.code == 403 and not has_credentials:
            run_logger.debug(
                "%s S3 root returned HTTP 403 (AccessDenied) — API is up and enforcing auth.",
                component_name_friendly,
            )
            run_logger.debug("--> %s S3 API check passed!", component_name_friendly)
            run_results.add_passed(FUNCTION_NAME, f"endpoint={s3_url}; Unauthenticated request correctly returned HTTP 403 'AccessDenied'", response_time_ms, test_case=test_case)
            return

        run_logger.error("--> %s S3 API check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={s3_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s S3 API check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={s3_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error(
            "--> %s S3 API check failed with %s: %s",
            component_name_friendly,
            type(e).__name__,
            e,
        )
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={s3_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def minio_sanity_main() -> None:
    """Main function for the MinIO sanity script.

    Steps:
        1. Check MinIO liveness via /minio/health/live
        2. Check MinIO cluster health via /minio/health/cluster
        3. Verify the S3-compatible API is responding
        4. Check the MinIO Console (web UI) is reachable

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: Liveness check
    check_health_live(minio_endpoint=MINIO_ENDPOINT, function_name_suffix=" Internal")

    if _base.has_environment_name():
        check_health_live(minio_endpoint=MINIO_PUBLIC_ENDPOINT, function_name_suffix=" Public")
    else:
        results.add_failed(
            "Health Check (Liveness) [Public Endpoint]",
            "ENVIRONMENT_NAME is not set; public endpoint check requires a configured environment name",
            response_time_ms=None,
            test_case="TC-PUB-MINIO-001",
        )

    # Step 2: Cluster health check
    check_health_cluster(minio_endpoint=MINIO_ENDPOINT, function_name_suffix=" Internal")

    if _base.has_environment_name():
        check_health_cluster(minio_endpoint=MINIO_PUBLIC_ENDPOINT, function_name_suffix=" Public")
    else:
        results.add_failed(
            "Health Check (Cluster) [Public Endpoint]",
            "ENVIRONMENT_NAME is not set; public endpoint check requires a configured environment name",
            response_time_ms=None,
            test_case="TC-PUB-MINIO-002",
        )

    # Step 3: Console check
    check_console()

    # Step 4: S3 API check
    check_s3_api()

    # Step 5: Reversible S3 object lifecycle (non-production only)
    if IS_PRODUCTION:
        results.add_skipped(
            f"{COMPONENT_NAME_FRIENDLY} [S3 Object Lifecycle Check]",
            "Skipped in production mode (read-only): object PUT/GET/DELETE mutation is disabled",
            None,
            test_case="TC-PRIVATE-MINIO-006",
        )
    else:
        check_s3_object_lifecycle()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


def minio_lifecycle_main(argv: list[str] | None = None) -> int:
    """Focused CLI mode that reuses the authoritative lifecycle function."""
    parser = argparse.ArgumentParser(
        description="Run only the reversible MinIO object lifecycle check")
    parser.add_argument("--bucket", required=True)
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--key-prefix", required=True)
    args = parser.parse_args(argv)
    lifecycle = check_s3_object_lifecycle(
        bucket_name=args.bucket,
        run_id=args.run_id,
        key_prefix=args.key_prefix,
        require_explicit_bucket=True,
    )
    print(json.dumps(lifecycle, indent=2, default=str))
    results.print_results()
    return results.get_return_code()


if __name__ == "__main__":
    if "--lifecycle-only" in sys.argv:
        focused_args = [
            arg for arg in sys.argv[1:] if arg != "--lifecycle-only"]
        sys.exit(minio_lifecycle_main(focused_args))
    sys.exit(_base.execute(minio_sanity_main))
