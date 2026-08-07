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
import ast                                       # noqa: E402  # pylint: disable=wrong-import-position
import os                                        # noqa: E402  # pylint: disable=wrong-import-position
import re                                        # noqa: E402  # pylint: disable=wrong-import-position
import socket                                    # noqa: E402  # pylint: disable=wrong-import-position
import struct                                    # noqa: E402  # pylint: disable=wrong-import-position
import uuid                                      # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                    # noqa: E402  # pylint: disable=wrong-import-position
from typing import Any, Final                    # noqa: E402  # pylint: disable=wrong-import-position

# psycopg2 is the standard PostgreSQL adapter for Python, compatible with AWS Aurora PostgreSQL
import psycopg2                                      # noqa: E402  # pylint: disable=wrong-import-position
from psycopg2 import OperationalError, DatabaseError # noqa: E402  # pylint: disable=wrong-import-position
from psycopg2 import sql                             # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.environment_compare import (         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
    extract_tfvars_object_map,
    resolve_tfvars_files,
)

# Placeholder value to indicate that a password was not provided in the environment variables
PASSWORD_NOT_PROVIDED_PLACEHOLDER: Final[str] = "--AuroraDbPasswordNotProvided--"

# Aurora PostgreSQL configuration - reads from environment variables with fallback defaults
AURORA_HOST: Final[str] = os.getenv("AURORA_HOST", os.getenv("AURORA_ENDPOINT", "127.0.0.1"))
AURORA_PORT: Final[int] = int(os.getenv("AURORA_PORT", "5432"))
AURORA_DB_NAME: Final[str] = os.getenv("AURORA_DB_NAME", os.getenv("AURORA_DATABASE_NAME", "postgres"))
AURORA_DB_NAME_LITELLM: Final[str] = os.getenv("AURORA_DB_NAME_LITELLM", "litellm")
AURORA_CHECK_LITELLM_DB: Final[bool] = os.getenv("AURORA_CHECK_LITELLM_DB", "false").strip().lower() == "true"
AURORA_CHECK_ENTERPRISE_MEMORY_DB: Final[bool] = (
    os.getenv("AURORA_CHECK_ENTERPRISE_MEMORY_DB", "false").strip().lower() == "true"
)
AURORA_CHECK_ENTERPRISE_MEMORY_APP_CONTRACT: Final[bool] = (
    os.getenv("AURORA_CHECK_ENTERPRISE_MEMORY_APP_CONTRACT", "false")
    .strip()
    .lower() == "true"
)
AURORA_USER: Final[str] = os.getenv("AURORA_USER", "")
AURORA_PASSWORD: Final[str] = os.getenv("AURORA_PASSWORD", PASSWORD_NOT_PROVIDED_PLACEHOLDER)
AURORA_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("AURORA_CONNECTION_TIMEOUT", "15"))

REPOSITORY_ROOT: Final[Path] = Path(__file__).resolve().parents[3]
PRODUCTS_TERRAFORM_DIR: Final[Path] = REPOSITORY_ROOT / "aws" / "products"
ENTERPRISE_MEMORY_DB_INIT_TEMPLATE: Final[Path] = (
    PRODUCTS_TERRAFORM_DIR
    / "modules"
    / "enterprise-memory"
    / "enterprisememory-config"
    / "enterprisememory-db-init-script.yaml"
)
ENTERPRISE_MEMORY_APP_REPOSITORY: Final[str] = os.getenv(
    "ENTERPRISE_MEMORY_APP_REPOSITORY", ""
)
ENTERPRISE_MEMORY_COGNEE_REPOSITORY: Final[str] = os.getenv(
    "ENTERPRISE_MEMORY_COGNEE_REPOSITORY", ""
)
ENTERPRISE_MEMORY_DATABASE_CONTRACT_CHECK_NAME: Final[str] = (
    "Enterprise Memory Database Contract - overall"
)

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


def _extract_enterprise_memory_permissions(
    init_script_path: Path,
) -> tuple[tuple[str, ...], dict[str, tuple[str, ...]]]:
    """Extract non-sensitive database/schema grant expectations from the Terraform template."""
    script = init_script_path.read_text(encoding="utf-8")
    database_grant_pattern = re.compile(
        r"GRANT\s+([A-Z][A-Z,\s]*?)\s+ON\s+DATABASE\s+\$\{database_name\}"
        r"\s+TO\s+\$\{enterprisememory_db_user\}\s*;",
        re.IGNORECASE,
    )
    schema_grant_pattern = re.compile(
        r"GRANT\s+([A-Z][A-Z,\s]*?)\s+ON\s+SCHEMA\s+"
        r"([A-Za-z0-9_.${}-]+)\s+TO\s+\$\{enterprisememory_db_user\}\s*;",
        re.IGNORECASE,
    )

    database_privileges: set[str] = set()
    for match in database_grant_pattern.finditer(script):
        database_privileges.update(
            privilege.strip().upper()
            for privilege in match.group(1).split(",")
            if privilege.strip()
        )

    schema_privileges: dict[str, tuple[str, ...]] = {}
    for match in schema_grant_pattern.finditer(script):
        schema_ref = match.group(2)
        privileges = {
            privilege.strip().upper()
            for privilege in match.group(1).split(",")
            if privilege.strip()
        }
        privileges.update(schema_privileges.get(schema_ref, ()))
        schema_privileges[schema_ref] = tuple(sorted(privileges))

    schema_owner_declared = bool(re.search(
        r"(?:CREATE\s+SCHEMA\b[^;]*\bAUTHORIZATION|ALTER\s+SCHEMA\b[^;]*\bOWNER\s+TO)"
        r"\s+\$\{enterprisememory_db_user\}",
        script,
        re.IGNORECASE,
    ))

    if not database_privileges:
        raise ValueError(
            f"No Enterprise Memory database grants found in {init_script_path}"
        )
    if not schema_privileges:
        raise ValueError(
            f"No Enterprise Memory schema grants found in {init_script_path}"
        )
    if not schema_owner_declared:
        raise ValueError(
            f"No Enterprise Memory schema ownership declaration found in {init_script_path}"
        )

    return tuple(sorted(database_privileges)), schema_privileges


def load_enterprise_memory_database_contract(
    tfvars_paths: list[str | Path] | None = None,
    init_script_path: Path = ENTERPRISE_MEMORY_DB_INIT_TEMPLATE,
) -> list[dict[str, Any]]:
    """Load the effective, non-sensitive Enterprise Memory DB contract from Terraform."""
    effective_tfvars = (
        tfvars_paths
        if tfvars_paths is not None
        else resolve_tfvars_files(
            PRODUCTS_TERRAFORM_DIR,
            environment_type=_base.ENVIRONMENT_TYPE,
            environment_name=_base.ENVIRONMENT_NAME,
        )
    )
    database_definitions = extract_tfvars_object_map(
        effective_tfvars,
        "enterprisememory_databases",
        {"database_name", "db_user", "db_schema"},
    )
    if not database_definitions:
        raise ValueError(
            "Terraform variable 'enterprisememory_databases' was not found or is empty"
        )

    database_privileges, schema_privileges = (
        _extract_enterprise_memory_permissions(init_script_path)
    )
    required_fields = {"database_name", "db_user", "db_schema"}
    contracts: list[dict[str, Any]] = []

    for logical_name, definition in sorted(database_definitions.items()):
        missing_fields = sorted(required_fields - definition.keys())
        if missing_fields:
            raise ValueError(
                f"Enterprise Memory database '{logical_name}' is missing Terraform fields: "
                f"{', '.join(missing_fields)}"
            )
        contracts.append({
            "logical_name": logical_name,
            "database_name": definition["database_name"],
            "role_name": definition["db_user"],
            "schema_name": definition["db_schema"],
            "database_privileges": database_privileges,
            "schema_privileges": schema_privileges,
        })

    return contracts


def _extract_application_yaml_value(path: Path, key: str) -> str:
    """Extract one non-sensitive scalar from an application YAML manifest."""
    content = path.read_text(encoding="utf-8")
    match = re.search(
        rf"^\s*{re.escape(key)}\s*:\s*['\"]?([^'\"\s]+)['\"]?\s*$",
        content,
        re.MULTILINE,
    )
    if not match:
        raise ValueError(f"Application contract key '{key}' was not found in {path}")
    return match.group(1)


def _extract_application_dsn_database(path: Path, key: str) -> str:
    """Extract only the database name from a PostgreSQL DSN without exposing credentials."""
    content = path.read_text(encoding="utf-8")
    match = re.search(
        rf"^\s*{re.escape(key)}\s*:\s*['\"]?postgresql://[^\s'\"]+/"
        r"([A-Za-z0-9_]+)(?:\?[^\s'\"]*)?['\"]?\s*$",
        content,
        re.MULTILINE,
    )
    if not match:
        raise ValueError(
            f"Application PostgreSQL database reference '{key}' was not found in {path}"
        )
    return match.group(1)


def _extract_workflow_parameter(path: Path, key: str) -> str:
    """Extract a non-sensitive SSM parameter reference from a workflow."""
    content = path.read_text(encoding="utf-8")
    match = re.search(
        rf"^\s*{re.escape(key)}\s*=\s*([^\s]+)\s*$",
        content,
        re.MULTILINE,
    )
    if not match:
        raise ValueError(f"Workflow parameter '{key}' was not found in {path}")
    return match.group(1)


def _discover_postgres_schema_names(repository_root: Path) -> tuple[str, ...]:
    """Discover application PostgreSQL schemas without relying on one source file."""
    schema_names: set[str] = set()
    schema_key = (
        r"(?:POSTGRES_SCHEMA|DB_SCHEMA|DATABASE_SCHEMA|TABLE_SCHEMA|"
        r"table_schema|db_schema|database_schema|postgres_schema)"
    )
    yaml_pattern = re.compile(
        rf"^\s*{schema_key}\s*:\s*['\"]?([A-Za-z_][A-Za-z0-9_]*)['\"]?\s*$",
        re.MULTILINE,
    )
    dotenv_pattern = re.compile(
        rf"^\s*(?:export\s+)?{schema_key}\s*=\s*"
        r"['\"]?([A-Za-z_][A-Za-z0-9_]*)['\"]?\s*(?:#.*)?$",
        re.MULTILINE,
    )
    assignment_pattern = re.compile(
        rf"\b{schema_key}\s*=\s*['\"]([A-Za-z_][A-Za-z0-9_]*)['\"]",
    )
    environment_default_pattern = re.compile(
        r"(?:getenv|environ\.get)\(\s*['\"]"
        r"(?:POSTGRES_SCHEMA|DB_SCHEMA|DATABASE_SCHEMA|TABLE_SCHEMA)['\"]"
        r"\s*,\s*['\"]([A-Za-z_][A-Za-z0-9_]*)['\"]\s*\)",
    )

    for path in repository_root.rglob("*"):
        suffix = path.suffix.lower()
        is_dotenv = path.name.lower() == ".env" or suffix == ".env"
        if not path.is_file() or (
            suffix not in {".py", ".sql", ".yaml", ".yml"}
            and not is_dotenv
        ):
            continue
        relative_parts = {
            part.lower() for part in path.relative_to(repository_root).parts
        }
        if relative_parts & {"tests", "test", ".venv", "venv"}:
            continue
        try:
            content = path.read_text(encoding="utf-8")
        except (OSError, UnicodeError) as error:
            logger.warning(
                "Skipping unreadable PostgreSQL schema source '%s': %s",
                path,
                mask_sensitive_data(str(error)),
            )
            continue

        if suffix in {".yaml", ".yml"}:
            patterns = (yaml_pattern,)
        elif is_dotenv:
            patterns = (dotenv_pattern,)
        else:
            patterns = (assignment_pattern, environment_default_pattern)
        for pattern in patterns:
            schema_names.update(pattern.findall(content))

    # PostgreSQL resolves unqualified application tables through the default
    # search_path, whose standard application schema is public.
    return tuple(sorted(schema_names or {"public"}))


_POSTGRES_TYPE_ALIASES: Final[dict[str, str]] = {
    "bigint": "bigint",
    "biginteger": "bigint",
    "bool": "boolean",
    "boolean": "boolean",
    "bytea": "bytea",
    "charactervarying": "character varying",
    "date": "date",
    "datetime": "timestamp with time zone",
    "decimal": "numeric",
    "doubleprecision": "double precision",
    "float": "double precision",
    "int": "integer",
    "integer": "integer",
    "json": "json",
    "jsonb": "jsonb",
    "largebinary": "bytea",
    "numeric": "numeric",
    "real": "real",
    "smallint": "smallint",
    "smallinteger": "smallint",
    "smallserial": "smallint",
    "serial": "integer",
    "string": "character varying",
    "text": "text",
    "timestamp": "timestamp with time zone",
    "timestamptz": "timestamp with time zone",
    "uuid": "uuid",
    "varchar": "character varying",
    "bigserial": "bigint",
}


def _ast_string(node: ast.AST | None) -> str | None:
    """Return a static string or a safe placeholder rendering of an f-string."""
    if isinstance(node, ast.Constant) and isinstance(node.value, str):
        return node.value
    if isinstance(node, ast.JoinedStr):
        parts: list[str] = []
        for value in node.values:
            if isinstance(value, ast.Constant) and isinstance(value.value, str):
                parts.append(value.value)
            elif isinstance(value, ast.FormattedValue):
                expression = value.value
                if isinstance(expression, ast.Name):
                    parts.append("{" + expression.id + "}")
                else:
                    parts.append("{expression}")
        return "".join(parts)
    if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Add):
        left = _ast_string(node.left)
        right = _ast_string(node.right)
        if left is not None and right is not None:
            return left + right
    return None


def _ast_call_name(node: ast.AST | None) -> str:
    """Return the final name of a Python call target (for example sa.Column -> Column)."""
    while isinstance(node, ast.Attribute):
        if not isinstance(node.value, ast.Attribute):
            return node.attr
        node = node.value
    return node.id if isinstance(node, ast.Name) else ""


def _ast_keyword(call: ast.Call, name: str) -> ast.AST | None:
    return next((keyword.value for keyword in call.keywords if keyword.arg == name), None)


def _ast_bool(node: ast.AST | None, default: bool) -> bool:
    if isinstance(node, ast.Constant) and isinstance(node.value, bool):
        return node.value
    return default


def _normalize_postgres_type(type_value: str) -> str:
    """Normalize SQLAlchemy/DDL/catalog type spellings for stable comparisons."""
    normalized = re.sub(r"\s+", " ", type_value.strip().lower())
    normalized = re.sub(r"\([^)]*\)", "", normalized).strip()
    normalized = normalized.replace("without time zone", "without timezone")
    normalized = normalized.replace("with time zone", "with timezone")
    compact = re.sub(r"[^a-z]", "", normalized)
    if compact in {"timestampwithtimezone", "datetimetimezonetrue"}:
        return "timestamp with time zone"
    if compact in {"timestampwithouttimezone", "datetimetimezonefalse"}:
        return "timestamp without time zone"
    return _POSTGRES_TYPE_ALIASES.get(compact, normalized)


def _sqlalchemy_type(call: ast.Call) -> str | None:
    """Extract a PostgreSQL catalog-compatible type from a Column call."""
    if len(call.args) < 2:
        return None
    type_node = call.args[1]
    type_name = _ast_call_name(type_node.func) if isinstance(type_node, ast.Call) else _ast_call_name(type_node)
    if not type_name:
        return None
    if type_name in {"DateTime", "TIMESTAMP"} and isinstance(type_node, ast.Call):
        timezone = _ast_bool(_ast_keyword(type_node, "timezone"), False)
        return "timestamp with time zone" if timezone else "timestamp without time zone"
    return _normalize_postgres_type(type_name)


def _schema_for_source(
    source_path: Path,
    repository_root: Path,
    schema_names: tuple[str, ...],
) -> str:
    """Resolve a dynamic schema placeholder from the owning component path."""
    if len(schema_names) == 1:
        return schema_names[0]
    relative = str(source_path.relative_to(repository_root)).lower()
    for schema_name in schema_names:
        if re.search(rf"(?:^|[^a-z0-9]){re.escape(schema_name.lower())}(?:[^a-z0-9]|$)", relative):
            return schema_name
    if "cognee-enterprise-memory" in relative and "em" in schema_names:
        return "em"
    raise ValueError(
        f"Cannot resolve application schema for structure source {source_path}; "
        f"configured schemas={list(schema_names)}"
    )


def _column_contract_from_call(call: ast.Call) -> tuple[str, dict[str, Any]] | None:
    """Extract one static SQLAlchemy Column contract without importing application code."""
    if _ast_call_name(call.func) not in {"Column", "mapped_column"}:
        return None
    if not call.args:
        return None
    column_name = _ast_string(call.args[0])
    if not column_name:
        return None
    data_type = _sqlalchemy_type(call)
    primary_key = _ast_bool(_ast_keyword(call, "primary_key"), False)
    nullable = _ast_bool(_ast_keyword(call, "nullable"), not primary_key)
    autoincrement = _ast_bool(_ast_keyword(call, "autoincrement"), False)
    return column_name, {
        "data_type": data_type,
        "nullable": nullable,
        "default_present": (
            _ast_keyword(call, "server_default") is not None or autoincrement
        ),
        "primary_key": primary_key,
        "unique": _ast_bool(_ast_keyword(call, "unique"), False),
    }


def _empty_table_contract(schema_name: str, table_name: str) -> dict[str, Any]:
    return {
        "schema_name": schema_name,
        "table_name": table_name,
        "columns": {},
        "primary_key": (),
        "unique_constraints": (),
        "foreign_keys": (),
        "check_constraints": (),
        "indexes": (),
    }


def _extract_sqlalchemy_metadata_contract(
    source_path: Path,
    repository_root: Path,
    schema_names: tuple[str, ...],
) -> list[dict[str, Any]]:
    """Parse SQLAlchemy Table declarations as the final application schema contract."""
    tree = ast.parse(source_path.read_text(encoding="utf-8"), filename=str(source_path))
    default_schema = _schema_for_source(source_path, repository_root, schema_names)
    tables: list[dict[str, Any]] = []

    for node in ast.walk(tree):
        if not isinstance(node, ast.Call) or _ast_call_name(node.func) != "Table":
            continue
        if not node.args or not (table_name := _ast_string(node.args[0])):
            continue
        configured_schema = _ast_string(_ast_keyword(node, "schema"))
        schema_name = (
            configured_schema
            if configured_schema in schema_names
            else default_schema
        )
        table = _empty_table_contract(schema_name, table_name)
        primary_key: list[str] = []
        unique_constraints: list[dict[str, Any]] = []
        foreign_keys: list[dict[str, Any]] = []
        check_constraints: list[dict[str, Any]] = []
        indexes: list[dict[str, Any]] = []

        for argument in node.args[2:]:
            if not isinstance(argument, ast.Call):
                continue
            call_name = _ast_call_name(argument.func)
            if call_name == "Column":
                extracted = _column_contract_from_call(argument)
                if extracted:
                    column_name, column = extracted
                    table["columns"][column_name] = column
                    if column["primary_key"]:
                        primary_key.append(column_name)
                    if column["unique"]:
                        unique_constraints.append({"name": None, "columns": (column_name,)})
                    for column_argument in argument.args[2:]:
                        if (
                            isinstance(column_argument, ast.Call)
                            and _ast_call_name(column_argument.func) == "ForeignKey"
                            and column_argument.args
                            and (reference := _ast_string(column_argument.args[0]))
                        ):
                            foreign_keys.append({
                                "name": _ast_string(
                                    _ast_keyword(column_argument, "name")
                                ),
                                "columns": (column_name,),
                                "references": (
                                    reference.replace("{schema}", schema_name),
                                ),
                            })
            elif call_name == "PrimaryKeyConstraint":
                primary_key.extend(filter(None, (_ast_string(value) for value in argument.args)))
            elif call_name == "UniqueConstraint":
                unique_constraints.append({
                    "name": _ast_string(_ast_keyword(argument, "name")),
                    "columns": tuple(filter(None, (_ast_string(value) for value in argument.args))),
                })
            elif call_name == "ForeignKeyConstraint" and len(argument.args) >= 2:
                local_columns = tuple(
                    value for value in (
                        _ast_string(item)
                        for item in (
                            argument.args[0].elts
                            if isinstance(argument.args[0], (ast.List, ast.Tuple))
                            else []
                        )
                    ) if value
                )
                references = tuple(
                    value.replace("{schema}", schema_name) for value in (
                        _ast_string(item)
                        for item in (
                            argument.args[1].elts
                            if isinstance(argument.args[1], (ast.List, ast.Tuple))
                            else []
                        )
                    ) if value
                )
                foreign_keys.append({
                    "name": _ast_string(_ast_keyword(argument, "name")),
                    "columns": local_columns,
                    "references": references,
                })
            elif call_name == "CheckConstraint":
                check_constraints.append({
                    "name": _ast_string(_ast_keyword(argument, "name")),
                    "expression": (
                        _ast_string(argument.args[0]) if argument.args else None
                    ),
                })
            elif call_name == "Index" and argument.args:
                expressions = []
                for value in argument.args[1:]:
                    expression = _ast_string(value)
                    if (
                        expression is None
                        and isinstance(value, ast.Call)
                        and value.args
                    ):
                        expression = _ast_string(value.args[0])
                    if expression:
                        expressions.append(expression)
                indexes.append({
                    "name": _ast_string(argument.args[0]),
                    "unique": _ast_bool(_ast_keyword(argument, "unique"), False),
                    "expressions": tuple(expressions),
                })

        table["primary_key"] = tuple(dict.fromkeys(primary_key))
        table["unique_constraints"] = tuple(unique_constraints)
        table["foreign_keys"] = tuple(foreign_keys)
        table["check_constraints"] = tuple(check_constraints)
        table["indexes"] = tuple(index for index in indexes if index["name"])
        tables.append(table)

    return tables


def _balanced_parenthesized_body(text: str, opening_index: int) -> tuple[str, int]:
    """Return one SQL parenthesized body while respecting strings and nesting."""
    depth = 0
    quote: str | None = None
    index = opening_index
    while index < len(text):
        character = text[index]
        if quote:
            if character == quote and (index == 0 or text[index - 1] != "\\"):
                quote = None
        elif character in {"'", '"'}:
            quote = character
        elif character == "(":
            depth += 1
        elif character == ")":
            depth -= 1
            if depth == 0:
                return text[opening_index + 1:index], index + 1
        index += 1
    raise ValueError("Unbalanced CREATE TABLE statement in application schema source")


def _split_sql_items(body: str) -> list[str]:
    """Split a CREATE TABLE body on top-level commas."""
    items: list[str] = []
    start = 0
    depth = 0
    quote: str | None = None
    for index, character in enumerate(body):
        if quote:
            if character == quote and (index == 0 or body[index - 1] != "\\"):
                quote = None
        elif character in {"'", '"'}:
            quote = character
        elif character == "(":
            depth += 1
        elif character == ")":
            depth -= 1
        elif character == "," and depth == 0:
            items.append(body[start:index].strip())
            start = index + 1
    if body[start:].strip():
        items.append(body[start:].strip())
    return items


def _sql_source_strings(source_path: Path) -> list[str]:
    """Return static SQL-bearing strings from Python or SQL source files."""
    content = source_path.read_text(encoding="utf-8")
    if not re.search(
        r"\b(?:(?:CREATE|ALTER)\s+TABLE|CREATE\s+(?:UNIQUE\s+)?INDEX)\b",
        content,
        re.IGNORECASE,
    ):
        return []
    if source_path.suffix.lower() == ".sql":
        return [content]
    tree = ast.parse(content, filename=str(source_path))
    values: list[str] = []
    for node in ast.walk(tree):
        value = _ast_string(node)
        if value and re.search(
            r"\b(?:(?:CREATE|ALTER)\s+TABLE|CREATE\s+(?:UNIQUE\s+)?INDEX)\b",
            value,
            re.IGNORECASE,
        ):
            values.append(value)
    return values


def _sql_identifier(value: str) -> str:
    return value.strip().strip('"').strip("'")


def _parse_sql_column(item: str) -> tuple[str, dict[str, Any]] | None:
    normalized_item = re.sub(r"\s+", " ", item.strip())
    if re.match(r"^(?:CONSTRAINT|PRIMARY\s+KEY|FOREIGN\s+KEY|UNIQUE|CHECK)\b", normalized_item, re.IGNORECASE):
        return None
    match = re.match(r'^"?([A-Za-z_][A-Za-z0-9_]*)"?\s+(.+)$', normalized_item, re.DOTALL)
    if not match:
        return None
    column_name, remainder = match.groups()
    type_match = re.match(
        r"(.+?)(?=\s+(?:NOT\s+NULL|NULL|DEFAULT|PRIMARY\s+KEY|REFERENCES|UNIQUE|CHECK)\b|$)",
        remainder,
        re.IGNORECASE,
    )
    if not type_match:
        return None
    upper = remainder.upper()
    primary_key = "PRIMARY KEY" in upper
    return column_name, {
        "data_type": _normalize_postgres_type(type_match.group(1)),
        "nullable": not ("NOT NULL" in upper or primary_key),
        "default_present": "DEFAULT" in upper,
        "primary_key": primary_key,
        "unique": "UNIQUE" in upper,
    }


def _parse_required_column_value(value: ast.AST) -> dict[str, Any]:
    """Parse an application required-columns value, retaining only declared properties."""
    type_value = _ast_string(value)
    nullable: bool | None = None
    default_present: bool | None = None
    if isinstance(value, ast.Dict):
        attributes = {
            key: item
            for key_node, item in zip(value.keys, value.values)
            if (key := _ast_string(key_node))
        }
        type_value = next(
            (
                _ast_string(attributes[key])
                for key in ("data_type", "type", "ddl")
                if key in attributes and _ast_string(attributes[key])
            ),
            None,
        )
        if "nullable" in attributes:
            nullable = _ast_bool(attributes["nullable"], True)
        if "default_present" in attributes:
            default_present = _ast_bool(attributes["default_present"], False)
    if type_value:
        upper = type_value.upper()
        data_type_match = re.match(
            r"(.+?)(?=\s+(?:NOT\s+NULL|NULL|DEFAULT|PRIMARY\s+KEY)\b|$)",
            type_value,
            re.IGNORECASE,
        )
        data_type = (
            _normalize_postgres_type(data_type_match.group(1))
            if data_type_match
            else None
        )
        if nullable is None and re.search(r"\b(?:NOT\s+NULL|NULL)\b", upper):
            nullable = "NOT NULL" not in upper
        if default_present is None and "DEFAULT" in upper:
            default_present = True
    else:
        data_type = None
    return {
        "data_type": data_type,
        "nullable": nullable,
        "default_present": default_present,
        "primary_key": False,
        "unique": False,
    }


def _extract_required_columns_contract(
    source_path: Path,
    repository_root: Path,
    schema_names: tuple[str, ...],
) -> list[dict[str, Any]]:
    """Extract explicit *_REQUIRED_COLUMNS declarations used by runtime schema guards."""
    content = source_path.read_text(encoding="utf-8")
    if "required_columns" not in content.lower():
        return []
    tree = ast.parse(content, filename=str(source_path))
    default_schema = _schema_for_source(source_path, repository_root, schema_names)
    string_assignments: dict[str, str] = {}
    assignments: list[tuple[str, ast.AST]] = []
    for node in ast.walk(tree):
        if not isinstance(node, (ast.Assign, ast.AnnAssign)):
            continue
        target = node.targets[0] if isinstance(node, ast.Assign) else node.target
        if not isinstance(target, ast.Name):
            continue
        if string_value := _ast_string(node.value):
            string_assignments[target.id.upper()] = string_value
        assignments.append((target.id, node.value))

    tables: list[dict[str, Any]] = []
    for variable_name, value in assignments:
        normalized_variable = variable_name.upper()
        if "REQUIRED_COLUMNS" not in normalized_variable:
            continue
        column_values: dict[str, ast.AST] = {}
        if isinstance(value, ast.Dict):
            column_values = {
                column_name: item
                for key_node, item in zip(value.keys, value.values)
                if (column_name := _ast_string(key_node))
            }
        elif isinstance(value, (ast.Set, ast.List, ast.Tuple)):
            column_values = {
                column_name: ast.Constant(value=None)
                for item in value.elts
                if (column_name := _ast_string(item))
            }
        if not column_values:
            continue

        prefix = normalized_variable.split("REQUIRED_COLUMNS", 1)[0].rstrip("_")
        table_references = [
            value
            for key, value in string_assignments.items()
            if key.endswith("_TABLE") or key.endswith("_TABLE_NAME")
        ]
        missing_columns_message = re.search(
            r"([A-Za-z_][A-Za-z0-9_]*)\s+schema\s+is\s+missing\s+required\s+columns",
            content,
            re.IGNORECASE,
        )
        table_name = next(
            (
                string_assignments[key]
                for key in (
                    f"{prefix}_TABLE_NAME",
                    f"{prefix}_TABLE",
                    "TABLE_NAME",
                )
                if key in string_assignments
            ),
            (
                prefix.lower()
                or (table_references[0] if len(set(table_references)) == 1 else "")
                or (
                    missing_columns_message.group(1).lower()
                    if missing_columns_message
                    else ""
                )
            ),
        )
        if not table_name or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", table_name):
            continue
        table = _empty_table_contract(default_schema, table_name)
        table["columns"] = {
            column_name: _parse_required_column_value(item)
            for column_name, item in column_values.items()
        }
        tables.append(table)
    return tables


def _extract_runtime_sql_contract(
    source_paths: list[Path],
    repository_root: Path,
    schema_names: tuple[str, ...],
) -> list[dict[str, Any]]:
    """Extract current runtime CREATE/ALTER TABLE expectations from application code."""
    tables: dict[tuple[str, str], dict[str, Any]] = {}
    create_pattern = re.compile(
        r"CREATE\s+TABLE(?:\s+IF\s+NOT\s+EXISTS)?\s+"
        r"(?:(?:\"?([A-Za-z0-9_{}]+)\"?)\.)?\"?([A-Za-z_][A-Za-z0-9_]*)\"?\s*\(",
        re.IGNORECASE,
    )
    alter_pattern = re.compile(
        r"ALTER\s+TABLE\s+(?:(?:\"?([A-Za-z0-9_{}]+)\"?)\.)?"
        r"\"?([A-Za-z_][A-Za-z0-9_]*)\"?\s+ADD\s+COLUMN(?:\s+IF\s+NOT\s+EXISTS)?\s+"
        r"\"?([A-Za-z_][A-Za-z0-9_]*)\"?\s+"
        r"(.+?)(?=(?:;|$))",
        re.IGNORECASE | re.DOTALL,
    )
    index_pattern = re.compile(
        r"CREATE\s+(UNIQUE\s+)?INDEX(?:\s+IF\s+NOT\s+EXISTS)?\s+"
        r"\"?([A-Za-z_][A-Za-z0-9_]*)\"?\s+ON\s+"
        r"(?:(?:\"?([A-Za-z0-9_{}]+)\"?)\.)?"
        r"\"?([A-Za-z_][A-Za-z0-9_]*)\"?",
        re.IGNORECASE,
    )
    add_constraint_pattern = re.compile(
        r"ALTER\s+TABLE\s+(?:(?:\"?([A-Za-z0-9_{}]+)\"?)\.)?"
        r"\"?([A-Za-z_][A-Za-z0-9_]*)\"?\s+ADD\s+CONSTRAINT\s+"
        r"\"?([A-Za-z_][A-Za-z0-9_]*)\"?\s+(.+?)(?=(?:;|$))",
        re.IGNORECASE | re.DOTALL,
    )

    for source_path in source_paths:
        try:
            default_schema = _schema_for_source(
                source_path, repository_root, schema_names
            )
        except ValueError:
            # A multi-component repository can contain unrelated databases.
            continue
        for sql_text in _sql_source_strings(source_path):
            for match in create_pattern.finditer(sql_text):
                schema_token, table_name = match.group(1), match.group(2)
                schema_name = (
                    _sql_identifier(schema_token)
                    if schema_token and "{" not in schema_token
                    else default_schema
                )
                if schema_name not in schema_names:
                    schema_name = default_schema
                body, _end = _balanced_parenthesized_body(sql_text, match.end() - 1)
                table = tables.setdefault(
                    (schema_name, table_name),
                    _empty_table_contract(schema_name, table_name),
                )
                primary_key = list(table["primary_key"])
                unique_constraints = list(table["unique_constraints"])
                check_constraints = list(table["check_constraints"])
                foreign_keys = list(table["foreign_keys"])
                for item in _split_sql_items(body):
                    column = _parse_sql_column(item)
                    if column:
                        column_name, column_contract = column
                        table["columns"][column_name] = column_contract
                        if column_contract["primary_key"]:
                            primary_key.append(column_name)
                        if column_contract["unique"]:
                            unique_constraints.append({"name": None, "columns": (column_name,)})
                        reference_match = re.search(
                            r"\bREFERENCES\s+([^\s(]+)\s*\(([^)]+)\)",
                            item,
                            re.IGNORECASE,
                        )
                        if reference_match:
                            foreign_keys.append({
                                "name": None,
                                "columns": (column_name,),
                                "references": tuple(
                                    f"{_sql_identifier(reference_match.group(1))}."
                                    f"{_sql_identifier(reference_column.strip())}"
                                    for reference_column in reference_match.group(2).split(",")
                                ),
                            })
                        continue
                    name_match = re.search(r"\bCONSTRAINT\s+\"?([A-Za-z0-9_]+)\"?", item, re.IGNORECASE)
                    constraint_name = name_match.group(1) if name_match else None
                    columns_match = re.search(r"\(([^)]+)\)", item)
                    columns = tuple(
                        _sql_identifier(value.strip())
                        for value in columns_match.group(1).split(",")
                    ) if columns_match else ()
                    upper = item.upper()
                    if "PRIMARY KEY" in upper:
                        primary_key.extend(columns)
                    elif "FOREIGN KEY" in upper:
                        reference_match = re.search(
                            r"\bREFERENCES\s+([^\s(]+)\s*\(([^)]+)\)",
                            item,
                            re.IGNORECASE,
                        )
                        references = tuple(
                            f"{_sql_identifier(reference_match.group(1))}."
                            f"{_sql_identifier(reference_column.strip())}"
                            for reference_column in reference_match.group(2).split(",")
                        ) if reference_match else ()
                        foreign_keys.append({
                            "name": constraint_name,
                            "columns": columns,
                            "references": references,
                        })
                    elif "UNIQUE" in upper:
                        unique_constraints.append({"name": constraint_name, "columns": columns})
                    elif "CHECK" in upper:
                        check_constraints.append({
                            "name": constraint_name,
                            "expression": item[upper.index("CHECK") + len("CHECK"):],
                        })
                table["primary_key"] = tuple(dict.fromkeys(primary_key))
                table["unique_constraints"] = tuple(unique_constraints)
                table["foreign_keys"] = tuple(foreign_keys)
                table["check_constraints"] = tuple(check_constraints)

            for match in alter_pattern.finditer(sql_text):
                schema_token, table_name, column_name, remainder = match.groups()
                schema_name = (
                    _sql_identifier(schema_token)
                    if schema_token and "{" not in schema_token
                    else default_schema
                )
                if schema_name not in schema_names:
                    schema_name = default_schema
                parsed = _parse_sql_column(f'{column_name} {remainder}')
                if parsed:
                    table = tables.setdefault(
                        (schema_name, table_name),
                        _empty_table_contract(schema_name, table_name),
                    )
                    table["columns"][column_name] = parsed[1]

            for match in index_pattern.finditer(sql_text):
                unique_token, index_name, schema_token, table_name = match.groups()
                schema_name = (
                    _sql_identifier(schema_token)
                    if schema_token and "{" not in schema_token
                    else default_schema
                )
                if schema_name not in schema_names:
                    schema_name = default_schema
                table = tables.setdefault(
                    (schema_name, table_name),
                    _empty_table_contract(schema_name, table_name),
                )
                indexes = list(table["indexes"])
                index = {
                    "name": index_name,
                    "unique": bool(unique_token),
                    "expressions": (),
                }
                if index not in indexes:
                    indexes.append(index)
                table["indexes"] = tuple(indexes)

            for match in add_constraint_pattern.finditer(sql_text):
                schema_token, table_name, constraint_name, definition = match.groups()
                schema_name = (
                    _sql_identifier(schema_token)
                    if schema_token and "{" not in schema_token
                    else default_schema
                )
                if schema_name not in schema_names:
                    schema_name = default_schema
                table = tables.setdefault(
                    (schema_name, table_name),
                    _empty_table_contract(schema_name, table_name),
                )
                columns_match = re.search(r"\(([^)]+)\)", definition)
                columns = tuple(
                    _sql_identifier(value.strip())
                    for value in columns_match.group(1).split(",")
                ) if columns_match else ()
                upper = definition.upper()
                if "PRIMARY KEY" in upper:
                    table["primary_key"] = tuple(
                        dict.fromkeys((*table["primary_key"], *columns))
                    )
                elif "UNIQUE" in upper:
                    table["unique_constraints"] = (*table["unique_constraints"], {
                        "name": constraint_name,
                        "columns": columns,
                    })
                elif "FOREIGN KEY" in upper:
                    reference_match = re.search(
                        r"\bREFERENCES\s+([^\s(]+)\s*\(([^)]+)\)",
                        definition,
                        re.IGNORECASE,
                    )
                    references = tuple(
                        f"{_sql_identifier(reference_match.group(1))}."
                        f"{_sql_identifier(reference_column.strip())}"
                        for reference_column in reference_match.group(2).split(",")
                    ) if reference_match else ()
                    table["foreign_keys"] = (*table["foreign_keys"], {
                        "name": constraint_name,
                        "columns": columns,
                        "references": references,
                    })
                elif "CHECK" in upper:
                    table["check_constraints"] = (*table["check_constraints"], {
                        "name": constraint_name,
                        "expression": definition[
                            upper.index("CHECK") + len("CHECK"):
                        ],
                    })

    return list(tables.values())


def _extract_alembic_contract(
    repository_root: Path,
    schema_names: tuple[str, ...],
) -> list[dict[str, Any]]:
    """Extract Alembic head/version-table expectations without executing migrations."""
    contracts: list[dict[str, Any]] = []
    for versions_directory in sorted(repository_root.rglob("versions")):
        if not versions_directory.is_dir() or "migration" not in str(versions_directory.parent).lower() and "alembic" not in str(versions_directory.parent).lower():
            continue
        revisions: dict[str, tuple[str, ...]] = {}
        for migration_path in sorted(versions_directory.glob("*.py")):
            tree = ast.parse(migration_path.read_text(encoding="utf-8"), filename=str(migration_path))
            revision: str | None = None
            down_revisions: tuple[str, ...] = ()
            for node in tree.body:
                if not isinstance(node, (ast.Assign, ast.AnnAssign)):
                    continue
                target = node.targets[0] if isinstance(node, ast.Assign) else node.target
                value = node.value
                if not isinstance(target, ast.Name):
                    continue
                if target.id == "revision":
                    revision = _ast_string(value)
                elif target.id == "down_revision":
                    if isinstance(value, (ast.Tuple, ast.List)):
                        down_revisions = tuple(filter(None, (_ast_string(item) for item in value.elts)))
                    else:
                        parent = _ast_string(value)
                        down_revisions = (parent,) if parent else ()
            if revision:
                revisions[revision] = down_revisions
        if not revisions:
            continue
        referenced = {parent for parents in revisions.values() for parent in parents}
        heads = tuple(sorted(set(revisions) - referenced))
        env_path = versions_directory.parent / "env.py"
        env_source = env_path.read_text(encoding="utf-8") if env_path.exists() else ""
        version_table_match = re.search(r"version_table\s*=\s*['\"]([A-Za-z0-9_]+)['\"]", env_source)
        version_table = version_table_match.group(1) if version_table_match else "alembic_version"
        schema_name = _schema_for_source(versions_directory, repository_root, schema_names)
        contracts.append({
            "schema_name": schema_name,
            "version_table": version_table,
            "heads": heads,
        })
    return contracts


def _merge_table_contracts(contracts: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Merge multiple current-schema sources while retaining the strongest expectations."""
    merged: dict[tuple[str, str], dict[str, Any]] = {}
    for contract in contracts:
        key = (contract["schema_name"], contract["table_name"])
        current = merged.setdefault(key, _empty_table_contract(*key))
        current["columns"].update(contract["columns"])
        for field in (
            "primary_key",
            "unique_constraints",
            "foreign_keys",
            "check_constraints",
            "indexes",
        ):
            existing = list(current[field])
            for item in contract[field]:
                if item not in existing:
                    existing.append(item)
            current[field] = tuple(existing)
    return [merged[key] for key in sorted(merged)]


def _extract_application_structure_contract(
    repository_root: Path,
    schema_names: tuple[str, ...],
) -> dict[str, Any]:
    """Build a non-sensitive structure/migration contract from application-owned sources."""
    metadata_sources = sorted(repository_root.rglob("schema_metadata.py"))
    tables: list[dict[str, Any]] = []
    for source_path in metadata_sources:
        tables.extend(
            _extract_sqlalchemy_metadata_contract(
                source_path,
                repository_root,
                schema_names,
            )
        )

    covered_schemas = {table["schema_name"] for table in tables}
    runtime_sources = [
        path
        for path in repository_root.rglob("*")
        if path.is_file()
        and path.suffix.lower() in {".py", ".sql"}
        and not any(
            part.lower() in {"tests", "test", ".venv", "venv", "versions"}
            for part in path.relative_to(repository_root).parts
        )
    ]
    runtime_tables = _extract_runtime_sql_contract(
        runtime_sources,
        repository_root,
        schema_names,
    )
    required_column_tables: list[dict[str, Any]] = []
    for source_path in runtime_sources:
        try:
            required_column_tables.extend(
                _extract_required_columns_contract(
                    source_path,
                    repository_root,
                    schema_names,
                )
            )
        except ValueError:
            continue
    runtime_tables.extend(required_column_tables)
    tables.extend(
        table for table in runtime_tables
        if table["schema_name"] not in covered_schemas
        or (table["schema_name"], table["table_name"])
        in {(existing["schema_name"], existing["table_name"]) for existing in tables}
    )
    merged_tables = _merge_table_contracts(tables)
    if not merged_tables:
        raise ValueError(
            f"No authoritative application table/column contract could be extracted from {repository_root}"
        )
    return {
        "tables": tuple(merged_tables),
        "migrations": tuple(
            _extract_alembic_contract(repository_root, schema_names)
        ),
    }


def load_enterprise_memory_application_contract(
    enterprise_memory_repository: str | Path | None = None,
    cognee_repository: str | Path | None = None,
) -> list[dict[str, Any]]:
    """Load non-sensitive database/schema expectations from the application repositories."""
    enterprise_memory_root = Path(
        enterprise_memory_repository or ENTERPRISE_MEMORY_APP_REPOSITORY
    )
    cognee_root = Path(
        cognee_repository or ENTERPRISE_MEMORY_COGNEE_REPOSITORY
    )
    if not enterprise_memory_repository and not ENTERPRISE_MEMORY_APP_REPOSITORY:
        raise ValueError("ENTERPRISE_MEMORY_APP_REPOSITORY is not configured")
    if not cognee_repository and not ENTERPRISE_MEMORY_COGNEE_REPOSITORY:
        raise ValueError("ENTERPRISE_MEMORY_COGNEE_REPOSITORY is not configured")

    main_schemas = _discover_postgres_schema_names(enterprise_memory_root)

    main_deploy_values = enterprise_memory_root / "deploy" / "values.yaml"

    cognee_database = _extract_application_yaml_value(
        cognee_root / "k8s" / "cognee-upstream" / "secret.yaml",
        "DB_NAME",
    )
    em_database = _extract_application_dsn_database(
        cognee_root / "Cognee-Enterprise-Memory" / "k8s" / "secret.yaml",
        "EM_DB_DSN",
    )
    policy_database = _extract_application_dsn_database(
        cognee_root / "Policy-Service" / "k8s" / "base" / "secret.yaml",
        "POLICY_DB_DSN",
    )
    if len({cognee_database, em_database, policy_database}) != 1:
        raise ValueError(
            "Cognee application manifests reference different PostgreSQL databases"
        )

    cognee_workflows = [
        cognee_root / ".github" / "workflows" / workflow_name
        for workflow_name in (
            "enterprise-memory-cognee-ui.yml",
            "enterprise-memory-cognee-upstream.yml",
            "policy-service.yml",
        )
    ]
    cognee_role_references = {
        _extract_workflow_parameter(path, "POSTGRES_USER")
        for path in cognee_workflows
    }
    if len(cognee_role_references) != 1:
        raise ValueError(
            "Cognee application workflows reference different PostgreSQL users"
        )

    cognee_schema_names = (
        _extract_application_yaml_value(
            cognee_root
            / "Cognee-Enterprise-Memory"
            / "k8s"
            / "configmap.yaml",
            "EM_DB_SCHEMA",
        ),
        _extract_application_yaml_value(
            cognee_root
            / "Policy-Service"
            / "k8s"
            / "base"
            / "configmap.yaml",
            "POLICY_DB_SCHEMA",
        ),
    )

    return [
        {
            "application": "enterprise-memory",
            "database_name": None,
            "database_reference": _extract_application_yaml_value(
                main_deploy_values, "POSTGRES_DB"
            ),
            "role_reference": _extract_application_yaml_value(
                main_deploy_values, "POSTGRES_USER"
            ),
            "schema_names": main_schemas,
            "structure_contract": _extract_application_structure_contract(
                enterprise_memory_root,
                main_schemas,
            ),
        },
        {
            "application": "enterprise-memory-cognee",
            "database_name": cognee_database,
            "database_reference": None,
            "role_reference": next(iter(cognee_role_references)),
            "schema_names": cognee_schema_names,
            "structure_contract": _extract_application_structure_contract(
                cognee_root,
                cognee_schema_names,
            ),
        },
    ]


def _resolve_application_contract(
    terraform_contracts: list[dict[str, Any]],
    application_contracts: list[dict[str, Any]],
) -> tuple[list[dict[str, Any]], list[str]]:
    """Resolve app expectations against Terraform without duplicating Terraform values."""
    terraform_by_database_name = {
        contract["database_name"]: contract for contract in terraform_contracts
    }
    terraform_by_normalized_logical_name = {
        re.sub(r"[^a-z0-9]", "", contract["logical_name"].lower()): contract
        for contract in terraform_contracts
    }
    resolved: list[dict[str, Any]] = []
    mismatches: list[str] = []

    for application_contract in application_contracts:
        configured_database = application_contract["database_name"]
        normalized_application = re.sub(
            r"[^a-z0-9]", "", application_contract["application"].lower()
        )
        terraform_contract = (
            terraform_by_database_name.get(configured_database)
            if configured_database
            else terraform_by_normalized_logical_name.get(normalized_application)
        )
        if terraform_contract is None:
            if configured_database:
                mismatches.append(
                    f"{application_contract['application']}: application database "
                    f"'{configured_database}' is not declared by Terraform; "
                    f"declared={sorted(terraform_by_database_name)}"
                )
            else:
                mismatches.append(
                    f"{application_contract['application']}: no matching Terraform "
                    "database is declared"
                )
            continue

        terraform_database = terraform_contract["database_name"]
        if configured_database and configured_database != terraform_database:
            mismatches.append(
                f"{application_contract['application']}: application database "
                f"'{configured_database}' does not match Terraform database "
                f"'{terraform_database}'"
            )
            continue

        database_reference = application_contract.get("database_reference")
        if not configured_database and database_reference:
            mismatches.append(
                f"{application_contract['application']}: application database is "
                f"resolved from generic reference '{database_reference}' instead of "
                f"the Terraform database '{terraform_database}'"
            )

        role_reference = application_contract.get("role_reference")
        if role_reference and role_reference.rstrip("/").endswith(
            "/aurora/master_username"
        ):
            mismatches.append(
                f"{application_contract['application']}: application uses Aurora "
                f"master user reference instead of Terraform role "
                f"'{terraform_contract['role_name']}'"
            )

        resolved.append({
            "application": application_contract["application"],
            "database_name": terraform_database,
            "schema_names": tuple(sorted(set(application_contract["schema_names"]))),
            "structure_contract": application_contract.get("structure_contract", {
                "tables": (),
                "migrations": (),
            }),
        })

    return resolved, mismatches


def _record_contract_result(
    *,
    check_name: str,
    expected: Any,
    actual: Any,
    passed: bool,
    test_case: str,
    started_at: float,
) -> None:
    """Record one expected-versus-actual Enterprise Memory contract result."""
    details = f"expected={expected!r}; actual={actual!r}"
    response_time_ms = int((perf_counter() - started_at) * 1000)
    if passed:
        results.add_passed(
            check_name, details, response_time_ms, test_case=test_case
        )
    else:
        results.add_failed(
            check_name, details, response_time_ms, test_case=test_case
        )


def _resolved_schema_name(schema_ref: str, contract: dict[str, Any]) -> str:
    """Resolve Terraform's schema placeholder for one database contract."""
    if schema_ref == "${enterprisememory_db_schema}":
        return contract["schema_name"]
    return schema_ref


def _record_unavailable_contract_checks(
    contract: dict[str, Any],
    reason: str,
    *,
    include_schema: bool = True,
    include_database_grants: bool = True,
) -> None:
    """Record dependent schema/grant checks that cannot be queried."""
    database_name = contract["database_name"]
    schema_name = contract["schema_name"]
    checks = []
    if include_schema:
        checks.extend([
            (
                f"Enterprise Memory Schema '{database_name}.{schema_name}'",
                {"exists": True, "schema": schema_name},
                "TC-PRIVATE-AURORA-007D",
            ),
            (
                f"Enterprise Memory Schema Owner '{database_name}.{schema_name}'",
                contract["role_name"],
                "TC-PRIVATE-AURORA-007E",
            ),
        ])
    if include_database_grants:
        checks.append(
            (
                f"Enterprise Memory Database Grants '{database_name}'",
                list(contract["database_privileges"]),
                "TC-PRIVATE-AURORA-007F",
            )
        )
    checks.extend(
        (
            f"Enterprise Memory Schema Grants "
            f"'{database_name}.{_resolved_schema_name(schema_ref, contract)}'",
            list(privileges),
            "TC-PRIVATE-AURORA-007G",
        )
        for schema_ref, privileges in contract["schema_privileges"].items()
    )
    for check_name, expected, sub_test_case in checks:
        _record_contract_result(
            check_name=check_name,
            expected=expected,
            actual=reason,
            passed=False,
            test_case=sub_test_case,
            started_at=perf_counter(),
        )


def _check_privilege_set(
    cursor: Any,
    *,
    query: str,
    subject_params: tuple[str, str],
    expected: tuple[str, ...],
    check_name: str,
    test_case: str,
) -> bool:
    """Query and report a Terraform-declared database or schema privilege set."""
    started_at = perf_counter()
    actual: list[str] = []
    for privilege in expected:
        cursor.execute(query, (*subject_params, privilege))
        row = cursor.fetchone()
        if row and row[0]:
            actual.append(privilege)
    passed = actual == list(expected)
    _record_contract_result(
        check_name=check_name,
        expected=list(expected),
        actual=actual,
        passed=passed,
        test_case=test_case,
        started_at=started_at,
    )
    return passed


def _expected_constraint_descriptors(table: dict[str, Any]) -> list[dict[str, Any]]:
    descriptors: list[dict[str, Any]] = []
    if table["primary_key"]:
        descriptors.append({
            "type": "PRIMARY KEY",
            "name": None,
            "columns": tuple(table["primary_key"]),
        })
    descriptors.extend(
        {"type": "UNIQUE", **constraint}
        for constraint in table["unique_constraints"]
    )
    descriptors.extend(
        {"type": "FOREIGN KEY", **constraint}
        for constraint in table["foreign_keys"]
    )
    descriptors.extend(
        {"type": "CHECK", **constraint}
        for constraint in table["check_constraints"]
    )
    return descriptors


def _constraint_matches(
    expected: dict[str, Any],
    actual: dict[str, Any],
) -> bool:
    if expected["type"] != actual["type"]:
        return False
    if expected.get("name") and expected["name"] != actual["name"]:
        return False
    expected_columns = tuple(expected.get("columns", ()))
    if expected_columns and expected_columns != actual["columns"]:
        return False
    references = tuple(expected.get("references", ()))
    if references:
        actual_tokens = set(re.findall(r"[a-z_][a-z0-9_]*", actual["definition"].lower()))
        if not all(
            set(re.findall(r"[a-z_][a-z0-9_]*", reference.lower()))
            <= actual_tokens
            for reference in references
        ):
            return False
    expression = expected.get("expression")
    if expression:
        expected_tokens = set(re.findall(r"[a-z_][a-z0-9_]*", expression.lower()))
        actual_tokens = set(re.findall(r"[a-z_][a-z0-9_]*", actual["definition"].lower()))
        if not expected_tokens <= actual_tokens:
            return False
    return True


def _check_application_schema_structure(
    cursor: Any,
    *,
    database_name: str,
    application: str,
    schema_name: str,
    tables: tuple[dict[str, Any], ...],
    migration: dict[str, Any] | None,
) -> bool:
    """Validate tables, columns, constraints, indexes, and migration head read-only."""
    passed = True
    cursor.execute(
        """
        SELECT table_name, column_name, data_type, udt_name,
               is_nullable, column_default
        FROM information_schema.columns
        WHERE table_schema = %s
        ORDER BY table_name, ordinal_position;
        """,
        (schema_name,),
    )
    actual_columns: dict[str, dict[str, dict[str, Any]]] = {}
    for table_name, column_name, data_type, udt_name, is_nullable, default in cursor.fetchall():
        catalog_type = udt_name if data_type == "USER-DEFINED" else data_type
        actual_columns.setdefault(table_name, {})[column_name] = {
            "data_type": _normalize_postgres_type(catalog_type),
            "nullable": is_nullable == "YES",
            "default_present": default is not None,
        }

    cursor.execute(
        """
        SELECT relation.relname, constraint_entry.conname,
               CASE constraint_entry.contype
                 WHEN 'p' THEN 'PRIMARY KEY'
                 WHEN 'u' THEN 'UNIQUE'
                 WHEN 'f' THEN 'FOREIGN KEY'
                 WHEN 'c' THEN 'CHECK'
               END,
               COALESCE(
                 ARRAY(
                   SELECT attribute.attname
                   FROM unnest(constraint_entry.conkey) WITH ORDINALITY AS key(attnum, ord)
                   JOIN pg_attribute AS attribute
                     ON attribute.attrelid = relation.oid
                    AND attribute.attnum = key.attnum
                   ORDER BY key.ord
                 ),
                 ARRAY[]::name[]
               ),
               pg_get_constraintdef(constraint_entry.oid)
        FROM pg_constraint AS constraint_entry
        JOIN pg_class AS relation ON relation.oid = constraint_entry.conrelid
        JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
        WHERE namespace.nspname = %s
          AND constraint_entry.contype IN ('p', 'u', 'f', 'c');
        """,
        (schema_name,),
    )
    actual_constraints: dict[str, list[dict[str, Any]]] = {}
    for table_name, name, constraint_type, columns, definition in cursor.fetchall():
        actual_constraints.setdefault(table_name, []).append({
            "name": name,
            "type": constraint_type,
            "columns": tuple(columns or ()),
            "definition": definition or "",
        })

    cursor.execute(
        """
        SELECT tablename, indexname, indexdef
        FROM pg_indexes
        WHERE schemaname = %s;
        """,
        (schema_name,),
    )
    actual_indexes: dict[str, dict[str, dict[str, Any]]] = {}
    for table_name, index_name, definition in cursor.fetchall():
        actual_indexes.setdefault(table_name, {})[index_name] = {
            "unique": " UNIQUE INDEX " in f" {definition.upper()} ",
            "definition": definition,
        }

    for table in tables:
        table_name = table["table_name"]
        table_started_at = perf_counter()
        actual_table_columns = actual_columns.get(table_name)
        table_exists = actual_table_columns is not None
        _record_contract_result(
            check_name=(
                f"Enterprise Memory Application Table "
                f"'{database_name}.{schema_name}.{table_name}' ({application})"
            ),
            expected={"exists": True, "table": table_name},
            actual={"exists": table_exists, "table": table_name},
            passed=table_exists,
            test_case="TC-PRIVATE-AURORA-007J",
            started_at=table_started_at,
        )
        passed = table_exists and passed
        if not table_exists:
            continue

        column_mismatches: dict[str, Any] = {}
        for column_name, expected_column in table["columns"].items():
            actual_column = actual_table_columns.get(column_name)
            comparable_expected = {
                "data_type": expected_column["data_type"],
                "nullable": expected_column["nullable"],
                "default_present": expected_column["default_present"],
            }
            comparable_expected = {
                key: value
                for key, value in comparable_expected.items()
                if value is not None
            }
            comparable_actual = (
                {
                    key: actual_column[key]
                    for key in comparable_expected
                }
                if actual_column
                else None
            )
            if comparable_actual != comparable_expected:
                column_mismatches[column_name] = {
                    "expected": comparable_expected,
                    "actual": comparable_actual,
                }
        _record_contract_result(
            check_name=(
                f"Enterprise Memory Application Columns "
                f"'{database_name}.{schema_name}.{table_name}' ({application})"
            ),
            expected=f"{len(table['columns'])} application-defined columns",
            actual=column_mismatches or "all expected columns match",
            passed=not column_mismatches,
            test_case="TC-PRIVATE-AURORA-007K",
            started_at=table_started_at,
        )
        passed = not column_mismatches and passed

        expected_constraints = _expected_constraint_descriptors(table)
        constraint_mismatches = [
            expected
            for expected in expected_constraints
            if not any(
                _constraint_matches(expected, actual)
                for actual in actual_constraints.get(table_name, ())
            )
        ]
        _record_contract_result(
            check_name=(
                f"Enterprise Memory Application Constraints "
                f"'{database_name}.{schema_name}.{table_name}' ({application})"
            ),
            expected=expected_constraints,
            actual=(
                {"missing_or_mismatched": constraint_mismatches}
                if constraint_mismatches
                else "all expected constraints match"
            ),
            passed=not constraint_mismatches,
            test_case="TC-PRIVATE-AURORA-007L",
            started_at=table_started_at,
        )
        passed = not constraint_mismatches and passed

        index_mismatches = []
        for expected_index in table["indexes"]:
            actual_index = actual_indexes.get(table_name, {}).get(expected_index["name"])
            expected_expressions = tuple(expected_index.get("expressions", ()))
            actual_index_tokens = (
                set(re.findall(
                    r"[a-z_][a-z0-9_]*",
                    actual_index["definition"].lower(),
                ))
                if actual_index
                else set()
            )
            expressions_match = all(
                set(re.findall(r"[a-z_][a-z0-9_]*", expression.lower()))
                <= actual_index_tokens
                for expression in expected_expressions
            )
            if (
                not actual_index
                or actual_index["unique"] != expected_index["unique"]
                or not expressions_match
            ):
                index_mismatches.append({
                    "expected": expected_index,
                    "actual": actual_index,
                })
        _record_contract_result(
            check_name=(
                f"Enterprise Memory Application Indexes "
                f"'{database_name}.{schema_name}.{table_name}' ({application})"
            ),
            expected=list(table["indexes"]),
            actual=(
                {"missing_or_mismatched": index_mismatches}
                if index_mismatches
                else "all expected indexes match"
            ),
            passed=not index_mismatches,
            test_case="TC-PRIVATE-AURORA-007M",
            started_at=table_started_at,
        )
        passed = not index_mismatches and passed

    if migration:
        migration_started_at = perf_counter()
        version_table = migration["version_table"]
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", schema_name) or not re.fullmatch(
            r"[A-Za-z_][A-Za-z0-9_]*", version_table
        ):
            raise ValueError("Unsafe Alembic schema/version-table identifier")
        cursor.execute(
            """
            SELECT EXISTS (
              SELECT 1 FROM information_schema.tables
              WHERE table_schema = %s AND table_name = %s
            );
            """,
            (schema_name, version_table),
        )
        version_table_exists = bool((row := cursor.fetchone()) and row[0])
        actual_heads: tuple[str, ...] = ()
        if version_table_exists:
            cursor.execute(
                f'SELECT version_num FROM "{schema_name}"."{version_table}" ORDER BY version_num;'
            )
            actual_heads = tuple(sorted(row[0] for row in cursor.fetchall()))
        expected_heads = tuple(sorted(migration["heads"]))
        migration_passed = version_table_exists and actual_heads == expected_heads
        _record_contract_result(
            check_name=(
                f"Enterprise Memory Application Migration Head "
                f"'{database_name}.{schema_name}.{version_table}' ({application})"
            ),
            expected={"version_table": version_table, "heads": expected_heads},
            actual={"version_table_exists": version_table_exists, "heads": actual_heads},
            passed=migration_passed,
            test_case="TC-PRIVATE-AURORA-007N",
            started_at=migration_started_at,
        )
        passed = migration_passed and passed

    return passed


def _check_application_structure(
    cursor: Any,
    database_name: str,
    application_contract: dict[str, Any],
) -> bool:
    structure = application_contract["structure_contract"]
    tables_by_schema: dict[str, list[dict[str, Any]]] = {}
    for table in structure["tables"]:
        tables_by_schema.setdefault(table["schema_name"], []).append(table)
    migrations_by_schema = {
        migration["schema_name"]: migration
        for migration in structure["migrations"]
    }
    passed = True
    for schema_name in sorted(set(tables_by_schema) | set(migrations_by_schema)):
        passed = _check_application_schema_structure(
            cursor,
            database_name=database_name,
            application=application_contract["application"],
            schema_name=schema_name,
            tables=tuple(tables_by_schema.get(schema_name, ())),
            migration=migrations_by_schema.get(schema_name),
        ) and passed
    return passed


def _check_enterprise_memory_schema_and_grants(
    contract: dict[str, Any],
    role_exists: bool,
    application_contracts: tuple[dict[str, Any], ...] = (),
) -> bool:
    """Check one existing database's schema, ownership, and grants read-only."""
    database_name = contract["database_name"]
    role_name = contract["role_name"]
    schema_name = contract["schema_name"]
    connection = None
    passed = True

    try:
        connection = psycopg2.connect(
            host=AURORA_HOST,
            port=AURORA_PORT,
            dbname=database_name,
            user=AURORA_USER,
            password=AURORA_PASSWORD,
            connect_timeout=AURORA_CONNECTION_TIMEOUT,
            sslmode="require",
        )
        connection.set_session(readonly=True, autocommit=True)

        with connection.cursor() as cursor:
            started_at = perf_counter()
            cursor.execute(
                """
                SELECT owner.rolname
                FROM pg_namespace AS namespace
                LEFT JOIN pg_roles AS owner ON owner.oid = namespace.nspowner
                WHERE namespace.nspname = %s;
                """,
                (schema_name,),
            )
            row = cursor.fetchone()
            actual_owner = row[0] if row else None
            schema_exists = row is not None
            _record_contract_result(
                check_name=f"Enterprise Memory Schema '{database_name}.{schema_name}'",
                expected={"exists": True, "schema": schema_name},
                actual={"exists": schema_exists, "schema": schema_name},
                passed=schema_exists,
                test_case="TC-PRIVATE-AURORA-007D",
                started_at=started_at,
            )
            _record_contract_result(
                check_name=(
                    f"Enterprise Memory Schema Owner '{database_name}.{schema_name}'"
                ),
                expected=role_name,
                actual=actual_owner,
                passed=actual_owner == role_name,
                test_case="TC-PRIVATE-AURORA-007E",
                started_at=started_at,
            )
            passed = schema_exists and actual_owner == role_name

            for application_contract in application_contracts:
                application = application_contract["application"]
                for application_schema in application_contract["schema_names"]:
                    app_schema_started_at = perf_counter()
                    cursor.execute(
                        "SELECT nspname FROM pg_namespace WHERE nspname = %s;",
                        (application_schema,),
                    )
                    application_schema_exists = cursor.fetchone() is not None
                    _record_contract_result(
                        check_name=(
                            f"Enterprise Memory Application Schema "
                            f"'{database_name}.{application_schema}' ({application})"
                        ),
                        expected={"exists": True, "schema": application_schema},
                        actual={
                            "exists": application_schema_exists,
                            "schema": application_schema,
                        },
                        passed=application_schema_exists,
                        test_case="TC-PRIVATE-AURORA-007I",
                        started_at=app_schema_started_at,
                    )
                    passed = application_schema_exists and passed

            for application_contract in application_contracts:
                passed = _check_application_structure(
                    cursor,
                    database_name,
                    application_contract,
                ) and passed

            if not role_exists:
                _record_unavailable_contract_checks(
                    contract,
                    "not evaluated because expected role is absent",
                    include_schema=False,
                )
                return False

            passed = _check_privilege_set(
                cursor,
                query="SELECT has_database_privilege(%s, %s, %s);",
                subject_params=(role_name, database_name),
                expected=contract["database_privileges"],
                check_name=f"Enterprise Memory Database Grants '{database_name}'",
                test_case="TC-PRIVATE-AURORA-007F",
            ) and passed

            if not schema_exists:
                _record_unavailable_contract_checks(
                    contract,
                    "not evaluated because expected schema is absent",
                    include_schema=False,
                    include_database_grants=False,
                )
                return False

            for schema_ref, privileges in contract["schema_privileges"].items():
                resolved_schema = _resolved_schema_name(schema_ref, contract)
                passed = _check_privilege_set(
                    cursor,
                    query="SELECT has_schema_privilege(%s, %s, %s);",
                    subject_params=(role_name, resolved_schema),
                    expected=privileges,
                    check_name=(
                        f"Enterprise Memory Schema Grants "
                        f"'{database_name}.{resolved_schema}'"
                    ),
                    test_case="TC-PRIVATE-AURORA-007G",
                ) and passed
        return passed

    except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as error:
        error_msg = mask_sensitive_data(str(error))
        logger.error(
            "--> Enterprise Memory contract validation failed for database '%s': %s",
            database_name,
            error_msg,
        )
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(
            f"Enterprise Memory Contract Introspection '{database_name}'",
            (
                f"expected=read-only access to database '{database_name}'; "
                f"actual={type(error).__name__}: {error_msg}"
            ),
            None,
            test_case="TC-PRIVATE-AURORA-007",
        )
        return False
    finally:
        if connection is not None:
            connection.close()


def check_enterprise_memory_database_contract(
    test_case: str = "TC-PRIVATE-AURORA-007",
) -> None:
    """Validate the Terraform and optional application DB contracts read-only."""
    function_name: Final[str] = ENTERPRISE_MEMORY_DATABASE_CONTRACT_CHECK_NAME
    request_started_at = perf_counter()

    try:
        contracts = load_enterprise_memory_database_contract()
        application_contracts = (
            load_enterprise_memory_application_contract()
            if AURORA_CHECK_ENTERPRISE_MEMORY_APP_CONTRACT
            else []
        )
        resolved_application_contracts, application_mismatches = (
            _resolve_application_contract(contracts, application_contracts)
        )
    except (OSError, ValueError, TypeError, SyntaxError) as error:
        error_msg = mask_sensitive_data(str(error))
        results.add_failed(
            function_name,
            (
                "expected=valid Terraform and enabled application DB contracts; "
                f"actual={type(error).__name__}: {error_msg}"
            ),
            None,
            test_case=test_case,
        )
        return

    summary = [
        {
            "database": contract["database_name"],
            "schema": contract["schema_name"],
            "role": contract["role_name"],
        }
        for contract in contracts
    ]
    _record_contract_result(
        check_name="Enterprise Memory Terraform Contract",
        expected="non-empty valid contract",
        actual=summary,
        passed=True,
        test_case="TC-PRIVATE-AURORA-007A",
        started_at=request_started_at,
    )

    application_summary = [
        {
            "application": contract["application"],
            "database": contract["database_name"],
            "schemas": list(contract["schema_names"]),
            "tables": len(contract["structure_contract"]["tables"]),
            "migration_contracts": len(
                contract["structure_contract"]["migrations"]
            ),
        }
        for contract in resolved_application_contracts
    ]
    if AURORA_CHECK_ENTERPRISE_MEMORY_APP_CONTRACT:
        _record_contract_result(
            check_name="Enterprise Memory Application Contract",
            expected="application database references match Terraform",
            actual=(application_mismatches or application_summary),
            passed=not application_mismatches,
            test_case="TC-PRIVATE-AURORA-007H",
            started_at=request_started_at,
        )

    if not AURORA_USER or AURORA_PASSWORD == PASSWORD_NOT_PROVIDED_PLACEHOLDER:
        results.add_skipped(
            function_name,
            (
                f"expected_contracts={summary!r}; actual=not checked because "
                "AURORA_USER / AURORA_PASSWORD not set"
            ),
            None,
            test_case=test_case,
        )
        return

    connection = None
    passed = not application_mismatches
    application_contracts_by_database: dict[str, list[dict[str, Any]]] = {}
    for application_contract in resolved_application_contracts:
        database_name = application_contract["database_name"]
        application_contracts_by_database.setdefault(database_name, []).append(
            application_contract
        )
    try:
        connection = psycopg2.connect(
            host=AURORA_HOST,
            port=AURORA_PORT,
            dbname=AURORA_DB_NAME,
            user=AURORA_USER,
            password=AURORA_PASSWORD,
            connect_timeout=AURORA_CONNECTION_TIMEOUT,
            sslmode="require",
        )
        connection.set_session(readonly=True, autocommit=True)

        with connection.cursor() as cursor:
            for contract in contracts:
                database_name = contract["database_name"]
                role_name = contract["role_name"]
                started_at = perf_counter()
                cursor.execute(
                    """
                    SELECT
                      EXISTS (SELECT 1 FROM pg_database WHERE datname = %s),
                      EXISTS (SELECT 1 FROM pg_roles WHERE rolname = %s);
                    """,
                    (database_name, role_name),
                )
                row = cursor.fetchone()
                database_exists = bool(row and row[0])
                role_exists = bool(row and row[1])

                for check_name, expected, actual, exists, sub_test_case in [
                    (
                        f"Enterprise Memory Database '{database_name}'",
                        {"exists": True, "database": database_name},
                        {"exists": database_exists, "database": database_name},
                        database_exists,
                        "TC-PRIVATE-AURORA-007B",
                    ),
                    (
                        f"Enterprise Memory Role '{role_name}'",
                        {"exists": True, "role": role_name},
                        {"exists": role_exists, "role": role_name},
                        role_exists,
                        "TC-PRIVATE-AURORA-007C",
                    ),
                ]:
                    _record_contract_result(
                        check_name=check_name,
                        expected=expected,
                        actual=actual,
                        passed=exists,
                        test_case=sub_test_case,
                        started_at=started_at,
                    )
                passed = database_exists and role_exists and passed

                if database_exists:
                    passed = _check_enterprise_memory_schema_and_grants(
                        contract,
                        role_exists,
                        tuple(
                            application_contracts_by_database.get(
                                database_name, ()
                            )
                        ),
                    ) and passed
                else:
                    _record_unavailable_contract_checks(
                        contract,
                        "not evaluated because expected database is absent",
                    )
                    for application_contract in (
                        application_contracts_by_database.get(database_name, ())
                    ):
                        application = application_contract["application"]
                        for application_schema in application_contract["schema_names"]:
                            _record_contract_result(
                                check_name=(
                                    f"Enterprise Memory Application Schema "
                                    f"'{database_name}.{application_schema}' "
                                    f"({application})"
                                ),
                                expected={
                                    "exists": True,
                                    "schema": application_schema,
                                },
                                actual=(
                                    "not evaluated because expected database "
                                    "is absent"
                                ),
                                passed=False,
                                test_case="TC-PRIVATE-AURORA-007I",
                                started_at=perf_counter(),
                            )

    except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as error:
        error_msg = mask_sensitive_data(str(error))
        results.add_failed(
            function_name,
            (
                f"expected=read-only catalog access at "
                f"{AURORA_HOST}:{AURORA_PORT}/{AURORA_DB_NAME}; "
                f"actual={type(error).__name__}: {error_msg}"
            ),
            None,
            test_case=test_case,
        )
        return
    finally:
        if connection is not None:
            connection.close()

    details = (
        f"expected=all {len(contracts)} Terraform contract(s) and "
        f"{len(resolved_application_contracts)} application contract(s) satisfied; "
        f"actual={'all contracts satisfied' if passed else 'one or more mismatches'}"
    )
    if passed:
        results.add_passed(
            function_name,
            details,
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )
    else:
        results.add_failed(
            function_name,
            details,
            int((perf_counter() - request_started_at) * 1000),
            test_case=test_case,
        )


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
        7. Read-only Enterprise Memory Terraform/application database contract validation
           (only when AURORA_CHECK_ENTERPRISE_MEMORY_DB=true)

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

    # Step 7: Read-only Enterprise Memory Terraform/application contract checks
    if AURORA_CHECK_ENTERPRISE_MEMORY_DB:
        check_enterprise_memory_database_contract(test_case="TC-PRIVATE-AURORA-007")
    else:
        results.add_skipped(
            ENTERPRISE_MEMORY_DATABASE_CONTRACT_CHECK_NAME,
            (
                "skipped because AURORA_CHECK_ENTERPRISE_MEMORY_DB=false "
                "(Enterprise Memory component not selected)"
            ),
            None,
            test_case="TC-PRIVATE-AURORA-007",
        )

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(aurora_sanity_main))
