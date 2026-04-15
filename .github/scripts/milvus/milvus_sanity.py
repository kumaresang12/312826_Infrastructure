"""Minimal Milvus sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection to the Milvus db."""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import http.client                                 # noqa: E402  # pylint: disable=wrong-import-position
import os                                          # noqa: E402  # pylint: disable=wrong-import-position
import time                                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                           # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError       # noqa: E402  # pylint: disable=wrong-import-position
from pymilvus import MilvusClient, MilvusException # noqa: E402  # pylint: disable=wrong-import-position
from pymilvus import __version__ as milvus_version # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Milvus client / db configuration - reads from environment variables with fallback defaults
MILVUS_ENDPOINT: Final[str] = os.getenv("MILVUS_ENDPOINT", "http://127.0.0.1:19530")
MILVUS_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("MILVUS_CONNECTION_TIMEOUT", "15"))
MILVUS_DB_NAME: Final[str] = os.getenv("MILVUS_DB_NAME", "default")

# Milvus internal services - health/metrics endpoints (HTTP)
# The streaming node typically runs on port 9091 and exposes /healthz and /metrics
MILVUS_STREAMINGNODE_ENDPOINT: Final[str] = os.getenv("MILVUS_STREAMINGNODE_ENDPOINT", "http://127.0.0.1:9092")

# Additional Milvus internal services
MILVUS_QUERYNODE_ENDPOINT: Final[str] = os.getenv("MILVUS_QUERYNODE_ENDPOINT", "http://127.0.0.1:9093")
MILVUS_MIXCOORD_ENDPOINT: Final[str] = os.getenv("MILVUS_MIXCOORD_ENDPOINT", "http://127.0.0.1:9094")
MILVUS_DATANODE_ENDPOINT: Final[str] = os.getenv("MILVUS_DATANODE_ENDPOINT", "http://127.0.0.1:9095")

# Milvus dependency services
# Local ports must match the port-forwarding script (portforwarding.ps1)
MILVUS_ETCD_ENDPOINT: Final[str] = os.getenv("MILVUS_ETCD_ENDPOINT", "http://127.0.0.1:2379")
MILVUS_PULSAR_ZOOKEEPER_ENDPOINT: Final[str] = os.getenv("MILVUS_PULSAR_ZOOKEEPER_ENDPOINT", "http://127.0.0.1:8000")
MILVUS_PULSAR_BOOKIE_ENDPOINT: Final[str] = os.getenv("MILVUS_PULSAR_BOOKIE_ENDPOINT", "http://127.0.0.1:8001")
MILVUS_PULSAR_BROKER_ENDPOINT: Final[str] = os.getenv("MILVUS_PULSAR_BROKER_ENDPOINT", "http://127.0.0.1:8082")
MILVUS_PULSAR_PROXY_ENDPOINT: Final[str] = os.getenv("MILVUS_PULSAR_PROXY_ENDPOINT", "http://127.0.0.1:8083")

# HTTP retry configuration for transient connection errors (e.g. RemoteDisconnected)
HTTP_MAX_RETRIES: Final[int] = int(os.getenv("MILVUS_HTTP_MAX_RETRIES", "5"))
HTTP_RETRY_DELAY_S: Final[float] = float(os.getenv("MILVUS_HTTP_RETRY_DELAY_S", "3"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "milvus"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, MILVUS_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results

# ---------------------------------------------------------------------------
# URL helper with retries for transient errors (e.g. RemoteDisconnected, ConnectionResetError)
# ---------------------------------------------------------------------------
def _urlopen_with_retry(req: Request,
                        timeout: int = MILVUS_CONNECTION_TIMEOUT,
                        max_retries: int = HTTP_MAX_RETRIES,
                        delay: float = HTTP_RETRY_DELAY_S) -> http.client.HTTPResponse:
    """Call urlopen with automatic retries on transient connection errors.

    Retries on RemoteDisconnected and ConnectionResetError which are common
    when services (e.g. Pulsar Broker) are briefly unavailable.

    Args:
        req: The urllib Request object.
        timeout: Socket timeout in seconds.
        max_retries: Maximum number of attempts (default from HTTP_MAX_RETRIES).
        delay: Seconds to wait between retries (doubles each retry).

    Returns:
        The HTTPResponse from a successful urlopen call.

    Raises:
        The last exception if all retries are exhausted.
    """
    last_exc: Exception | None = None
    for attempt in range(1, max_retries + 1):
        try:
            return urlopen(req, timeout=timeout)
        except (http.client.RemoteDisconnected, ConnectionResetError, ConnectionAbortedError) as exc:
            last_exc = exc
            if attempt < max_retries:
                wait: float = delay * (2 ** (attempt - 1))  # exponential backoff: 3s, 6s, 12s …
                logger.warning(
                    "Transient error on %s (attempt %d/%d: %s). Retrying in %ds…",
                    req.full_url, attempt, max_retries, exc, int(wait),
                )
                time.sleep(wait)
            else:
                logger.debug("All %d attempts exhausted for %s.", max_retries, req.full_url)
    raise last_exc  # type: ignore[misc]


def check_db_connection(test_case: str = "TC-PRIVATE-MILVUS-001") -> None:
    """Check the ability to connect to the Milvus database and perform basic operations.

    This verifies that the Milvus service is reachable and responsive on the configured endpoint,
    and that we can successfully list databases and describe the target database.

    Security note: Only connects to the configured internal endpoint.
    """
    FUNCTION_NAME: Final[str] = "Milvus DB"
    client: MilvusClient | None = None
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking Milvus DB connection at %s <===", MILVUS_ENDPOINT)

    try:
        logger.debug("%s client version: %s", COMPONENT_NAME.capitalize(), milvus_version)

        # Connect to Milvus using the MilvusClient from pymilvus
        client = MilvusClient(uri=MILVUS_ENDPOINT,
                              timeout=MILVUS_CONNECTION_TIMEOUT,
                              database=MILVUS_DB_NAME)

        # Check if we successfully connected to Milvus by verifying that we can list databases
        databases: list[str] = client.list_databases()
        if databases is None:
            error_msg: str = f"--> Failed to connect to Milvus at {MILVUS_ENDPOINT}. No databases found."
            logger.error(error_msg)
            raise ConnectionError(error_msg)

        # Log the connection details and some basic information about the Milvus instance
        logger.debug("Connected to %s at %s", COMPONENT_NAME_FRIENDLY, MILVUS_ENDPOINT)
        logger.debug("List all databases: %s", client.list_databases())
        logger.debug("'%s' database details: %s", MILVUS_DB_NAME, client.describe_database(db_name=MILVUS_DB_NAME))
        logger.debug("List collections: %s (empty for newly created database)", client.list_collections())
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)        
        logger.debug("--> %s db sanity checks passed successfully (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={MILVUS_ENDPOINT}; database={MILVUS_DB_NAME}", response_time_ms, test_case=test_case)

    except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError) as e:
        logger.error("--> %s db sanity checks failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={MILVUS_ENDPOINT}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)

    finally:
        if client is not None:
            logger.debug("%s connection cleanup.", COMPONENT_NAME_FRIENDLY)
            client.close()
            logger.debug("%s client connection closed.", COMPONENT_NAME_FRIENDLY)


def check_streamingnode(test_case: str = "TC-PRIVATE-MILVUS-002") -> None:
    """Check the health of the Milvus streaming node via its HTTP health endpoint.

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{MILVUS_STREAMINGNODE_ENDPOINT}/healthz"
    metrics_url: str = f"{MILVUS_STREAMINGNODE_ENDPOINT}/metrics"
    FUNCTION_NAME: Final[str] = "StreamingNode"
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking Milvus StreamingNode health at %s <===", health_url)

    try:
        # Check /healthz endpoint
        req = Request(health_url, method="GET")
        with _urlopen_with_retry(req) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("StreamingNode /healthz responded with HTTP %d: %s", status_code, body)

            if status_code != 200:
                logger.error("--> StreamingNode health check returned non-200 status: %d", status_code)
                response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={health_url}; health check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        # Check /metrics endpoint (Prometheus format) to verify the node is exporting metrics
        req = Request(metrics_url, method="GET")
        with _urlopen_with_retry(req) as response:
            metrics_status: int = response.status
            metrics_body: str = response.read().decode("utf-8")
            # Count metric lines (lines not starting with # are metric samples)
            metric_lines: int = sum(1 for line in metrics_body.splitlines() if line and not line.startswith("#"))
            logger.debug("StreamingNode /metrics responded with HTTP %d (%d metric samples)", metrics_status, metric_lines)

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> StreamingNode sanity checks passed successfully (Response time: %d ms)!", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"health_endpoint={health_url}; metrics_endpoint={metrics_url}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as e:
        logger.error("--> %s StreamingNode health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        logger.error("--> %s StreamingNode health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        logger.error("--> %s StreamingNode health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def _check_healthz_metrics(service_name: str, endpoint: str, test_case: str) -> None:
    """Generic health check for Milvus internal services exposing /healthz and /metrics.

    Args:
        service_name: Human-readable name of the service for logging.
        endpoint: Base URL of the service (e.g. http://127.0.0.1:9091).

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{endpoint}/healthz"
    metrics_url: str = f"{endpoint}/metrics"
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking %s health at %s <===", service_name, health_url)

    try:
        # Check /healthz endpoint
        req = Request(health_url, method="GET")
        with _urlopen_with_retry(req) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("%s /healthz responded with HTTP %d: %s", service_name, status_code, body)

            if status_code != 200:
                logger.error("--> %s health check returned non-200 status: %d", service_name, status_code)
                response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    service_name,
                    f"endpoint={health_url}; health check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        # Check /metrics endpoint (Prometheus format)
        req = Request(metrics_url, method="GET")
        with _urlopen_with_retry(req) as response:
            metrics_status: int = response.status
            metrics_body: str = response.read().decode("utf-8")
            metric_lines: int = sum(1 for line in metrics_body.splitlines() if line and not line.startswith("#"))
            logger.debug("%s /metrics responded with HTTP %d (%d metric samples)", service_name, metrics_status, metric_lines)

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s sanity checks passed successfully (Response time: %d ms)!", service_name, response_time_ms)
        results.add_passed(
            service_name,
            f"health_endpoint={health_url}; metrics_endpoint={metrics_url}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as e:
        logger.error("--> %s health check failed with HTTPError: %s", service_name, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(service_name, f"endpoint={health_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        logger.error("--> %s health check failed: %s", service_name, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(service_name, f"endpoint={health_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        logger.error("--> %s health check failed with %s: %s", service_name, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(service_name, f"endpoint={health_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_querynode(test_case: str = "TC-PRIVATE-MILVUS-003") -> None:
    """Check the health of the Milvus query node (handles search/query execution)."""
    _check_healthz_metrics("QueryNode", MILVUS_QUERYNODE_ENDPOINT, test_case)


def check_mixcoord(test_case: str = "TC-PRIVATE-MILVUS-004") -> None:
    """Check the health of the MixCoord (unified coordinator: RootCoord + DataCoord + QueryCoord + IndexCoord)."""
    _check_healthz_metrics("MixCoord", MILVUS_MIXCOORD_ENDPOINT, test_case)


def check_datanode(test_case: str = "TC-PRIVATE-MILVUS-005") -> None:
    """Check the health of the Milvus data node (handles data insertion and segment storage)."""
    _check_healthz_metrics("DataNode", MILVUS_DATANODE_ENDPOINT, test_case)


def check_etcd(test_case: str = "TC-PRIVATE-MILVUS-006") -> None:
    """Check the health of the etcd metadata store via its /health endpoint.

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{MILVUS_ETCD_ENDPOINT}/health"
    FUNCTION_NAME: Final[str] = "etcd"
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking etcd health at %s <===", health_url)

    try:
        req = Request(health_url, method="GET")
        with _urlopen_with_retry(req) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("etcd /health responded with HTTP %d: %s", status_code, body)

            if status_code != 200:
                logger.error("--> etcd health check returned non-200 status: %d", status_code)
                response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={health_url}; health check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> etcd sanity check passed successfully (Response time: %d ms)!", response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={health_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        logger.error("--> %s etcd health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        logger.error("--> %s etcd health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        logger.error("--> %s etcd health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_pulsar_zookeeper(test_case: str = "TC-PRIVATE-MILVUS-007") -> None:
    """Check ZooKeeper health via common HTTP endpoints on port 8000.

    Tries /commands/ruok first (admin server), then falls back to /metrics.

    Security note: Only connects to the configured internal endpoint.
    """
    FUNCTION_NAME: Final[str] = "Pulsar ZooKeeper"
    # Try endpoints in order of preference
    endpoints: list[str] = [
        f"{MILVUS_PULSAR_ZOOKEEPER_ENDPOINT}/commands/ruok",
        f"{MILVUS_PULSAR_ZOOKEEPER_ENDPOINT}/commands",
        f"{MILVUS_PULSAR_ZOOKEEPER_ENDPOINT}/metrics",
        f"{MILVUS_PULSAR_ZOOKEEPER_ENDPOINT}/",
    ]

    logger.info("===> Checking Pulsar ZooKeeper health at %s <===", MILVUS_PULSAR_ZOOKEEPER_ENDPOINT)
    request_started_at: float = time.perf_counter()

    for url in endpoints:
        try:
            req = Request(url, method="GET")
            with _urlopen_with_retry(req) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8").strip()

                if status_code == 200:
                    # Truncate body for logging if it's very long (e.g. metrics)
                    display_body: str = body[:200] + "..." if len(body) > 200 else body
                    logger.debug("ZooKeeper %s responded with HTTP %d: %s", url, status_code, display_body)
                    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
                    logger.debug("--> Pulsar ZooKeeper sanity check passed successfully (Response time: %d ms)!", response_time_ms)
                    results.add_passed(
                        FUNCTION_NAME,
                        f"endpoint={MILVUS_PULSAR_ZOOKEEPER_ENDPOINT}; successful_url={url}",
                        response_time_ms,
                        test_case=test_case,
                    )
                    return
    
        except URLError:
            logger.debug("ZooKeeper endpoint %s not available, trying next...", url)
            continue

        except (OSError, ValueError):
            logger.debug("ZooKeeper endpoint %s failed, trying next...", url)
            continue

    logger.error("--> ZooKeeper health check failed: no known endpoint responded on %s", MILVUS_PULSAR_ZOOKEEPER_ENDPOINT)
    logger.debug("Tried endpoints: %s", endpoints)
    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    results.add_failed(
        FUNCTION_NAME,
        f"endpoint={MILVUS_PULSAR_ZOOKEEPER_ENDPOINT}; no known endpoint responded",
        response_time_ms,
        test_case=test_case,
    )


def check_pulsar_bookie(test_case: str = "TC-PRIVATE-MILVUS-008") -> None:
    """Check Pulsar BookKeeper bookie health via /api/v1/bookie/state (port 8000).

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{MILVUS_PULSAR_BOOKIE_ENDPOINT}/api/v1/bookie/state"
    FUNCTION_NAME: Final[str] = "Pulsar Bookie"
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking Pulsar Bookie health at %s <===", health_url)

    try:
        req = Request(health_url, method="GET")
        with _urlopen_with_retry(req) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("Pulsar Bookie /api/v1/bookie/state responded with HTTP %d: %s", status_code, body)

            if status_code != 200:
                logger.error("--> Pulsar Bookie health check returned non-200 status: %d", status_code)
                response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={health_url}; health check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> Pulsar Bookie sanity check passed successfully (Response time: %d ms)!", response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={health_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        logger.error("--> %s Pulsar Bookie failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        logger.error("--> %s Pulsar Bookie health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        logger.error("--> %s Pulsar Bookie health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_pulsar_broker(test_case: str = "TC-PRIVATE-MILVUS-009") -> None:
    """Check Pulsar Broker health via /admin/v2/brokers/health (port 8080).

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{MILVUS_PULSAR_BROKER_ENDPOINT}/admin/v2/brokers/health"
    FUNCTION_NAME: Final[str] = "Pulsar Broker"
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking Pulsar Broker health at %s <===", health_url)

    try:
        req = Request(health_url, method="GET")
        with _urlopen_with_retry(req) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("Pulsar Broker /admin/v2/brokers/health responded with HTTP %d: %s", status_code, body)

            if status_code != 200:
                logger.error("--> Pulsar Broker health check returned non-200 status: %d", status_code)
                response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={health_url}; health check returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> Pulsar Broker sanity check passed successfully! (Response time: %d ms)", response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={health_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        logger.error("--> %s Pulsar Broker failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        logger.error("--> %s Pulsar Broker health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        logger.error("--> %s Pulsar Broker health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={health_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def check_pulsar_proxy(test_case: str = "TC-PRIVATE-MILVUS-010") -> None:
    """Check Pulsar Proxy health via /metrics (port 8080).

    Security note: Only connects to the configured internal endpoint.
    """
    metrics_url: str = f"{MILVUS_PULSAR_PROXY_ENDPOINT}/metrics"
    FUNCTION_NAME: Final[str] = "Pulsar Proxy"
    request_started_at: float = time.perf_counter()

    logger.info("===> Checking Pulsar Proxy health at %s <===", metrics_url)

    try:
        req = Request(metrics_url, method="GET")
        with _urlopen_with_retry(req) as response:
            status_code: int = response.status
            metrics_body: str = response.read().decode("utf-8")
            metric_lines: int = sum(1 for line in metrics_body.splitlines() if line and not line.startswith("#"))
            logger.debug("Pulsar Proxy /metrics responded with HTTP %d (%d metric samples)", status_code, metric_lines)

            if status_code != 200:
                logger.error("--> Pulsar Proxy metrics returned non-200 status: %d", status_code)
                response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={metrics_url}; metrics returned non-200 status: {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        logger.debug("--> Pulsar Proxy sanity check passed successfully (Response time: %d ms)!", response_time_ms)
        results.add_passed(FUNCTION_NAME, f"endpoint={metrics_url}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        logger.error("--> %s Pulsar Proxy failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={metrics_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        logger.error("--> %s Pulsar Proxy health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={metrics_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError) as e:
        logger.error("--> %s Pulsar Proxy health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
        results.add_failed(FUNCTION_NAME, f"endpoint={metrics_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)


def milvus_sanity_main() -> None:
    """Main function for the Milvus sanity script.

        Steps:
        1. Connect to Milvus using the MilvusClient from pymilvus
        2. Verify the connection by listing databases and describing the target database
        3. Check Milvus StreamingNode health (/healthz, /metrics)
        4. Check Milvus QueryNode health (/healthz, /metrics)
        5. Check Milvus MixCoord health (/healthz, /metrics)
        6. Check Milvus DataNode health (/healthz, /metrics)
        7. Check etcd metadata store health (/health)
        8. Check Pulsar ZooKeeper health (/commands/ruok)
        9. Check Pulsar Bookie health (/api/v1/bookie/state)
        10. Check Pulsar Broker health (/admin/v2/brokers/health)
        11. Check Pulsar Proxy health (/metrics)

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1-2: Check DB connection and basic operations
    check_db_connection()

    # Step 3: Check Milvus StreamingNode health (independent of the DB connection)
    check_streamingnode()

    # Step 4: Check Milvus QueryNode health
    check_querynode()

    # Step 5: Check Milvus MixCoord health
    check_mixcoord()

    # Step 6: Check Milvus DataNode health
    check_datanode()

    # Step 7: Check etcd metadata store health
    check_etcd()

    # Step 8: Check Pulsar ZooKeeper health
    check_pulsar_zookeeper()

    # Step 9: Check Pulsar Bookie health
    check_pulsar_bookie()

    # Step 10: Check Pulsar Broker health
    check_pulsar_broker()

    # Step 11: Check Pulsar Proxy health
    check_pulsar_proxy()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(milvus_sanity_main))
