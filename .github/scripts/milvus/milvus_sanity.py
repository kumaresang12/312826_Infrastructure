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
import logging                                     # noqa: E402  # pylint: disable=wrong-import-position
import os                                          # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                           # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError       # noqa: E402  # pylint: disable=wrong-import-position
from pymilvus import MilvusClient, MilvusException # noqa: E402  # pylint: disable=wrong-import-position
from pymilvus import __version__ as milvus_version # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import log_file, mask_sensitive_data  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult                 # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Context information for logging
REGION_NAME: Final[str] = os.getenv("REGION_NAME", "unknown-region")
ENVIRONMENT_NAME: Final[str] = os.getenv("ENVIRONMENT_NAME", "unknown-environment")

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


# Initialize the log file path using the component name
COMPONENT_NAME: Final[str] = "milvus"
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


def check_db_connection() -> None:
    """Check the ability to connect to the Milvus database and perform basic operations.

    This verifies that the Milvus service is reachable and responsive on the configured endpoint,
    and that we can successfully list databases and describe the target database.

    Security note: Only connects to the configured internal endpoint.
    """
    FUNCTION_NAME: Final[str] = "Milvus DB"
    client: MilvusClient | None = None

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
        logger.debug("--> %s db sanity checks passed successfully!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME)

    except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError) as e:
        logger.error("--> %s db sanity checks failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")

    finally:
        if client is not None:
            logger.debug("%s connection cleanup.", COMPONENT_NAME_FRIENDLY)
            client.close()
            logger.debug("%s client connection closed.", COMPONENT_NAME_FRIENDLY)


def check_streamingnode() -> None:
    """Check the health of the Milvus streaming node via its HTTP health endpoint.

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{MILVUS_STREAMINGNODE_ENDPOINT}/healthz"
    metrics_url: str = f"{MILVUS_STREAMINGNODE_ENDPOINT}/metrics"
    FUNCTION_NAME: Final[str] = "StreamingNode"

    logger.info("===> Checking Milvus StreamingNode health at %s <===", health_url)

    try:
        # Check /healthz endpoint
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("StreamingNode /healthz responded with HTTP %d: %s", status_code, body)

            if status_code != 200:
                logger.error("--> StreamingNode health check returned non-200 status: %d", status_code)
                results.add_failed(FUNCTION_NAME, f"health check returned non-200 status: {status_code}")
                return

        # Check /metrics endpoint (Prometheus format) to verify the node is exporting metrics
        req = Request(metrics_url, method="GET")
        with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
            metrics_status: int = response.status
            metrics_body: str = response.read().decode("utf-8")
            # Count metric lines (lines not starting with # are metric samples)
            metric_lines: int = sum(1 for line in metrics_body.splitlines() if line and not line.startswith("#"))
            logger.debug("StreamingNode /metrics responded with HTTP %d (%d metric samples)", metrics_status, metric_lines)

        logger.debug("--> StreamingNode sanity checks passed successfully!")
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s StreamingNode health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s StreamingNode health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error("--> %s StreamingNode health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def _check_healthz_metrics(service_name: str, endpoint: str) -> None:
    """Generic health check for Milvus internal services exposing /healthz and /metrics.

    Args:
        service_name: Human-readable name of the service for logging.
        endpoint: Base URL of the service (e.g. http://127.0.0.1:9091).

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{endpoint}/healthz"
    metrics_url: str = f"{endpoint}/metrics"

    logger.info("===> Checking %s health at %s <===", service_name, health_url)

    try:
        # Check /healthz endpoint
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("%s /healthz responded with HTTP %d: %s", service_name, status_code, body)

            if status_code != 200:
                logger.error("--> %s health check returned non-200 status: %d", service_name, status_code)
                results.add_failed(service_name, f"health check returned non-200 status: {status_code}")
                return

        # Check /metrics endpoint (Prometheus format)
        req = Request(metrics_url, method="GET")
        with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
            metrics_status: int = response.status
            metrics_body: str = response.read().decode("utf-8")
            metric_lines: int = sum(1 for line in metrics_body.splitlines() if line and not line.startswith("#"))
            logger.debug("%s /metrics responded with HTTP %d (%d metric samples)", service_name, metrics_status, metric_lines)

        logger.debug("--> %s sanity checks passed successfully!", service_name)
        results.add_passed(service_name)

    except HTTPError as e:
        logger.error("--> %s health check failed with HTTPError: %s", service_name, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(service_name, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s health check failed: %s", service_name, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(service_name, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error("--> %s health check failed with %s: %s", service_name, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(service_name, f"{type(e).__name__}: {e}")


def check_querynode() -> None:
    """Check the health of the Milvus query node (handles search/query execution)."""
    _check_healthz_metrics("QueryNode", MILVUS_QUERYNODE_ENDPOINT)


def check_mixcoord() -> None:
    """Check the health of the MixCoord (unified coordinator: RootCoord + DataCoord + QueryCoord + IndexCoord)."""
    _check_healthz_metrics("MixCoord", MILVUS_MIXCOORD_ENDPOINT)


def check_datanode() -> None:
    """Check the health of the Milvus data node (handles data insertion and segment storage)."""
    _check_healthz_metrics("DataNode", MILVUS_DATANODE_ENDPOINT)


def check_etcd() -> None:
    """Check the health of the etcd metadata store via its /health endpoint.

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{MILVUS_ETCD_ENDPOINT}/health"
    FUNCTION_NAME: Final[str] = "etcd"

    logger.info("===> Checking etcd health at %s <===", health_url)

    try:
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("etcd /health responded with HTTP %d: %s", status_code, body)

            if status_code != 200:
                logger.error("--> etcd health check returned non-200 status: %d", status_code)
                results.add_failed(FUNCTION_NAME, f"health check returned non-200 status: {status_code}")
                return

        logger.debug("--> etcd sanity check passed successfully!")
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s etcd health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s etcd health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error("--> %s etcd health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_pulsar_zookeeper() -> None:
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

    for url in endpoints:
        try:
            req = Request(url, method="GET")
            with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8").strip()

                if status_code == 200:
                    # Truncate body for logging if it's very long (e.g. metrics)
                    display_body: str = body[:200] + "..." if len(body) > 200 else body
                    logger.debug("ZooKeeper %s responded with HTTP %d: %s", url, status_code, display_body)
                    logger.debug("--> Pulsar ZooKeeper sanity check passed successfully!")
                    results.add_passed(FUNCTION_NAME)
                    return
    
        except URLError:
            logger.debug("ZooKeeper endpoint %s not available, trying next...", url)
            continue

        except (OSError, ValueError):
            logger.debug("ZooKeeper endpoint %s failed, trying next...", url)
            continue

    logger.error("--> ZooKeeper health check failed: no known endpoint responded on %s", MILVUS_PULSAR_ZOOKEEPER_ENDPOINT)
    logger.debug("Tried endpoints: %s", endpoints)
    results.add_failed(FUNCTION_NAME, f"no known endpoint responded on {MILVUS_PULSAR_ZOOKEEPER_ENDPOINT}")


def check_pulsar_bookie() -> None:
    """Check Pulsar BookKeeper bookie health via /api/v1/bookie/state (port 8000).

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{MILVUS_PULSAR_BOOKIE_ENDPOINT}/api/v1/bookie/state"
    FUNCTION_NAME: Final[str] = "Pulsar Bookie"

    logger.info("===> Checking Pulsar Bookie health at %s <===", health_url)

    try:
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("Pulsar Bookie /api/v1/bookie/state responded with HTTP %d: %s", status_code, body)

            if status_code != 200:
                logger.error("--> Pulsar Bookie health check returned non-200 status: %d", status_code)
                results.add_failed(FUNCTION_NAME, f"health check returned non-200 status: {status_code}")
                return

        logger.debug("--> Pulsar Bookie sanity check passed successfully!")
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s Pulsar Bookie failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s Pulsar Bookie health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error("--> %s Pulsar Bookie health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_pulsar_broker() -> None:
    """Check Pulsar Broker health via /admin/v2/brokers/health (port 8080).

    Security note: Only connects to the configured internal endpoint.
    """
    health_url: str = f"{MILVUS_PULSAR_BROKER_ENDPOINT}/admin/v2/brokers/health"
    FUNCTION_NAME: Final[str] = "Pulsar Broker"

    logger.info("===> Checking Pulsar Broker health at %s <===", health_url)

    try:
        req = Request(health_url, method="GET")
        with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("Pulsar Broker /admin/v2/brokers/health responded with HTTP %d: %s", status_code, body)

            if status_code != 200:
                logger.error("--> Pulsar Broker health check returned non-200 status: %d", status_code)
                results.add_failed(FUNCTION_NAME, f"health check returned non-200 status: {status_code}")
                return

        logger.debug("--> Pulsar Broker sanity check passed successfully!")
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s Pulsar Broker failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s Pulsar Broker health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error("--> %s Pulsar Broker health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_pulsar_proxy() -> None:
    """Check Pulsar Proxy health via /metrics (port 8080).

    Security note: Only connects to the configured internal endpoint.
    """
    metrics_url: str = f"{MILVUS_PULSAR_PROXY_ENDPOINT}/metrics"
    FUNCTION_NAME: Final[str] = "Pulsar Proxy"

    logger.info("===> Checking Pulsar Proxy health at %s <===", metrics_url)

    try:
        req = Request(metrics_url, method="GET")
        with urlopen(req, timeout=MILVUS_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            metrics_body: str = response.read().decode("utf-8")
            metric_lines: int = sum(1 for line in metrics_body.splitlines() if line and not line.startswith("#"))
            logger.debug("Pulsar Proxy /metrics responded with HTTP %d (%d metric samples)", status_code, metric_lines)

            if status_code != 200:
                logger.error("--> Pulsar Proxy metrics returned non-200 status: %d", status_code)
                results.add_failed(FUNCTION_NAME, f"metrics returned non-200 status: {status_code}")
                return

        logger.debug("--> Pulsar Proxy sanity check passed successfully!")
        results.add_passed(FUNCTION_NAME)

    except HTTPError as e:
        logger.error("--> %s Pulsar Proxy failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s Pulsar Proxy health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error("--> %s Pulsar Proxy health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def milvus_sanity_main() -> TestResult:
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
    logger.info("=" * 60)
    logger.info("Environment: %s | Region: %s", ENVIRONMENT_NAME, REGION_NAME)
    logger.info("Component: %s | Endpoint: %s", COMPONENT_NAME_FRIENDLY, MILVUS_ENDPOINT)
    logger.info("=" * 60)
    logger.info("Running sanity script for '%s' in region '%s' and environment '%s'", COMPONENT_NAME_FRIENDLY, REGION_NAME, ENVIRONMENT_NAME)
    logger.debug("Logs will be written to: %s", LOG_FILE)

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

    return results


if __name__ == "__main__":

    sanity_result: TestResult = milvus_sanity_main()
    return_code: int = sanity_result.get_return_code()

    logger.debug("%s sanity script completed with return code %d.", COMPONENT_NAME_FRIENDLY, return_code)

    sys.exit(return_code)
