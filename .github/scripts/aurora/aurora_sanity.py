"""Minimal Aurora PostgreSQL sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection to the Aurora db."""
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

# psycopg2 is the standard PostgreSQL adapter for Python, compatible with AWS Aurora PostgreSQL
import psycopg2                                      # noqa: E402  # pylint: disable=wrong-import-position
from psycopg2 import OperationalError, DatabaseError # noqa: E402  # pylint: disable=wrong-import-position
from psycopg2 import sql                             # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Placeholder value to indicate that a password was not provided in the environment variables
PASSWORD_NOT_PROVIDED_PLACEHOLDER: Final[str] = "--AuroraDbPasswordNotProvided--"

# Aurora PostgreSQL configuration - reads from environment variables with fallback defaults
AURORA_HOST: Final[str] = os.getenv("AURORA_HOST", os.getenv("AURORA_ENDPOINT", "127.0.0.1"))
AURORA_PORT: Final[int] = int(os.getenv("AURORA_PORT", "5432"))
AURORA_DB_NAME: Final[str] = os.getenv("AURORA_DB_NAME", os.getenv("AURORA_DATABASE_NAME", "postgres"))
AURORA_DB_NAME_LITELLM: Final[str] = os.getenv("AURORA_DB_NAME_LITELLM", "litellm")
AURORA_CHECK_LITELLM_DB: Final[bool] = os.getenv("AURORA_CHECK_LITELLM_DB", "false").strip().lower() == "true"
AURORA_USER: Final[str] = os.getenv("AURORA_USER", "")
AURORA_PASSWORD: Final[str] = os.getenv("AURORA_PASSWORD", PASSWORD_NOT_PROVIDED_PLACEHOLDER)
AURORA_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("AURORA_CONNECTION_TIMEOUT", "15"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "aurora"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, f"{AURORA_HOST}:{AURORA_PORT}")
CAN_RUN_MUTATING_LIFECYCLE_CHECKS: Final[bool] = _base.can_run_mutating_lifecycle_checks()
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def check_db_tcp_reachability(test_case: str = "TC-PRIVATE-AURORA-001") -> None:
    """Verify that the Aurora endpoint is reachable via a raw TCP socket connection.

    This check requires no database credentials — it only confirms that a service
    is listening on the configured host:port and accepts TCP connections.

    Security note: Opens and immediately closes a TCP connection. No data is sent.
    """
    FUNCTION_NAME: Final[str] = "TCP Reachability"
    request_started_at: float = perf_counter()

    logger.info("===> Checking TCP reachability at %s:%d <===", AURORA_HOST, AURORA_PORT)

    try:
        with socket.create_connection((AURORA_HOST, AURORA_PORT), timeout=AURORA_CONNECTION_TIMEOUT) as sock:
            peer: tuple = sock.getpeername()
            logger.debug("TCP connection established to %s:%d (peer: %s:%d)", AURORA_HOST, AURORA_PORT, peer[0], peer[1])

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.debug("--> TCP reachability check passed (Response time: %d ms)", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}; connected",
            response_time_ms,
            test_case=test_case,
        )

    except socket.timeout:
        logger.error("--> TCP connection to %s:%d timed out after %ds", AURORA_HOST, AURORA_PORT, AURORA_CONNECTION_TIMEOUT)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}; connection timed out after {AURORA_CONNECTION_TIMEOUT}s",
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
            f"endpoint={AURORA_HOST}:{AURORA_PORT}; {type(e).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )


def check_db_ssl_probe(test_case: str = "TC-PRIVATE-AURORA-002") -> None:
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

    logger.info("===> Sending PostgreSQL SSL probe to %s:%d <===", AURORA_HOST, AURORA_PORT)

    try:
        with socket.create_connection((AURORA_HOST, AURORA_PORT), timeout=AURORA_CONNECTION_TIMEOUT) as sock:
            sock.sendall(ssl_request)
            response: bytes = sock.recv(1)

            if not response:
                logger.error("--> PostgreSQL SSL probe: server closed connection without response")
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={AURORA_HOST}:{AURORA_PORT}; server closed connection without response",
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
                    f"endpoint={AURORA_HOST}:{AURORA_PORT}; unexpected response byte: 0x{response[0]:02X}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.debug("--> PostgreSQL SSL probe passed! Service is a PostgreSQL-compatible server (Response time: %d ms).", response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}; server responded with '{reply_char}'",
            response_time_ms,
            test_case=test_case,
        )

    except socket.timeout:
        logger.error("--> PostgreSQL SSL probe timed out after %ds", AURORA_CONNECTION_TIMEOUT)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            FUNCTION_NAME,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}; timed out after {AURORA_CONNECTION_TIMEOUT}s",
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
            f"endpoint={AURORA_HOST}:{AURORA_PORT}; {type(e).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )


def check_db_connection(db_name: str = AURORA_DB_NAME, test_case: str = "TC-PRIVATE-AURORA-003") -> None:
    """Connect to Aurora PostgreSQL and run basic queries to verify the database.

    This check requires valid credentials (AURORA_USER / AURORA_PASSWORD).
    If credentials are not configured, this check is skipped.

    Security note: Connects using configured credentials. Connection is closed
    in the finally block to prevent resource leakage.
    """
    FUNCTION_NAME: Final[str] = f"DB Connection '{db_name}'"
    request_started_at: float = perf_counter()

    if not AURORA_USER or AURORA_PASSWORD == PASSWORD_NOT_PROVIDED_PLACEHOLDER:
        logger.info("===> Skipping DB connection check (AURORA_USER / AURORA_PASSWORD not set) <===")
        results.add_skipped(
            FUNCTION_NAME,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; AURORA_USER / AURORA_PASSWORD not set",
            None,
            test_case=test_case,
        )
        return

    logger.info("===> Checking %s DB connection at %s:%d/%s <===", COMPONENT_NAME_FRIENDLY, AURORA_HOST, AURORA_PORT, db_name)

    connection = None

    try:
        logger.debug("psycopg2 version: %s", psycopg2.__version__)  # type: ignore[attr-defined]

        # Generated by GitHub Copilot
        # Connect to Aurora PostgreSQL using psycopg2
        connection = psycopg2.connect(
            host=AURORA_HOST,
            port=AURORA_PORT,
            dbname=db_name,
            user=AURORA_USER,
            password=AURORA_PASSWORD,
            connect_timeout=AURORA_CONNECTION_TIMEOUT,
            sslmode="require",
        )

        logger.debug("Connected to %s at %s:%d/%s", COMPONENT_NAME_FRIENDLY, AURORA_HOST, AURORA_PORT, db_name)

        # Run a simple query to verify the connection is working
        with connection.cursor() as cursor:
            # Check server version
            cursor.execute("SELECT version();")
            version_result = cursor.fetchone()
            if version_result is None:
                raise ValueError("Failed to retrieve database version: query returned no results")
            db_version: str = version_result[0]
            logger.debug("Database server version: %s", db_version)

            # List all databases as a basic sanity check
            cursor.execute("SELECT datname FROM pg_database WHERE datistemplate = false ORDER BY datname;")
            databases: list[str] = [row[0] for row in cursor.fetchall()]
            logger.debug("Available databases: %s", databases)

            # Verify current database is accessible
            cursor.execute("SELECT current_database(), current_user, inet_server_addr(), inet_server_port();")
            db_info = cursor.fetchone()
            if db_info is None:
                raise ValueError("Failed to retrieve current database info: query returned no results")
            if str(db_info[0]) != db_name:
                raise ValueError(f"Connected to unexpected database '{db_info[0]}' (expected '{db_name}')")
            logger.debug("Current database: %s, user: %s, server: %s:%s", db_info[0], db_info[1], db_info[2], db_info[3])

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s DB connection check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(
            FUNCTION_NAME,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; current_database={db_info[0]}, current_user={db_info[1]}",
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
            f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; {type(e).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )

    finally:
        if connection is not None:
            logger.debug("%s connection cleanup.", COMPONENT_NAME_FRIENDLY)
            connection.close()
            logger.debug("%s database connection closed.", COMPONENT_NAME_FRIENDLY)


def check_select_privileges(db_name: str = AURORA_DB_NAME, test_case: str = "TC-PRIVATE-AURORA-005") -> None:
    """Run read-only privilege introspection queries and report detailed results.

    This block does not modify schema or data. It executes four SELECT statements
    that reveal whether the current user can create database/schema objects.
    Each sub-query is reported as an individual sub-test, plus one overall result.

    Args:
        db_name: Database to connect to for privilege introspection.
        test_case: Parent test-case identifier for the overall privilege block.

    Returns:
        None.
    """
    function_name: Final[str] = f"Select Privilege Check '{db_name}'"
    request_started_at: float = perf_counter()

    if not AURORA_USER or AURORA_PASSWORD == PASSWORD_NOT_PROVIDED_PLACEHOLDER:
        logger.info("===> Skipping Select Privilege checks (AURORA_USER / AURORA_PASSWORD not set) <===")
        results.add_skipped(
            function_name,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; AURORA_USER / AURORA_PASSWORD not set",
            None,
            test_case=test_case,
        )
        return

    logger.info("===> Running read-only Select Privilege checks at %s:%d/%s <===", AURORA_HOST, AURORA_PORT, db_name)

    connection = None
    any_failed = False

    try:
        connection = psycopg2.connect(
            host=AURORA_HOST,
            port=AURORA_PORT,
            dbname=db_name,
            user=AURORA_USER,
            password=AURORA_PASSWORD,
            connect_timeout=AURORA_CONNECTION_TIMEOUT,
            sslmode="require",
        )

        with connection.cursor() as cursor:
            subtests = [
                (
                    "TC-PRIVATE-AURORA-005A",
                    "Select Privilege 5A Current Identity",
                    "SELECT current_user, current_database();",
                ),
                (
                    "TC-PRIVATE-AURORA-005B",
                    "Select Privilege 5B Database CREATE",
                    "SELECT has_database_privilege(current_user, current_database(), 'CREATE');",
                ),
                (
                    "TC-PRIVATE-AURORA-005C",
                    "Select Privilege 5C Public Schema USAGE,CREATE",
                    "SELECT has_schema_privilege(current_user, 'public', 'USAGE,CREATE');",
                ),
                (
                    "TC-PRIVATE-AURORA-005D",
                    "Select Privilege 5D Public Schema USAGE",
                    "SELECT has_schema_privilege(current_user, 'public', 'USAGE');",
                ),
            ]

            for sub_test_case, sub_name, query in subtests:
                sub_started_at: float = perf_counter()
                try:
                    cursor.execute(query)
                    row = cursor.fetchone()
                    if row is None:
                        raise ValueError("Query returned no rows")

                    response_time_ms: int = int((perf_counter() - sub_started_at) * 1000)
                    details = f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; query_result={row}"
                    logger.info("--> [%s] %s result: %s", sub_test_case, sub_name, row)
                    results.add_passed(sub_name, details, response_time_ms, test_case=sub_test_case)
                except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as sub_err:
                    any_failed = True
                    error_msg = mask_sensitive_data(str(sub_err))
                    response_time_ms = int((perf_counter() - sub_started_at) * 1000)
                    logger.error("--> [%s] %s failed: %s", sub_test_case, sub_name, error_msg)
                    logger.debug("Traceback details:", exc_info=True)
                    results.add_failed(
                        sub_name,
                        f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; {type(sub_err).__name__}: {error_msg}",
                        response_time_ms,
                        test_case=sub_test_case,
                    )

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if any_failed:
            results.add_failed(
                function_name,
                "One or more select privilege sub-tests failed (see TC-PRIVATE-AURORA-005A..005D)",
                response_time_ms,
                test_case=test_case,
            )
        else:
            results.add_passed(
                function_name,
                f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; subtests_completed={len(subtests)}",
                response_time_ms,
                test_case=test_case,
            )

    except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as e:
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> %s failed with %s: %s", function_name, type(e).__name__, error_msg)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; {type(e).__name__}: {error_msg}",
            response_time_ms,
            test_case=test_case,
        )

    finally:
        if connection is not None:
            connection.close()


def check_schema_table_data_workflow(db_name: str = AURORA_DB_NAME, test_case: str = "TC-PRIVATE-AURORA-006") -> None:
    """Run reversible database/schema/table/data lifecycle checks with cleanup.

    Flow:
      - 6A: Create a temporary database
      - 6B: Create a temporary schema in that database
      - 6C: Create a table in that schema
      - 6D: Insert and verify rows
      - 6E: Cleanup by dropping the temporary database

    Args:
        db_name: Base database used to run CREATE/DROP DATABASE commands.
        test_case: Parent test-case identifier for the overall workflow summary.

    Returns:
        None.
    """
    function_name: Final[str] = f"Schema/DB/Table/Data Lifecycle Check '{db_name}' - overall"
    request_started_at: float = perf_counter()

    if not AURORA_USER or AURORA_PASSWORD == PASSWORD_NOT_PROVIDED_PLACEHOLDER:
        logger.info("===> Skipping schema/db/table/data workflow (AURORA_USER / AURORA_PASSWORD not set) <===")
        results.add_skipped(
            function_name,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; AURORA_USER / AURORA_PASSWORD not set",
            None,
            test_case=test_case,
        )
        return

    subtests = [
        "TC-PRIVATE-AURORA-006A",
        "TC-PRIVATE-AURORA-006B",
        "TC-PRIVATE-AURORA-006C",
        "TC-PRIVATE-AURORA-006D",
        "TC-PRIVATE-AURORA-006E",
    ]

    test_case_token = test_case.lower().replace("-", "_")
    temp_db_name: str = f"riai_sanity_aurora_{test_case_token}_{uuid.uuid4().hex[:8]}"
    schema_name: Final[str] = "riai_sanity_schema"
    table_name: Final[str] = "riai_sanity_check"
    rows_to_insert: list[tuple[int, str]] = [(1, "alpha"), (2, "beta"), (3, "gamma")]

    logger.info(
        "===> [%s] Running schema/db/table/data lifecycle workflow at %s:%d/%s (temp_db=%s) <===",
        test_case,
        AURORA_HOST,
        AURORA_PORT,
        db_name,
        temp_db_name,
    )

    admin_connection = None
    temp_db_connection = None
    any_failed = False
    temp_db_created = False

    def _pass_subtest(name: str, details: str, started_at: float, sub_test_case: str) -> None:
        response_time_ms: int = int((perf_counter() - started_at) * 1000)
        results.add_passed(name, details, response_time_ms, test_case=sub_test_case)

    def _fail_subtest(name: str, details: str, started_at: float, sub_test_case: str) -> None:
        nonlocal any_failed
        any_failed = True
        response_time_ms: int = int((perf_counter() - started_at) * 1000)
        results.add_failed(name, details, response_time_ms, test_case=sub_test_case)

    try:
        admin_connection = psycopg2.connect(
            host=AURORA_HOST,
            port=AURORA_PORT,
            dbname=db_name,
            user=AURORA_USER,
            password=AURORA_PASSWORD,
            connect_timeout=AURORA_CONNECTION_TIMEOUT,
            sslmode="require",
        )
        admin_connection.autocommit = True

        # 6A: Create temporary database
        started_6a: float = perf_counter()
        try:
            with admin_connection.cursor() as admin_cursor:
                admin_cursor.execute(sql.SQL("CREATE DATABASE {};").format(sql.Identifier(temp_db_name)))
            temp_db_created = True
            _pass_subtest(
                "Lifecycle 6A Create Database",
                f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; created_db={temp_db_name}",
                started_6a,
                "TC-PRIVATE-AURORA-006A",
            )
        except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as err:
            error_msg = mask_sensitive_data(str(err))
            logger.debug("Traceback details:", exc_info=True)
            _fail_subtest(
                "Lifecycle 6A Create Database",
                f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; {type(err).__name__}: {error_msg}",
                started_6a,
                "TC-PRIVATE-AURORA-006A",
            )

        # 6B-6D require the temporary database.
        if temp_db_created:
            temp_db_connection = psycopg2.connect(
                host=AURORA_HOST,
                port=AURORA_PORT,
                dbname=temp_db_name,
                user=AURORA_USER,
                password=AURORA_PASSWORD,
                connect_timeout=AURORA_CONNECTION_TIMEOUT,
                sslmode="require",
            )

            with temp_db_connection.cursor() as cursor:
                # 6B: Create schema
                started_6b: float = perf_counter()
                try:
                    cursor.execute(sql.SQL("CREATE SCHEMA {};").format(sql.Identifier(schema_name)))
                    temp_db_connection.commit()
                    _pass_subtest(
                        "Lifecycle 6B Create Schema",
                        f"endpoint={AURORA_HOST}:{AURORA_PORT}/{temp_db_name}; schema={schema_name}",
                        started_6b,
                        "TC-PRIVATE-AURORA-006B",
                    )
                except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as err:
                    temp_db_connection.rollback()
                    error_msg = mask_sensitive_data(str(err))
                    logger.debug("Traceback details:", exc_info=True)
                    _fail_subtest(
                        "Lifecycle 6B Create Schema",
                        f"endpoint={AURORA_HOST}:{AURORA_PORT}/{temp_db_name}; {type(err).__name__}: {error_msg}",
                        started_6b,
                        "TC-PRIVATE-AURORA-006B",
                    )

                # 6C: Create table
                started_6c: float = perf_counter()
                try:
                    cursor.execute(
                        sql.SQL(
                            """
                            CREATE TABLE {}.{} (
                                id integer PRIMARY KEY,
                                value text NOT NULL
                            );
                            """
                        ).format(sql.Identifier(schema_name), sql.Identifier(table_name))
                    )
                    temp_db_connection.commit()
                    _pass_subtest(
                        "Lifecycle 6C Create Table",
                        f"endpoint={AURORA_HOST}:{AURORA_PORT}/{temp_db_name}; schema={schema_name}; table={table_name}",
                        started_6c,
                        "TC-PRIVATE-AURORA-006C",
                    )
                except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as err:
                    temp_db_connection.rollback()
                    error_msg = mask_sensitive_data(str(err))
                    logger.debug("Traceback details:", exc_info=True)
                    _fail_subtest(
                        "Lifecycle 6C Create Table",
                        f"endpoint={AURORA_HOST}:{AURORA_PORT}/{temp_db_name}; {type(err).__name__}: {error_msg}",
                        started_6c,
                        "TC-PRIVATE-AURORA-006C",
                    )

                # 6D: Insert and verify rows
                started_6d: float = perf_counter()
                try:
                    insert_stmt = sql.SQL("INSERT INTO {}.{} (id, value) VALUES (%s, %s);").format(
                        sql.Identifier(schema_name),
                        sql.Identifier(table_name),
                    )
                    for row in rows_to_insert:
                        cursor.execute(insert_stmt, row)

                    cursor.execute(
                        sql.SQL("SELECT id, value FROM {}.{} ORDER BY id;").format(
                            sql.Identifier(schema_name),
                            sql.Identifier(table_name),
                        )
                    )
                    fetched_rows = cursor.fetchall()
                    if fetched_rows != rows_to_insert:
                        raise ValueError(f"Row verification mismatch: expected={rows_to_insert}, got={fetched_rows}")
                    temp_db_connection.commit()
                    _pass_subtest(
                        "Lifecycle 6D Insert and Verify Data",
                        f"endpoint={AURORA_HOST}:{AURORA_PORT}/{temp_db_name}; rows_verified={len(fetched_rows)}",
                        started_6d,
                        "TC-PRIVATE-AURORA-006D",
                    )
                except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as err:
                    temp_db_connection.rollback()
                    error_msg = mask_sensitive_data(str(err))
                    logger.debug("Traceback details:", exc_info=True)
                    _fail_subtest(
                        "Lifecycle 6D Insert and Verify Data",
                        f"endpoint={AURORA_HOST}:{AURORA_PORT}/{temp_db_name}; {type(err).__name__}: {error_msg}",
                        started_6d,
                        "TC-PRIVATE-AURORA-006D",
                    )
        else:
            for skipped_tc, skipped_name in [
                ("TC-PRIVATE-AURORA-006B", "Lifecycle 6B Create Schema"),
                ("TC-PRIVATE-AURORA-006C", "Lifecycle 6C Create Table"),
                ("TC-PRIVATE-AURORA-006D", "Lifecycle 6D Insert and Verify Data"),
            ]:
                results.add_skipped(
                    skipped_name,
                    "Skipped because prerequisite step 'Lifecycle 6A Create Database' failed",
                    None,
                    test_case=skipped_tc,
                )

    except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as e:
        any_failed = True
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> %s failed with %s: %s", function_name, type(e).__name__, error_msg)
        logger.debug("Traceback details:", exc_info=True)

    finally:
        # 6E: Cleanup temporary database (always attempt)
        started_6e: float = perf_counter()
        try:
            if temp_db_connection is not None:
                temp_db_connection.close()

            if admin_connection is not None and temp_db_created:
                with admin_connection.cursor() as admin_cursor:
                    admin_cursor.execute(sql.SQL("DROP DATABASE IF EXISTS {};").format(sql.Identifier(temp_db_name)))
                    admin_cursor.execute("SELECT COUNT(*) FROM pg_database WHERE datname = %s;", (temp_db_name,))
                    db_count = admin_cursor.fetchone()
                    if db_count is None or int(db_count[0]) != 0:
                        raise ValueError(f"Database '{temp_db_name}' still exists after cleanup")

                _pass_subtest(
                    "Lifecycle 6E Cleanup",
                    f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; dropped_db={temp_db_name}",
                    started_6e,
                    "TC-PRIVATE-AURORA-006E",
                )
            else:
                results.add_skipped(
                    "Lifecycle 6E Cleanup",
                    "Temporary database was not created; cleanup not required",
                    None,
                    test_case="TC-PRIVATE-AURORA-006E",
                )
        except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as cleanup_err:
            error_msg = mask_sensitive_data(str(cleanup_err))
            logger.debug("Traceback details:", exc_info=True)
            _fail_subtest(
                "Lifecycle 6E Cleanup",
                f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; {type(cleanup_err).__name__}: {error_msg}",
                started_6e,
                "TC-PRIVATE-AURORA-006E",
            )
        finally:
            if admin_connection is not None:
                admin_connection.close()

    response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
    if any_failed:
        results.add_failed(
            function_name,
            "One or more schema/db/table/data sub-tests failed (see TC-PRIVATE-AURORA-006A..006E)",
            response_time_ms,
            test_case=test_case,
        )
    else:
        results.add_passed(
            function_name,
            f"endpoint={AURORA_HOST}:{AURORA_PORT}/{db_name}; subtests_completed={len(subtests)}",
            response_time_ms,
            test_case=test_case,
        )


def aurora_sanity_main() -> None:
    """Main function for the Aurora PostgreSQL sanity script.

        Steps:
        1. TCP socket reachability check (no credentials required)
        2. PostgreSQL SSL protocol probe (no credentials required)
        3. Full DB connection and query check for AURORA_DB_NAME (requires credentials)
        4. Full DB connection and query check for AURORA_DB_NAME_LITELLM (requires credentials, only when AURORA_CHECK_LITELLM_DB=true)
        5. Read-only privilege introspection block (4 sub-tests + overall summary)
        6. Reversible schema/table/data lifecycle block (non-production only)

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: TCP reachability (credential-free)
    check_db_tcp_reachability()

    # Step 2: PostgreSQL SSL probe (credential-free)
    check_db_ssl_probe()

    # Step 3: Full DB connection for default Aurora DB (skipped if no credentials)
    check_db_connection(db_name=AURORA_DB_NAME, test_case="TC-PRIVATE-AURORA-003")

    # Step 4: Full DB connection for LiteLLM Aurora DB (only when enabled)
    if AURORA_CHECK_LITELLM_DB:
        check_db_connection(db_name=AURORA_DB_NAME_LITELLM, test_case="TC-PRIVATE-AURORA-004")
    else:
        function_name: Final[str] = f"DB Connection '{AURORA_DB_NAME_LITELLM}'"
        logger.info("===> Skipping LiteLLM DB connection check (AURORA_CHECK_LITELLM_DB=false) <===")
        results.add_skipped(
            function_name,
            (
                f"endpoint={AURORA_HOST}:{AURORA_PORT}/{AURORA_DB_NAME_LITELLM}; "
                "skipped because AURORA_CHECK_LITELLM_DB=false (LiteLLM component not selected)"
            ),
            None,
            test_case="TC-PRIVATE-AURORA-004",
        )

    # Step 5: Read-only privilege introspection checks for default Aurora DB
    check_select_privileges(db_name=AURORA_DB_NAME, test_case="TC-PRIVATE-AURORA-005")

    # Step 6: Reversible schema/table/data lifecycle checks (mutating; requires global enable + non-production)
    if CAN_RUN_MUTATING_LIFECYCLE_CHECKS:
        check_schema_table_data_workflow(db_name=AURORA_DB_NAME, test_case="TC-PRIVATE-AURORA-006")
    else:
        results.add_skipped(
            f"Schema/DB/Table/Data Lifecycle Check '{AURORA_DB_NAME}' - overall",
            _base.mutating_lifecycle_skip_reason(),
            None,
            test_case="TC-PRIVATE-AURORA-006",
        )

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(aurora_sanity_main))
    