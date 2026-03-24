"""Minimal LiteLLM sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally with Python 3.10+ and network access to the LiteLLM service,
   but also requires Kubernetes tooling/configuration (kubectl available on PATH and
   a valid kubeconfig/context), because SanityBase initializes KubernetesCommandHelpers at startup.

   LiteLLM exposes two services:
     - HTTP proxy API on port 4000/TCP  (health, model info, key info)
     - PostgreSQL backend on port 5432/TCP (litellm-postgresql)
"""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                          # noqa: E402  # pylint: disable=wrong-import-position
import os                                            # noqa: E402  # pylint: disable=wrong-import-position
import socket                                        # noqa: E402  # pylint: disable=wrong-import-position
import struct                                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                             # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request          # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError         # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data    # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# ---------------------------------------------------------------------------
# Configuration — all values read from environment variables with fallbacks
# ---------------------------------------------------------------------------

# LiteLLM HTTP proxy (port 4000)
LITELLM_ENDPOINT: Final[str] = os.getenv("LITELLM_ENDPOINT", "http://127.0.0.1:4000")
LITELLM_API_KEY: Final[str] = os.getenv("LITELLM_API_KEY", "")
LITELLM_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("LITELLM_CONNECTION_TIMEOUT", "15"))

# LiteLLM PostgreSQL backend (port 5432)
LITELLM_DB_HOST: Final[str] = os.getenv("LITELLM_DB_HOST", "127.0.0.1")
LITELLM_DB_PORT: Final[int] = int(os.getenv("LITELLM_DB_PORT", "5432"))
LITELLM_DB_NAME: Final[str] = os.getenv("LITELLM_DB_NAME", "litellm")
LITELLM_DB_USER: Final[str] = os.getenv("LITELLM_DB_USER", "")
LITELLM_DB_PASSWORD: Final[str] = os.getenv("LITELLM_DB_PASSWORD", "")

# Component name for logging and results
COMPONENT_NAME: Final[str] = "litellm"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, LITELLM_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


# ==========================================================================
# HTTP Proxy Checks (port 4000)
# ==========================================================================

def check_health() -> None:
    """Check LiteLLM health via its /health/liveliness endpoint.

    LiteLLM exposes /health/liveliness (returns HTTP 200 when the proxy is alive)
    and /health/readiness (returns HTTP 200 when models are ready).

    Security note: Only connects to the configured internal endpoint.
    No credentials are required for the health endpoints.
    """
    FUNCTION_NAME: Final[str] = "Health Check"

    liveliness_url: str = f"{LITELLM_ENDPOINT}/health/liveliness"
    readiness_url: str = f"{LITELLM_ENDPOINT}/health/readiness"

    logger.info("===> Checking %s health at %s <===", COMPONENT_NAME_FRIENDLY, liveliness_url)

    try:
        # Liveliness check
        req = Request(liveliness_url, method="GET")
        with urlopen(req, timeout=LITELLM_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            logger.debug("%s /health/liveliness responded with HTTP %d: %s", COMPONENT_NAME_FRIENDLY, status_code, body or "(empty)")

            if status_code != 200:
                logger.error("--> %s liveliness check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"liveliness check returned HTTP {status_code}")
                return

        # Readiness check
        logger.debug("Checking %s readiness at %s", COMPONENT_NAME_FRIENDLY, readiness_url)
        req = Request(readiness_url, method="GET")
        with urlopen(req, timeout=LITELLM_CONNECTION_TIMEOUT) as response:
            status_code = response.status
            body = response.read().decode("utf-8").strip()
            logger.debug("%s /health/readiness responded with HTTP %d: %s", COMPONENT_NAME_FRIENDLY, status_code, body or "(empty)")

            if status_code != 200:
                logger.error("--> %s readiness check returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"readiness check returned HTTP {status_code}")
                return

        logger.debug("--> %s health checks passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME, "liveliness=OK, readiness=OK")

    except HTTPError as e:
        logger.error("--> %s health check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s health check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError) as e:
        logger.error("--> %s health check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")


def check_models_endpoint() -> list[str]:
    """Query /v1/models (OpenAI-compatible) to verify the proxy serves model listings.

    Returns:
        List of discovered model IDs on success, empty list otherwise.

    Security note: Uses the API key if provided. Read-only operation.
    """
    FUNCTION_NAME: Final[str] = "Models Endpoint (/v1/models)"

    if not LITELLM_API_KEY:
        logger.info("===> Skipping /v1/models check (LITELLM_API_KEY not set) <===")
        results.add_skipped(FUNCTION_NAME, "LITELLM_API_KEY not set")
        return []

    models_url: str = f"{LITELLM_ENDPOINT}/v1/models"

    logger.info("===> Checking %s OpenAI-compatible models list at %s <===", COMPONENT_NAME_FRIENDLY, models_url)

    # Basic sanity check for API key format (not a guarantee of validity, but can catch common misconfigurations)
    if LITELLM_API_KEY.startswith("sk-"):
        logger.debug("LITELLM_API_KEY starts with 'sk-' prefix — compatible with recommended LiteLLM master key format")
    else:
        logger.warning("LITELLM_API_KEY does not start with the expected 'sk-' prefix — "
                        "this may cause authentication issues with the LiteLLM proxy; proceeding anyway")

    try:
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "Authorization": f"Bearer {LITELLM_API_KEY}",
        }

        req = Request(models_url, method="GET", headers=headers)
        with urlopen(req, timeout=LITELLM_CONNECTION_TIMEOUT) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                logger.error("--> %s /v1/models returned non-200 status: %d", COMPONENT_NAME_FRIENDLY, status_code)
                results.add_failed(FUNCTION_NAME, f"/v1/models returned HTTP {status_code}")
                return []

            data: dict = json.loads(body)
            model_list: list = data.get("data", [])
            ids: list[str] = [m.get("id", "unknown") for m in model_list]
            logger.debug("%s /v1/models returned %d model(s): %s", COMPONENT_NAME_FRIENDLY, len(model_list), ids)

        logger.debug("--> %s /v1/models check passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME, f"/v1/models returned {len(model_list)} model(s): {ids}")
        return ids

    except HTTPError as e:
        logger.error("--> %s /v1/models check failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"HTTPError: {e}")

    except URLError as e:
        logger.error("--> %s /v1/models check failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"URLError: {e.reason}")

    except (OSError, ValueError, json.JSONDecodeError) as e:
        logger.error("--> %s /v1/models check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {e}")

    return []


def check_chat_completions(available_models: list[str]) -> None:
    """Send a minimal /v1/chat/completions request to verify end-to-end LLM routing.

    Uses max_tokens=1 to keep cost and latency near zero. Each model from
    *available_models* (returned by check_models_endpoint) is tested in a loop.
    For each model, only the HTTP status and the presence of a choice in the
    response are validated.

    Args:
        available_models: Model IDs discovered by check_models_endpoint().
                          If empty, this check is skipped.

    Security note: Uses the API key if provided (LITELLM_API_KEY).
    Sends a single-token completion request; no user data is transmitted.
    """
    BASE_FUNCTION_NAME: Final[str] = "Chat Completions"

    if not LITELLM_API_KEY:
        logger.info("===> Skipping chat completions check (LITELLM_API_KEY not set) <===")
        results.add_skipped(BASE_FUNCTION_NAME, "LITELLM_API_KEY not set")
        return

    if not available_models:
        logger.info("===> Skipping chat completions check (no models available) <===")
        results.add_skipped(BASE_FUNCTION_NAME, "no models available from /v1/models")
        return

    chat_url: str = f"{LITELLM_ENDPOINT}/v1/chat/completions"

    for model_name in available_models:
        function_name: str = f"Chat Completions ['{model_name}']"

        logger.info("===> Checking %s chat completions at %s (model=%s) <===", COMPONENT_NAME_FRIENDLY, chat_url, model_name)

        payload: bytes = json.dumps({
            "model": model_name,
            "messages": [{"role": "user", "content": "ping"}],
            "max_tokens": 1,
        }).encode("utf-8")

        try:
            headers: dict[str, str] = {
                "Content-Type": "application/json",
                "Authorization": f"Bearer {LITELLM_API_KEY}"
            }

            req = Request(chat_url, data=payload, headers=headers, method="POST")
            with urlopen(req, timeout=LITELLM_CONNECTION_TIMEOUT) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8")

                if status_code != 200:
                    logger.error("--> %s /v1/chat/completions returned non-200 status for model '%s': %d", COMPONENT_NAME_FRIENDLY, model_name, status_code)
                    results.add_failed(function_name, f"/v1/chat/completions returned HTTP {status_code}")
                    continue

                data: dict = json.loads(body)
                choices: list = data.get("choices", [])
                used_model: str = data.get("model", "unknown")
                usage: dict = data.get("usage", {})
                logger.debug("%s /v1/chat/completions responded — requested model=%s, http status=%d, returned model=%s, choices=%d, usage=%s",
                             COMPONENT_NAME_FRIENDLY, model_name, status_code, used_model, len(choices), usage)

                if not choices:
                    results.add_failed(function_name, "response contained no choices")
                    continue

            logger.debug("--> %s chat completions check passed for model '%s'!", COMPONENT_NAME_FRIENDLY, model_name)
            results.add_passed(function_name, f"/v1/chat/completions returned model={used_model}, choices={len(choices)}")

        except HTTPError as e:
            logger.error("--> %s chat completions check failed for model '%s' with HTTPError: %s", COMPONENT_NAME_FRIENDLY, model_name, e)
            response_body = e.read().decode("utf-8") if e.fp else "No response body"
            masked_body = mask_sensitive_data(response_body)
            logger.debug("Response details: %s", masked_body)
            logger.debug("Traceback details:", exc_info=True)
            results.add_failed(function_name, f"HTTPError: {e}")

        except URLError as e:
            logger.error("--> %s chat completions check failed for model '%s': %s", COMPONENT_NAME_FRIENDLY, model_name, e.reason)
            logger.debug("Traceback details:", exc_info=True)
            results.add_failed(function_name, f"URLError: {e.reason}")

        except (OSError, ValueError, json.JSONDecodeError) as e:
            logger.error("--> %s chat completions check failed for model '%s' with %s: %s", COMPONENT_NAME_FRIENDLY, model_name, type(e).__name__, e)
            logger.debug("Traceback details:", exc_info=True)
            results.add_failed(function_name, f"{type(e).__name__}: {e}")


# ==========================================================================
# PostgreSQL Backend Checks (port 5432 — litellm-postgresql)
# ==========================================================================

def check_db_tcp_reachability() -> None:
    """Verify that the LiteLLM PostgreSQL backend is reachable via a raw TCP socket.

    This check requires no database credentials — it only confirms that a service
    is listening on the configured host:port and accepts TCP connections.

    Security note: Opens and immediately closes a TCP connection. No data is sent.
    """
    FUNCTION_NAME: Final[str] = "DB TCP Reachability"

    logger.info("===> Checking DB TCP reachability at %s:%d <===", LITELLM_DB_HOST, LITELLM_DB_PORT)

    try:
        with socket.create_connection((LITELLM_DB_HOST, LITELLM_DB_PORT), timeout=LITELLM_CONNECTION_TIMEOUT) as sock:
            peer: tuple = sock.getpeername()
            logger.debug("TCP connection established to %s:%d (peer: %s:%d)", LITELLM_DB_HOST, LITELLM_DB_PORT, peer[0], peer[1])

        logger.debug("--> DB TCP reachability check passed!")
        results.add_passed(FUNCTION_NAME, f"connected to {LITELLM_DB_HOST}:{LITELLM_DB_PORT}")

    except socket.timeout:
        logger.error("--> TCP connection to %s:%d timed out after %ds", LITELLM_DB_HOST, LITELLM_DB_PORT, LITELLM_CONNECTION_TIMEOUT)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"connection timed out after {LITELLM_CONNECTION_TIMEOUT}s")

    except OSError as e:
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> DB TCP reachability check failed: %s", error_msg)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {error_msg}")


def check_db_ssl_probe() -> None:
    """Verify that the service behind the TCP port speaks PostgreSQL protocol.

    Sends the PostgreSQL SSLRequest message (8 bytes) and reads the server's
    single-byte response: 'S' (SSL supported) or 'N' (SSL not supported).
    Either response confirms the service is a PostgreSQL-compatible server.

    Security note: Only sends the standard SSLRequest startup packet. No
    authentication data is transmitted.
    """
    FUNCTION_NAME: Final[str] = "DB PostgreSQL SSL Probe"

    # PostgreSQL SSLRequest: 8-byte message (length=8, code=80877103)
    ssl_request: bytes = struct.pack("!II", 8, 80877103)

    logger.info("===> Sending PostgreSQL SSL probe to %s:%d <===", LITELLM_DB_HOST, LITELLM_DB_PORT)

    try:
        with socket.create_connection((LITELLM_DB_HOST, LITELLM_DB_PORT), timeout=LITELLM_CONNECTION_TIMEOUT) as sock:
            sock.sendall(ssl_request)
            response: bytes = sock.recv(1)

            if not response:
                logger.error("--> PostgreSQL SSL probe: server closed connection without response")
                results.add_failed(FUNCTION_NAME, "server closed connection without response")
                return

            reply_char: str = response.decode("ascii", errors="replace")

            if reply_char == "S":
                logger.debug("PostgreSQL server responded with 'S' (SSL supported)")
            elif reply_char == "N":
                logger.debug("PostgreSQL server responded with 'N' (SSL not supported)")
            else:
                logger.warning("Unexpected SSL probe response byte: 0x%02X ('%s')", response[0], reply_char)
                results.add_failed(FUNCTION_NAME, f"unexpected response byte: 0x{response[0]:02X}")
                return

        logger.debug("--> PostgreSQL SSL probe passed! Service is a PostgreSQL-compatible server.")
        results.add_passed(FUNCTION_NAME, f"server responded with '{reply_char}' (SSL {'supported' if reply_char == 'S' else 'not supported'})")

    except socket.timeout:
        logger.error("--> PostgreSQL SSL probe timed out after %ds", LITELLM_CONNECTION_TIMEOUT)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"timed out after {LITELLM_CONNECTION_TIMEOUT}s")

    except OSError as e:
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> PostgreSQL SSL probe failed: %s", error_msg)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {error_msg}")


def check_db_connection() -> None:
    """Connect to the LiteLLM PostgreSQL backend and run basic queries.

    This check requires valid credentials (LITELLM_DB_USER / LITELLM_DB_PASSWORD).
    If credentials are not configured, this check is skipped gracefully.

    Security note: Connects using configured credentials. Connection is closed
    in the finally block to prevent resource leakage.
    """
    FUNCTION_NAME: Final[str] = "DB Connection"

    if not LITELLM_DB_USER or not LITELLM_DB_PASSWORD:
        logger.info("===> Skipping DB connection check (LITELLM_DB_USER / LITELLM_DB_PASSWORD not set) <===")
        results.add_skipped(FUNCTION_NAME, "LITELLM_DB_USER / LITELLM_DB_PASSWORD not set")
        return

    logger.info("===> Checking %s DB connection at %s:%d/%s <===", COMPONENT_NAME_FRIENDLY, LITELLM_DB_HOST, LITELLM_DB_PORT, LITELLM_DB_NAME)

    # psycopg2 is imported locally to avoid hard dependency when only HTTP checks are needed
    try:
        import psycopg2                                      # pylint: disable=import-outside-toplevel
        from psycopg2 import OperationalError, DatabaseError  # pylint: disable=import-outside-toplevel
    except ImportError:
        logger.warning("psycopg2 not installed — skipping DB connection check")
        results.add_skipped(FUNCTION_NAME, "psycopg2 not installed")
        return

    connection = None

    try:
        logger.debug("psycopg2 version: %s", psycopg2.__version__)  # type: ignore[attr-defined]

        connection = psycopg2.connect(
            host=LITELLM_DB_HOST,
            port=LITELLM_DB_PORT,
            dbname=LITELLM_DB_NAME,
            user=LITELLM_DB_USER,
            password=LITELLM_DB_PASSWORD,
            connect_timeout=LITELLM_CONNECTION_TIMEOUT,
            sslmode="prefer",
        )

        logger.debug("Connected to %s DB at %s:%d/%s", COMPONENT_NAME_FRIENDLY, LITELLM_DB_HOST, LITELLM_DB_PORT, LITELLM_DB_NAME)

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
            logger.debug("Current database: %s, user: %s, server: %s:%s", db_info[0], db_info[1], db_info[2], db_info[3])

        logger.debug("--> %s DB connection check passed!", COMPONENT_NAME_FRIENDLY)
        results.add_passed(FUNCTION_NAME)

    except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as e:
        error_msg = mask_sensitive_data(str(e))
        logger.error("--> %s DB connection check failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, error_msg)
        logger.debug("Traceback details:", exc_info=True)
        results.add_failed(FUNCTION_NAME, f"{type(e).__name__}: {error_msg}")

    finally:
        if connection is not None:
            logger.debug("%s DB connection cleanup.", COMPONENT_NAME_FRIENDLY)
            connection.close()
            logger.debug("%s database connection closed.", COMPONENT_NAME_FRIENDLY)


# ==========================================================================
# Main entry point
# ==========================================================================

def litellm_sanity_main() -> None:
    """Main function for the LiteLLM sanity script.

    Steps:
        1. Health check — /health/liveliness + /health/readiness  (no credentials)
        2. Models list  — /v1/models (OpenAI-compatible)           (API key if provided)
        3. Chat test   — /v1/chat/completions (max_tokens=1)      (requires models from step 2)
        4. DB TCP reachability check                               (no credentials)
        5. DB PostgreSQL SSL protocol probe                        (no credentials)
        6. DB connection and query check                           (requires DB credentials)

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()

    # --- HTTP proxy checks (port 4000) ---
    # Step 1: Health check (liveliness + readiness)
    check_health()

    # Step 2: Discover available models
    available_models: list[str] = check_models_endpoint()

    # Step 3: Chat completions (lightweight end-to-end LLM routing test, uses first model)
    check_chat_completions(available_models)

    # --- PostgreSQL backend checks (port 5432) ---
    # Step 4: TCP reachability (credential-free)
    check_db_tcp_reachability()

    # Step 5: PostgreSQL SSL probe (credential-free)
    check_db_ssl_probe()

    # Step 6: Full DB connection (skipped if no credentials)
    check_db_connection()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(litellm_sanity_main))
