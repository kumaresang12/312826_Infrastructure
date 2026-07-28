"""Minimal Redis sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally standalone with Python 3.10+ and a network connection to the Redis server.

   Redis does not expose an HTTP API, so this script uses raw TCP socket
   commands (the Redis wire protocol) to verify availability.
"""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import os                                       # noqa: E402  # pylint: disable=wrong-import-position
import socket                                   # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                   # noqa: E402  # pylint: disable=wrong-import-position
import uuid                                     # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final, Optional              # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Redis configuration — reads from environment variables with fallback defaults
# Redis typically runs on port 6379/TCP
REDIS_HOST: Final[str] = os.getenv("REDIS_HOST", "127.0.0.1")
REDIS_PORT: Final[int] = int(os.getenv("REDIS_PORT", "6379"))
REDIS_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("REDIS_CONNECTION_TIMEOUT", "15"))
REDIS_PASSWORD: Final[str] = os.getenv("REDIS_PASSWORD", "")  # Empty string if not set; treated as no password

# Endpoint string for context logging
REDIS_ENDPOINT: Final[str] = os.getenv("REDIS_ENDPOINT", f"{REDIS_HOST}:{REDIS_PORT}")

# Component name for logging and results
COMPONENT_NAME: Final[str] = "redis"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, REDIS_ENDPOINT)
IS_PRODUCTION: Final[bool] = _base.is_production()
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


def _send_redis_command(sock: socket.socket, *args: str) -> str:
    """Helper function: Send a RESP command to Redis and return the raw response.

    Uses the Redis RESP (REdis Serialization Protocol) format:
    *<number of arguments>\\r\\n$<length of arg>\\r\\n<arg>\\r\\n...

    :param sock: Connected TCP socket to Redis
    :param args: Command parts (e.g., "PING", or "AUTH", "<password>")

    :return: Decoded response string from Redis
    """
    # Build RESP command
    cmd_parts = [f"*{len(args)}\r\n"]
    for arg in args:
        cmd_parts.append(f"${len(arg)}\r\n{arg}\r\n")
    cmd = "".join(cmd_parts)

    sock.sendall(cmd.encode("utf-8"))

    # Read response (up to 4KB should be more than enough for simple commands)
    response = sock.recv(4096).decode("utf-8").strip()
    return response


def _parse_bulk_string(response: str) -> Optional[str]:
    """Parse a Redis bulk-string response.

    Expected formats:
      - "$<len>\\r\\n<value>"  -> returns <value>
      - "$-1" (nil)            -> returns None
    """
    if response.startswith("$-1"):
        return None

    if not response.startswith("$"):
        return None

    lines = response.splitlines()
    if len(lines) < 2:
        return None

    return lines[1]


def _parse_integer_response(response: str) -> Optional[int]:
    """Parse a Redis integer response like ":1"."""
    if not response.startswith(":"):
        return None

    try:
        return int(response[1:])
    except ValueError:
        return None


def _connect_to_redis() -> Optional[socket.socket]:
    """Helper function: Establish a TCP connection to the Redis server.

    :return: Connected socket on success, or None on failure
    """
    try:
        sock = socket.create_connection(
            (REDIS_HOST, REDIS_PORT),
            timeout=REDIS_CONNECTION_TIMEOUT,
        )
        logger.debug("TCP connection established to %s:%d", REDIS_HOST, REDIS_PORT)
        return sock
    except (OSError, socket.error) as e:
        logger.error(
            "--> %s TCP connection to %s:%d failed: %s",
            COMPONENT_NAME_FRIENDLY,
            REDIS_HOST,
            REDIS_PORT,
            e,
        )
        logger.debug("Traceback details:", exc_info=True)
        return None


def check_connectivity(test_case: str = "TC-PRIVATE-REDIS-001") -> Optional[socket.socket]:
    """Check basic TCP connectivity to the Redis server.

    Opens a TCP socket to REDIS_HOST:REDIS_PORT. If REDIS_PASSWORD
    is set, authenticates via the AUTH command before returning.

    :return: Authenticated socket on success, or None on failure
    """
    function_name = "Connectivity Check"
    logger.info(
        "===> Checking %s connectivity at %s:%d <===",
        COMPONENT_NAME_FRIENDLY,
        REDIS_HOST,
        REDIS_PORT,
    )
    request_started_at: float = perf_counter()

    sock: Optional[socket.socket] = _connect_to_redis()
    if sock is None:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={REDIS_HOST}:{REDIS_PORT}; TCP connection failed",
            response_time_ms,
            test_case=test_case,
        )
        return None

    # Authenticate only if REDIS_PASSWORD is a non-empty, non-whitespace string
    redis_pwd_is_valid: bool = bool(REDIS_PASSWORD and REDIS_PASSWORD.strip())

    if redis_pwd_is_valid:
        logger.debug("REDIS_PASSWORD is set; sending AUTH command")
        try:
            response = _send_redis_command(sock, "AUTH", REDIS_PASSWORD)
            if not response.startswith("+OK"):
                logger.error(
                    "--> %s AUTH command failed: %s",
                    COMPONENT_NAME_FRIENDLY,
                    response,
                )
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    function_name,
                    f"endpoint={REDIS_HOST}:{REDIS_PORT}; AUTH failed: {response}",
                    response_time_ms,
                    test_case=test_case,
                )
                sock.close()
                return None
            logger.debug("%s AUTH succeeded", COMPONENT_NAME_FRIENDLY)
        except (OSError, socket.error) as e:
            logger.error("--> %s AUTH command error: %s", COMPONENT_NAME_FRIENDLY, e)
            logger.debug("Traceback details:", exc_info=True)
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            results.add_failed(
                function_name,
                f"endpoint={REDIS_HOST}:{REDIS_PORT}; AUTH error: {e}",
                response_time_ms,
                test_case=test_case,
            )
            sock.close()
            return None
    else:
        logger.info("===> Skipping AUTH connection check (REDIS_PASSWORD not set) <===")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_skipped(
            function_name,
            f"endpoint={REDIS_HOST}:{REDIS_PORT}; REDIS_PASSWORD not set - AUTH skipped",
            response_time_ms,
            test_case=test_case,
        )
        return sock

    response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
    logger.debug("--> %s connectivity check passed! TCP connection and AUTH succeeded (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
    results.add_passed(
        function_name,
        f"endpoint={REDIS_HOST}:{REDIS_PORT}; TCP connection and AUTH succeeded",
        response_time_ms,
        test_case=test_case,
    )
    return sock


def check_ping(sock: socket.socket, test_case: str = "TC-PRIVATE-REDIS-002") -> bool:
    """Issue a Redis PING command and verify PONG response.

    :param sock: Connected (and authenticated) socket to Redis

    :return: True if PING/PONG succeeds, False otherwise
    """
    function_name = "PING Check"
    logger.info("===> Sending %s PING command <===", COMPONENT_NAME_FRIENDLY)
    request_started_at: float = perf_counter()

    try:
        response = _send_redis_command(sock, "PING")
        logger.debug("%s PING response: %s", COMPONENT_NAME_FRIENDLY, response)

        if response.startswith("+PONG"):
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            logger.debug("--> %s PING check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
            results.add_passed(
                function_name,
                f"endpoint={REDIS_HOST}:{REDIS_PORT}; PING returned PONG",
                response_time_ms,
                test_case=test_case,
            )
            return True

        if response.startswith("-NOAUTH"):
            msg = f"{function_name}: Redis requires authentication but REDIS_PASSWORD is not set"
            logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, msg)
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            results.add_failed(function_name, msg, response_time_ms, test_case=test_case)
            return False

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.error(
            "--> %s PING returned unexpected response: %s (Response time: %d ms)",
            COMPONENT_NAME_FRIENDLY,
            response,
            response_time_ms,
        )
        results.add_failed(
            function_name,
            f"endpoint={REDIS_HOST}:{REDIS_PORT}; unexpected PING response: {response}",
            response_time_ms,
            test_case=test_case,
        )
        return False

    except (OSError, socket.error) as e:
        logger.error("--> %s PING check failed: %s", COMPONENT_NAME_FRIENDLY, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={REDIS_HOST}:{REDIS_PORT}; {type(e).__name__}: {e}",
            response_time_ms,
            test_case=test_case,
        )
        return False


def check_info(sock: socket.socket, test_case: str = "TC-PRIVATE-REDIS-003") -> bool:
    """Retrieve basic Redis server info via the INFO server command.

    Logs redis_version and uptime_in_seconds for diagnostic visibility.

    :param sock: Connected (and authenticated) socket to Redis

    :return: True if INFO command succeeds, False otherwise
    """
    function_name = "INFO Check"
    logger.info("===> Retrieving %s server info <===", COMPONENT_NAME_FRIENDLY)
    request_started_at: float = perf_counter()

    try:
        response = _send_redis_command(sock, "INFO", "server")

        if response.startswith("-NOAUTH"):
            msg = f"{function_name}: Redis requires authentication but REDIS_PASSWORD is not set"
            logger.error("--> %s %s", COMPONENT_NAME_FRIENDLY, msg)
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            results.add_failed(function_name, msg, response_time_ms, test_case=test_case)
            return False

        if response.startswith("-"):
            logger.error(
                "--> %s INFO command returned error: %s",
                COMPONENT_NAME_FRIENDLY,
                response,
            )
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            results.add_failed(
                function_name,
                f"endpoint={REDIS_HOST}:{REDIS_PORT}; INFO error: {response}",
                response_time_ms,
                test_case=test_case,
            )
            return False


        # Parse key=value pairs from the bulk response
        redis_version = "unknown"
        uptime_seconds = "unknown"
        for line in response.splitlines():
            if line.startswith("redis_version:"):
                redis_version = line.split(":", 1)[1].strip()
            elif line.startswith("uptime_in_seconds:"):
                uptime_seconds = line.split(":", 1)[1].strip()

        logger.debug(
            "%s server info: version=%s, uptime=%ss",
            COMPONENT_NAME_FRIENDLY,
            redis_version,
            uptime_seconds,
        )
    
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        logger.debug("--> %s INFO check passed (Response time: %d ms)!", COMPONENT_NAME_FRIENDLY, response_time_ms)
        results.add_passed(
            function_name,
            f"endpoint={REDIS_HOST}:{REDIS_PORT}; redis_version={redis_version}; uptime_in_seconds={uptime_seconds}",
            response_time_ms,
            test_case=test_case,
        )
        return True

    except (OSError, socket.error) as e:
        logger.error("--> %s INFO check failed: %s", COMPONENT_NAME_FRIENDLY, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={REDIS_HOST}:{REDIS_PORT}; {type(e).__name__}: {e}",
            response_time_ms,
            test_case=test_case,
        )
        return False


def check_write_read_delete(
    sock: socket.socket,
    test_case: str = "TC-PRIVATE-REDIS-004",
    *,
    run_id: str | None = None,
    key_prefix: str = "riai:sanity:redis",
    created_resources: list[dict[str, str]] | None = None,
    cleanup_manifest: list[dict[str, str]] | None = None,
) -> bool:
    """Perform a reversible Redis write/read/delete verification.

    Flow:
      1. SET a temporary key with TTL
      2. GET the value and verify exact match
      3. DEL the key
      4. GET again and verify key is gone
    """
    function_name = "SET/GET/DEL Check"
    correlation_id = (run_id or uuid.uuid4().hex).strip()
    normalized_prefix = key_prefix.strip().strip(":")
    if not correlation_id or not normalized_prefix:
        results.add_failed(
            "SET/GET/DEL Check",
            "run_id and strict Redis key prefix are required",
            test_case=test_case,
        )
        return False
    key = f"{normalized_prefix}:{test_case}:{correlation_id}"
    value = f"ok-{uuid.uuid4().hex[:12]}"
    ttl_seconds = "300"

    logger.info(
        "===> [%s] Running %s write/read/delete check at %s:%d (key=%s, ttl=%ss) <===",
        test_case,
        COMPONENT_NAME_FRIENDLY,
        REDIS_HOST,
        REDIS_PORT,
        key,
        ttl_seconds,
    )
    request_started_at: float = perf_counter()
    mutation_attempted = False

    try:
        existing_response = _send_redis_command(sock, "GET", key)
        if _parse_bulk_string(existing_response) is not None:
            results.add_failed(
                function_name,
                f"Refusing to overwrite pre-existing key={key}",
                int((perf_counter() - request_started_at) * 1000),
                test_case=test_case,
            )
            return False
        mutation_attempted = True
        if created_resources is not None:
            created_resources.append({
                "type": "redis_key",
                "name": key,
                "run_id": correlation_id,
            })
        set_response = _send_redis_command(sock, "SET", key, value, "EX", ttl_seconds)
        if not set_response.startswith("+OK"):
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            results.add_failed(
                function_name,
                f"SET failed for key={key}; response={set_response}",
                response_time_ms,
                test_case=test_case,
            )
            return False
        get_response = _send_redis_command(sock, "GET", key)
        retrieved_value = _parse_bulk_string(get_response)
        if retrieved_value != value:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            results.add_failed(
                function_name,
                f"GET mismatch for key={key}; expected={value}; got={retrieved_value}",
                response_time_ms,
                test_case=test_case,
            )
            return False

        del_response = _send_redis_command(sock, "DEL", key)
        deleted_count = _parse_integer_response(del_response)
        if deleted_count != 1:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            results.add_failed(
                function_name,
                f"DEL failed for key={key}; expected deleted_count=1; got={del_response}",
                response_time_ms,
                test_case=test_case,
            )
            return False

        verify_delete_response = _send_redis_command(sock, "GET", key)
        if _parse_bulk_string(verify_delete_response) is not None:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            results.add_failed(
                function_name,
                f"Post-delete verification failed for key={key}; response={verify_delete_response}",
                response_time_ms,
                test_case=test_case,
            )
            return False

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_passed(
            function_name,
            f"Temporary key lifecycle validated (set/get/del) for key={key}",
            response_time_ms,
            test_case=test_case,
        )
        return True

    except (OSError, socket.error) as e:
        logger.error("--> %s SET/GET/DEL check failed: %s", COMPONENT_NAME_FRIENDLY, e)
        logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        results.add_failed(
            function_name,
            f"endpoint={REDIS_HOST}:{REDIS_PORT}; {type(e).__name__}: {e}",
            response_time_ms,
            test_case=test_case,
        )
        return False
    finally:
        # A failed/ambiguous SET response can still leave the key behind.
        if mutation_attempted:
            cleanup_verified = False
            try:
                _send_redis_command(sock, "DEL", key)
                verify_response = _send_redis_command(sock, "GET", key)
                if _parse_bulk_string(verify_response) is not None:
                    raise ValueError("key still present after cleanup DEL")
                cleanup_verified = True
            except (OSError, socket.error, ValueError) as cleanup_error:
                response_time_ms = int(
                    (perf_counter() - request_started_at) * 1000)
                results.add_failed(
                    function_name,
                    f"cleanup failed for run-owned key={key}; "
                    f"{type(cleanup_error).__name__}: {cleanup_error}",
                    response_time_ms,
                    test_case=test_case,
                )
            finally:
                if cleanup_manifest is not None:
                    cleanup_manifest.append({
                        "type": "redis_key",
                        "name": key,
                        "run_id": correlation_id,
                        "absence_verified": str(cleanup_verified).lower(),
                    })


def redis_sanity_main() -> None:
    """Main function for the Redis sanity script.

    Steps:
        1. Check TCP connectivity (and AUTH if password is set)
        2. Send PING and verify PONG response
        3. Retrieve server INFO for version and uptime
        4. Perform reversible SET/GET/DEL validation (non-production only)
    """
    # Context information for summary logs
    _base.context_info()

    # Step 1: Connectivity check (+ optional AUTH)
    sock = check_connectivity()
    if sock is None:
        results.print_results()
        return

    try:
        # Step 2: PING/PONG check
        check_ping(sock)

        # Step 3: INFO server check
        check_info(sock)

        # Step 4: Reversible write/read/delete check (mutating; non-production only)
        if IS_PRODUCTION:
            results.add_skipped(
                "SET/GET/DEL Check",
                "Skipped in production mode (read-only): only non-mutating Redis checks are executed",
                None,
                test_case="TC-PRIVATE-REDIS-004",
            )
        else:
            check_write_read_delete(sock)
    finally:
        sock.close()
        logger.debug("Socket to %s:%d closed", REDIS_HOST, REDIS_PORT)

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(redis_sanity_main))
