"""Minimal TimescaleDB PostgreSQL sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection to TimescaleDB."""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os                                        # noqa: E402  # pylint: disable=wrong-import-position
import socket                                    # noqa: E402  # pylint: disable=wrong-import-position
import struct                                    # noqa: E402  # pylint: disable=wrong-import-position
import uuid                                      # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                    # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                         # noqa: E402  # pylint: disable=wrong-import-position

# psycopg2 is the standard PostgreSQL adapter for Python, compatible with TimescaleDB
import psycopg2                                      # noqa: E402  # pylint: disable=wrong-import-position
from psycopg2 import OperationalError, DatabaseError # noqa: E402  # pylint: disable=wrong-import-position
from psycopg2 import sql                             # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Placeholder value to indicate that a password was not provided in the environment variables
PASSWORD_NOT_PROVIDED_PLACEHOLDER: Final[str] = "--TimescaleDbPasswordNotProvided--"

# TimescaleDB PostgreSQL configuration - reads from environment variables with fallback defaults
TIMESCALEDB_HOST: Final[str] = os.getenv("TIMESCALEDB_HOST", "127.0.0.1")
TIMESCALEDB_PORT: Final[int] = int(os.getenv("TIMESCALEDB_PORT", "5432"))
TIMESCALEDB_DB_NAME: Final[str] = os.getenv("TIMESCALEDB_DB_NAME", os.getenv("TIMESCALEDB_DATABASE_NAME", "timescaledb"))
TIMESCALEDB_USER: Final[str] = os.getenv("TIMESCALEDB_USER", "")
TIMESCALEDB_PASSWORD: Final[str] = os.getenv("TIMESCALEDB_PASSWORD", PASSWORD_NOT_PROVIDED_PLACEHOLDER)
TIMESCALEDB_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("TIMESCALEDB_CONNECTION_TIMEOUT", "15"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "timescaledb"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, f"{TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}")
CAN_RUN_MUTATING_LIFECYCLE_CHECKS: Final[bool] = _base.can_run_mutating_lifecycle_checks()
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def check_db_tcp_reachability(test_case: str = "TC-PRIVATE-TIMESCALEDB-001") -> None:
    """Verify that the TimescaleDB endpoint is reachable via a raw TCP socket connection.

    This check requires no database credentials — it only confirms that a service
    is listening on the configured host:port and accepts TCP connections.

    Security note: Opens and immediately closes a TCP connection. No data is sent.
    """
    FUNCTION_NAME: Final[str] = "TCP Reachability"
    request_started_at: float = perf_counter()

    logger.info("===> Checking TCP reachability at %s:%d <===", TIMESCALEDB_HOST, TIMESCALEDB_PORT)

    try:
        with socket.create_connection((TIMESCALEDB_HOST, TIMESCALEDB_PORT), timeout=TIMESCALEDB_CONNECTION_TIMEOUT) as sock:
            peer: tuple = sock.getpeername()
            logger.debug("TCP connection established to %s:%d (peer: %s:%d)", TIMESCALEDB_HOST, TIMESCALEDB_PORT, peer[0], peer[1])

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.debug("--> TCP reachability check passed (Response time: %d ms)", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}; connected",
            response_time_ms,
            test_case=test_case,
        )

    except socket.timeout:
        logger.error("--> TCP connection to %s:%d timed out after %ds", TIMESCALEDB_HOST, TIMESCALEDB_PORT, TIMESCALEDB_CONNECTION_TIMEOUT)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}; connection timed out after {TIMESCALEDB_CONNECTION_TIMEOUT}s",
            response_time_ms,
            test_case=test_case,
        )

    except OSError as e:
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> TCP reachability check failed: %s", error_msg)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}; {type(e).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )


def check_db_ssl_probe(test_case: str = "TC-PRIVATE-TIMESCALEDB-002") -> None:
    """Verify that the service behind the TCP port speaks PostgreSQL protocol.

    Sends the PostgreSQL SSLRequest message (8 bytes) and reads the server's
    single-byte response: 'S' (SSL supported) or 'N' (SSL not supported).
    Either response confirms the service is a PostgreSQL-compatible server.
    No credentials are required for this handshake step.

    Security note: Only sends the standard SSLRequest startup packet. No
    authentication data is transmitted.
    """
    FUNCTION_NAME: Final[str] = "PostgreSQL SSL Probe"

    request_started_at: float = perf_counter()

    # PostgreSQL SSLRequest: 8-byte message (length=8, code=80877103)
    ssl_request: bytes = struct.pack("!II", 8, 80877103)

    logger.info("===> Sending PostgreSQL SSL probe to %s:%d <===", TIMESCALEDB_HOST, TIMESCALEDB_PORT)

    try:
        with socket.create_connection((TIMESCALEDB_HOST, TIMESCALEDB_PORT), timeout=TIMESCALEDB_CONNECTION_TIMEOUT) as sock:
            sock.sendall(ssl_request)
            response: bytes = sock.recv(1)

            if not response:
                logger.error("--> PostgreSQL SSL probe: server closed connection without response")
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}; server closed connection without response",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            reply_char: str = response.decode("ascii", errors="replace")

            if reply_char == "S":
                logger.debug("PostgreSQL server responded with 'S' (SSL supported)")
            elif reply_char == "N":
                logger.debug("PostgreSQL server responded with 'N' (SSL not supported)")
            else:
                logger.warning("Unexpected SSL probe response byte: 0x%02X ('%s')", response[0], reply_char)
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}; unexpected response byte: 0x{response[0]:02X}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.debug("--> PostgreSQL SSL probe passed! Service is a PostgreSQL-compatible server (Response time: %d ms).", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}; server responded with '{reply_char}'",
            response_time_ms,
            test_case=test_case,
        )

    except socket.timeout:
        logger.error("--> PostgreSQL SSL probe timed out after %ds", TIMESCALEDB_CONNECTION_TIMEOUT)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}; timed out after {TIMESCALEDB_CONNECTION_TIMEOUT}s",
            response_time_ms,
            test_case=test_case,
        )

    except OSError as e:
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> PostgreSQL SSL probe failed: %s", error_msg)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}; {type(e).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )


def check_db_connection(test_case: str = "TC-PRIVATE-TIMESCALEDB-003") -> None:
    """Connect to TimescaleDB and run basic queries to verify the database.

    This check requires valid credentials (TIMESCALEDB_USER / TIMESCALEDB_PASSWORD).
    If credentials are not configured, this check is skipped.

    Runs:
      - SELECT 1 (basic connectivity)
      - SELECT version() (server version)
      - current_database(), current_user info

    Security note: Connects using configured credentials. Connection is closed
    in the finally block to prevent resource leakage.
    """
    FUNCTION_NAME: Final[str] = "DB Connection"
    request_started_at: float = perf_counter()

    if not TIMESCALEDB_USER or TIMESCALEDB_PASSWORD == PASSWORD_NOT_PROVIDED_PLACEHOLDER:
        logger.info("===> Skipping DB connection check (TIMESCALEDB_USER / TIMESCALEDB_PASSWORD not set) <===")
        results.add_skipped(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}/{TIMESCALEDB_DB_NAME}; TIMESCALEDB_USER / TIMESCALEDB_PASSWORD not set",
            None,
            test_case=test_case,
        )
        return

    logger.info("===> Checking %s DB connection at %s:%d/%s <===", COMPONENT_NAME_FRIENDLY, TIMESCALEDB_HOST, TIMESCALEDB_PORT, TIMESCALEDB_DB_NAME)

    connection = None

    try:
        logger.debug("psycopg2 version: %s", psycopg2.__version__)  # type: ignore[attr-defined]

        # Connect to TimescaleDB using psycopg2
        # TimescaleDB is in-cluster; use sslmode=prefer to allow both SSL and non-SSL
        connection = psycopg2.connect(
            host=TIMESCALEDB_HOST,
            port=TIMESCALEDB_PORT,
            dbname=TIMESCALEDB_DB_NAME,
            user=TIMESCALEDB_USER,
            password=TIMESCALEDB_PASSWORD,
            connect_timeout=TIMESCALEDB_CONNECTION_TIMEOUT,
            sslmode="prefer",
        )

        logger.debug("Connected to %s at %s:%d/%s", COMPONENT_NAME_FRIENDLY, TIMESCALEDB_HOST, TIMESCALEDB_PORT, TIMESCALEDB_DB_NAME)

        # Run basic queries to verify the connection is working
        with connection.cursor() as cursor:
            # Basic connectivity check
            cursor.execute("SELECT 1;")
            select_one = cursor.fetchone()
            if select_one is None or select_one[0] != 1:
                raise ValueError("SELECT 1 returned unexpected result")
            logger.debug("SELECT 1 returned: %s", select_one[0])

            # Check server version
            cursor.execute("SELECT version();")
            version_result = cursor.fetchone()
            if version_result is None:
                raise ValueError("Failed to retrieve database version: query returned no results")
            db_version: str = version_result[0]
            logger.debug("Database server version: %s", db_version)

            # Verify current database is accessible
            cursor.execute("SELECT current_database(), current_user;")
            db_info = cursor.fetchone()
            if db_info is None:
                raise ValueError("Failed to retrieve current database info: query returned no results")
            logger.debug("Current database: %s, user: %s", db_info[0], db_info[1])

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s DB connection check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}/{TIMESCALEDB_DB_NAME}; current_database={db_info[0]}, current_user={db_info[1]}",
            response_time_ms,
            test_case=test_case,
        )

    except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as e:
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> %s DB connection check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, error_msg)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}/{TIMESCALEDB_DB_NAME}; {type(e).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )

    finally:
        if connection is not None:
            logger.debug("%s connection cleanup.", COMPONENT_NAME_FRIENDLY)
            connection.close()
            logger.debug("%s database connection closed.", COMPONENT_NAME_FRIENDLY)


def check_db_write_read_cleanup(test_case: str = "TC-PRIVATE-TIMESCALEDB-004") -> None:
    """Run reversible write/read/cleanup checks against TimescaleDB.

    Flow:
      1. Create temporary schema and table
      2. Insert one row
      3. Read it back and verify
      4. Drop schema cascade (cleanup)
    """
    FUNCTION_NAME: Final[str] = "Schema/Table Lifecycle Check"
    request_started_at: float = perf_counter()

    if not TIMESCALEDB_USER or TIMESCALEDB_PASSWORD == PASSWORD_NOT_PROVIDED_PLACEHOLDER:
        logger.info("===> Skipping DB mutation check (TIMESCALEDB_USER / TIMESCALEDB_PASSWORD not set) <===")
        results.add_skipped(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}/{TIMESCALEDB_DB_NAME}; TIMESCALEDB_USER / TIMESCALEDB_PASSWORD not set",
            None,
            test_case=test_case,
        )
        return

    test_case_token = test_case.lower().replace("-", "_")
    schema_name: str = f"riai_sanity_{COMPONENT_NAME}_{test_case_token}_{uuid.uuid4().hex[:8]}"
    table_name: Final[str] = "riai_sanity_check"
    key_value: str = f"riai:sanity:{COMPONENT_NAME}:{test_case}:{uuid.uuid4().hex}"
    payload_value: str = f"ok-{uuid.uuid4().hex[:12]}"

    connection = None
    cursor = None

    logger.info(
        "===> [%s] Running %s write/read/cleanup check at %s:%d/%s (schema=%s, table=%s, key=%s) <===",
        test_case,
        COMPONENT_NAME_FRIENDLY,
        TIMESCALEDB_HOST,
        TIMESCALEDB_PORT,
        TIMESCALEDB_DB_NAME,
        schema_name,
        table_name,
        key_value,
    )

    try:
        connection = psycopg2.connect(
            host=TIMESCALEDB_HOST,
            port=TIMESCALEDB_PORT,
            dbname=TIMESCALEDB_DB_NAME,
            user=TIMESCALEDB_USER,
            password=TIMESCALEDB_PASSWORD,
            connect_timeout=TIMESCALEDB_CONNECTION_TIMEOUT,
            sslmode="prefer",
        )

        cursor = connection.cursor()

        cursor.execute(sql.SQL("CREATE SCHEMA {};").format(sql.Identifier(schema_name)))
        cursor.execute(
            sql.SQL(
                """
                CREATE TABLE {}.{} (
                    key text PRIMARY KEY,
                    value text NOT NULL
                );
                """
            ).format(sql.Identifier(schema_name), sql.Identifier(table_name))
        )
        cursor.execute(
            sql.SQL("INSERT INTO {}.{} (key, value) VALUES (%s, %s);").format(
                sql.Identifier(schema_name),
                sql.Identifier(table_name),
            ),
            (key_value, payload_value),
        )
        cursor.execute(
            sql.SQL("SELECT value FROM {}.{} WHERE key = %s;").format(
                sql.Identifier(schema_name),
                sql.Identifier(table_name),
            ),
            (key_value,),
        )

        read_row = cursor.fetchone()
        if read_row is None or read_row[0] != payload_value:
            raise ValueError("Inserted row verification failed")

        connection.commit()

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}/{TIMESCALEDB_DB_NAME}; schema={schema_name}; row lifecycle validated",
            response_time_ms,
            test_case=test_case,
        )

    except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as e:
        if connection is not None:
            connection.rollback()
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> %s DB mutation check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, error_msg)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={TIMESCALEDB_HOST}:{TIMESCALEDB_PORT}/{TIMESCALEDB_DB_NAME}; {type(e).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )

    finally:
        # Ensure cleanup always runs for reversible test artifacts.
        if connection is not None and cursor is not None:
            try:
                cursor.execute(sql.SQL("DROP SCHEMA IF EXISTS {} CASCADE;").format(sql.Identifier(schema_name)))
                connection.commit()
                logger.debug("Cleanup succeeded: dropped schema '%s'", schema_name)
            except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as cleanup_err:
                connection.rollback()
                logger.warning("Cleanup warning: failed to drop schema '%s': %s", schema_name, mask_sensitive_data(str(cleanup_err)))

        if cursor is not None:
            cursor.close()
        if connection is not None:
            connection.close()


def timescaledb_sanity_main() -> None:
    """Main function for the TimescaleDB sanity script.

        Steps:
        1. TCP socket reachability check (no credentials required)
        2. PostgreSQL SSL protocol probe (no credentials required)
        3. Full DB connection and query check (requires TIMESCALEDB_USER + TIMESCALEDB_PASSWORD)
        4. Reversible schema/table write-read-cleanup check (non-production only)

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: TCP reachability (credential-free)
    check_db_tcp_reachability()

    # Step 2: PostgreSQL SSL probe (credential-free)
    check_db_ssl_probe()

    # Step 3: Full DB connection (skipped if no credentials)
    check_db_connection()

    # Step 4: Reversible DB mutation check (requires global enable + non-production)
    if CAN_RUN_MUTATING_LIFECYCLE_CHECKS:
        check_db_write_read_cleanup()
    else:
        results.add_skipped(
            "Schema/Table Lifecycle Check",
            _base.mutating_lifecycle_skip_reason(),
            None,
            test_case="TC-PRIVATE-TIMESCALEDB-004",
        )

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(timescaledb_sanity_main))
