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
import hashlib                                  # noqa: E402  # pylint: disable=wrong-import-position
import hmac                                     # noqa: E402  # pylint: disable=wrong-import-position
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
from datetime import datetime, timezone         # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.parse import urlparse               # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request     # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError    # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# MinIO configuration — reads from environment variables with fallback defaults
# S3 API on port 9000, Console on port 9001
MINIO_ENDPOINT: Final[str] = os.getenv("MINIO_ENDPOINT", "http://127.0.0.1:9000")
MINIO_CONSOLE_ENDPOINT: Final[str] = os.getenv("MINIO_CONSOLE_ENDPOINT", "http://127.0.0.1:9001")
MINIO_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("MINIO_CONNECTION_TIMEOUT", "15"))
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "us-east-1") # Used for AWS Signature V4 when signing S3 API requests; does not affect MinIO behavior

# Public endpoint for external access
MINIO_PUBLIC_ENDPOINT: Final[str] = os.getenv(
    "MINIO_PUBLIC_ENDPOINT",
    f"http://{SanityBase.ENVIRONMENT_NAME}-minio.riai-le.accenture.com",
)

# MinIO S3 credentials — used for authenticated S3 API check (list buckets)
# If either value is empty or unset, the S3 API check falls back to an
# unauthenticated request (expects HTTP 403 to confirm the API is alive).
MINIO_ROOT_USER: Final[str] = os.getenv("MINIO_ROOT_USER", "")
MINIO_ROOT_PASSWORD: Final[str] = os.getenv("MINIO_ROOT_PASSWORD", "")

# Component name for logging and results
COMPONENT_NAME: Final[str] = "minio"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, MINIO_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def check_health_live(endpoint: str, function_name_suffix: str = "") -> None:
    """Check MinIO liveness via its /minio/health/live endpoint.

    The /minio/health/live endpoint returns HTTP 200 when the MinIO server is running.

    Security note: Only connects to the configured endpoint; no authentication required.
    """
    health_url: str = f"{endpoint}/minio/health/live"
    function_name: str = f"Health Check (Liveness){function_name_suffix}"

    logger.info("===> Checking %s liveness at %s <===", COMPONENT_NAME_FRIENDLY, health_url)

    try:
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=MINIO_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug(
                "%s /minio/health/live responded with HTTP %d: %s",
                COMPONENT_NAME_FRIENDLY,
                status_code,
                body or "(empty - healthy)",
            )

            if status_code != 200:
                logger.error(
                    "--> %s liveness check returned non-200 status: %d",
                    COMPONENT_NAME_FRIENDLY,
                    status_code,
                )
                results.add_failed(function_name, f"liveness check returned non-200 status: {status_code}")
                return

        logger.debug("--> %s liveness check passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name, f"Endpoint: {endpoint}")

    except HTTPError as e:
        logger.error("--> %s liveness check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s liveness check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error(
            "--> %s liveness check failed with %s: %s",
            COMPONENT_NAME_FRIENDLY,
            type(e).__name__,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"{type(e).__name__}: {e}")


def check_health_cluster(endpoint: str, function_name_suffix: str = "") -> None:
    """Check MinIO cluster health via its /minio/health/cluster endpoint.

    The /minio/health/cluster endpoint returns HTTP 200 when the MinIO cluster
    has write quorum and is ready to serve requests.

    Security note: Only connects to the configured endpoint; no authentication required.
    """
    cluster_url: str = f"{endpoint}/minio/health/cluster"
    function_name: str = f"Health Check (Cluster){function_name_suffix}"

    logger.info("===> Checking %s cluster health at %s <===", COMPONENT_NAME_FRIENDLY, cluster_url)

    try:
        req = Request(cluster_url, method="GET")
        with urlopen(req, timeout=MINIO_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug(
                "%s /minio/health/cluster responded with HTTP %d: %s",
                COMPONENT_NAME_FRIENDLY,
                status_code,
                body or "(empty - cluster healthy)",
            )

            if status_code != 200:
                logger.error(
                    "--> %s cluster health check returned non-200 status: %d",
                    COMPONENT_NAME_FRIENDLY,
                    status_code,
                )
                results.add_failed(function_name, f"cluster health check returned non-200 status: {status_code}")
                return

        logger.debug("--> %s cluster health check passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(function_name, f"Endpoint: {endpoint}")

    except HTTPError as e:
        logger.error("--> %s cluster health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s cluster health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error(
            "--> %s cluster health check failed with %s: %s",
            COMPONENT_NAME_FRIENDLY,
            type(e).__name__,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(function_name, f"{type(e).__name__}: {e}")


def _sign_s3_request(method: str, url: str, access_key: str, secret_key: str) -> dict[str, str]:
    """Helper function: Compute AWS Signature V4 headers for an S3 request (stdlib only).

    Returns a dict of headers to add to the request (Authorization,
    x-amz-date, x-amz-content-sha256, Host).

    Reference: https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-header-based-auth.html
    """
    service = "s3"
    region = REGION_NAME or "us-east-1"

    parsed = urlparse(url)
    host: str = parsed.hostname or "localhost"
    if parsed.port and parsed.port not in (80, 443):
        host = f"{host}:{parsed.port}"
    uri = parsed.path or "/"
    query_string = parsed.query or ""

    now = datetime.now(timezone.utc)
    amz_date = now.strftime("%Y%m%dT%H%M%SZ")
    date_stamp = now.strftime("%Y%m%d")

    payload_hash = hashlib.sha256(b"").hexdigest()  # empty body for GET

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
    credential_scope = f"{date_stamp}/{region}/{service}/aws4_request"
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
                region,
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


def check_s3_api() -> None:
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
    s3_url: str = f"{MINIO_ENDPOINT}/"
    FUNCTION_NAME: Final[str] = "S3 API Check"

    has_credentials: bool = bool(MINIO_ROOT_USER and MINIO_ROOT_USER.strip()
                                 and MINIO_ROOT_PASSWORD and MINIO_ROOT_PASSWORD.strip())

    if has_credentials:
        logger.info(
            "===> Verifying %s S3 API at %s (authenticated as '%s') <===",
            COMPONENT_NAME_FRIENDLY,
            s3_url,
            MINIO_ROOT_USER,
        )
    else:
        logger.info(
            "===> Verifying %s S3 API at %s (unauthenticated — credentials not provided) <===",
            COMPONENT_NAME_FRIENDLY,
            s3_url,
        )

    try:
        req = Request(s3_url, method="GET")

        # Add SigV4 auth headers when credentials are available
        if has_credentials:
            auth_headers = _sign_s3_request("GET", s3_url, MINIO_ROOT_USER, MINIO_ROOT_PASSWORD)
            for header_name, header_value in auth_headers.items():
                req.add_header(header_name, header_value)

        with urlopen(req, timeout=MINIO_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug(
                "%s S3 root responded with HTTP %d (length %d)",
                COMPONENT_NAME_FRIENDLY,
                status_code,
                len(body),
            )

        # Any 2xx/3xx response means the API is up
        logger.debug("--> %s S3 API check passed (HTTP %d)!", COMPONENT_NAME_FRIENDLY, status_code)
        results.add_passed(FUNCTION_NAME, f"Endpoint: {MINIO_ENDPOINT} -- S3 API responded with HTTP {status_code}")

    except HTTPError as e:
        # HTTP 403 (AccessDenied) on an *unauthenticated* request is expected
        # and proves the S3 API is running.
        if e.code == 403 and not has_credentials:
            logger.debug(
                "%s S3 root returned HTTP 403 (AccessDenied) — API is up and enforcing auth.",
                COMPONENT_NAME_FRIENDLY,
            )
            logger.debug("--> %s S3 API check passed!", COMPONENT_NAME_FRIENDLY)
            results.add_passed(FUNCTION_NAME, f"Endpoint: {MINIO_ENDPOINT} -- Unauthenticated request correctly returned 403 AccessDenied")
            return

        logger.error("--> %s S3 API check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s S3 API check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error(
            "--> %s S3 API check failed with %s: %s",
            COMPONENT_NAME_FRIENDLY,
            type(e).__name__,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_console() -> None:
    """Check that the MinIO Console (web UI) is reachable on its dedicated port.

    The console serves its web assets from the root endpoint.  A successful
    HTTP response (any 2xx/3xx) proves the console process is alive.

    Security note: Only performs a read-only GET; no authentication or state mutation.
    """
    console_url: str = f"{MINIO_CONSOLE_ENDPOINT}/"
    FUNCTION_NAME: Final[str] = "Console Check"

    logger.info("===> Checking %s Console at %s <===", COMPONENT_NAME_FRIENDLY, console_url)

    try:
        req = Request(console_url, method="GET")
        with urlopen(req, timeout=MINIO_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug(
                "%s Console responded with HTTP %d (length %d)",
                COMPONENT_NAME_FRIENDLY,
                status_code,
                len(body),
            )

            if not (200 <= status_code < 400):
                logger.error(
                    "--> %s Console check returned non-2xx/3xx status: %d",
                    COMPONENT_NAME_FRIENDLY,
                    status_code,
                )
                results.add_failed(FUNCTION_NAME, f"Console returned non-2xx/3xx status: {status_code}")
                return

        logger.debug("--> %s Console check passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME, f"Endpoint: {MINIO_CONSOLE_ENDPOINT} -- Console responded with HTTP {status_code}")

    except HTTPError as e:
        # Some console versions redirect or return 307/401 — still proves it's alive
        if e.code in (301, 302, 307, 308, 401):
            logger.debug(
                "%s Console returned HTTP %d — console process is alive (redirect or auth required).",
                COMPONENT_NAME_FRIENDLY,
                e.code,
            )
            logger.debug("--> %s Console check passed!", COMPONENT_NAME_FRIENDLY)
            results.add_passed(FUNCTION_NAME)
            return

        logger.error("--> %s Console check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s Console check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error(
            "--> %s Console check failed with %s: %s",
            COMPONENT_NAME_FRIENDLY,
            type(e).__name__,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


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
    check_health_live(MINIO_ENDPOINT, " [Internal Endpoint]")

    if _base.has_environment_name():
        check_health_live(MINIO_PUBLIC_ENDPOINT, " [Public Endpoint]")
    else:
        results.add_failed(
            "Health Check (Liveness) [Public Endpoint]",
            "ENVIRONMENT_NAME is not set; public endpoint check requires a configured environment name",
        )

    # Step 2: Cluster health check
    check_health_cluster(MINIO_ENDPOINT, " [Internal Endpoint]")

    if _base.has_environment_name():
        check_health_cluster(MINIO_PUBLIC_ENDPOINT, " [Public Endpoint]")
    else:
        results.add_failed(
            "Health Check (Cluster) [Public Endpoint]",
            "ENVIRONMENT_NAME is not set; public endpoint check requires a configured environment name",
        )

    # Step 3: S3 API check
    check_s3_api()

    # Step 4: Console check
    check_console()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(minio_sanity_main))
