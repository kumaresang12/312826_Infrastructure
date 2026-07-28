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
import json                                        # noqa: E402  # pylint: disable=wrong-import-position
import math                                        # noqa: E402  # pylint: disable=wrong-import-position
import os                                          # noqa: E402  # pylint: disable=wrong-import-position
import time                                        # noqa: E402  # pylint: disable=wrong-import-position
import uuid                                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Any, Final                      # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError       # noqa: E402  # pylint: disable=wrong-import-position
from pymilvus import DataType, MilvusClient, MilvusException  # noqa: E402  # pylint: disable=wrong-import-position
from pymilvus import __version__ as milvus_version # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase        # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# Milvus client / db configuration - reads from environment variables with fallback defaults
MILVUS_ENDPOINT: Final[str] = os.getenv("MILVUS_ENDPOINT", "http://127.0.0.1:19530")
MILVUS_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("MILVUS_CONNECTION_TIMEOUT", "15"))
MILVUS_DB_NAME: Final[str] = os.getenv("MILVUS_DB_NAME", "default")

# Embedding provider for semantic vector search validation
MILVUS_EMBEDDING_ENDPOINT: Final[str] = os.getenv("MILVUS_EMBEDDING_ENDPOINT", os.getenv("LITELLM_ENDPOINT", "http://127.0.0.1:4000"))
MILVUS_EMBEDDING_API_KEY: Final[str] = os.getenv("MILVUS_EMBEDDING_API_KEY", os.getenv("LITELLM_API_KEY", "")).strip()
MILVUS_SEMANTIC_SEARCH_EMBEDDING_MODEL: Final[str] = os.getenv("MILVUS_SEMANTIC_SEARCH_EMBEDDING_MODEL", "").strip()
MILVUS_LOCAL_EMBEDDING_DIM: Final[int] = max(16, int(os.getenv("MILVUS_LOCAL_EMBEDDING_DIM", "64")))
MILVUS_EMBEDDING_STRICT: Final[bool] = os.getenv("MILVUS_EMBEDDING_STRICT", "false").strip().lower() == "true"
MILVUS_EMBEDDING_ENDPOINT_EXPLICIT: Final[str] = os.getenv("MILVUS_EMBEDDING_ENDPOINT", "").strip()
LITELLM_ENDPOINT_EXPLICIT: Final[str] = os.getenv("LITELLM_ENDPOINT", "").strip()
MILVUS_EMBEDDING_API_KEY_EXPLICIT: Final[str] = os.getenv("MILVUS_EMBEDDING_API_KEY", "").strip()
LITELLM_API_KEY_EXPLICIT: Final[str] = os.getenv("LITELLM_API_KEY", "").strip()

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
IS_PRODUCTION: Final[bool] = _base.is_production()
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
    """Execute an HTTP request with retry/backoff for transient transport failures.

    This helper wraps ``urllib.request.urlopen`` and retries when connections are
    dropped before a valid HTTP response is returned. Delay grows exponentially
    across attempts: ``delay * 2^(attempt-1)``.

    Args:
        req: Fully prepared urllib request (method, URL, headers, optional body).
        timeout: Socket timeout in seconds for each individual attempt.
        max_retries: Maximum number of total attempts including the first try.
        delay: Base delay in seconds used for exponential backoff.

    Returns:
        Successful HTTP response object from ``urlopen``.

    Raises:
        http.client.RemoteDisconnected: When all attempts fail with remote disconnects.
        ConnectionResetError: When all attempts fail with reset connections.
        ConnectionAbortedError: When all attempts fail with aborted connections.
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

    Args:
        test_case: Test-case identifier emitted in the aggregated sanity report.

    Returns:
        None. Result status is recorded through the shared ``results`` collector.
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


def _is_embedding_model_name(model_name: str) -> bool:
    """Determine whether a model identifier likely represents an embedding model.

    Args:
        model_name: Candidate model identifier from model-discovery responses.

    Returns:
        True when known embedding markers are present, otherwise False.
    """
    normalized = model_name.lower()
    markers = (
        "text-embedding",
        ".embed-",
        "cohere.embed-",
        "embeddings",
    )
    return any(marker in normalized for marker in markers)


def _resolve_embedding_model_for_semantic_check() -> str:
    """Resolve an embedding model for semantic checks.

    Priority:
      1. MILVUS_SEMANTIC_SEARCH_EMBEDDING_MODEL when explicitly set
      2. First embedding model discovered from /v1/models

    Args:
        None.

    Returns:
        Resolved embedding model identifier used for vector generation.

    Raises:
        ValueError: If model discovery fails or no embedding model is found.
        HTTPError: If the model endpoint returns an HTTP error.
        URLError: If the model endpoint is unreachable.
    """
    if MILVUS_SEMANTIC_SEARCH_EMBEDDING_MODEL:
        logger.debug(
            "Using configured semantic-search embedding model: %s",
            MILVUS_SEMANTIC_SEARCH_EMBEDDING_MODEL,
        )
        return MILVUS_SEMANTIC_SEARCH_EMBEDDING_MODEL

    models_url = f"{MILVUS_EMBEDDING_ENDPOINT.rstrip('/')}/v1/models"
    headers: dict[str, str] = {
        "Accept": "application/json",
        "Authorization": f"Bearer {MILVUS_EMBEDDING_API_KEY}",
    }

    req = Request(models_url, method="GET", headers=headers)
    with _urlopen_with_retry(req) as response:
        if response.status != 200:
            raise ValueError(f"/v1/models returned HTTP {response.status}")
        payload = json.loads(response.read().decode("utf-8"))

    model_entries = payload.get("data", []) if isinstance(payload, dict) else []
    for model_entry in model_entries:
        if not isinstance(model_entry, dict):
            continue
        model_id = model_entry.get("id")
        if isinstance(model_id, str) and _is_embedding_model_name(model_id):
            logger.debug("Resolved semantic-search embedding model from /v1/models: %s", model_id)
            return model_id

    raise ValueError("No embedding model found in /v1/models and MILVUS_SEMANTIC_SEARCH_EMBEDDING_MODEL is not set")


def _generate_embedding_vector(text: str, model_name: str) -> list[float]:
    """Generate a single embedding vector via the configured embeddings endpoint.

    Args:
        text: Input text to embed.
        model_name: Embedding model ID resolved for the semantic workflow.

    Returns:
        Dense embedding vector as a list of floats.

    Raises:
        ValueError: If the response status/shape is invalid or vector is empty.
        TypeError: If vector values are not numeric.
    """
    embeddings_url = f"{MILVUS_EMBEDDING_ENDPOINT.rstrip('/')}/v1/embeddings"
    payload = json.dumps({"model": model_name, "input": text}).encode("utf-8")
    headers: dict[str, str] = {
        "Content-Type": "application/json",
        "Authorization": f"Bearer {MILVUS_EMBEDDING_API_KEY}",
    }

    req = Request(embeddings_url, data=payload, headers=headers, method="POST")
    with _urlopen_with_retry(req) as response:
        if response.status != 200:
            raise ValueError(f"/v1/embeddings returned HTTP {response.status}")
        body = json.loads(response.read().decode("utf-8"))

    items = body.get("data", []) if isinstance(body, dict) else []
    if not isinstance(items, list) or not items or not isinstance(items[0], dict):
        raise ValueError("Embedding response contained no data items")

    vector = items[0].get("embedding")
    if not isinstance(vector, list) or not vector:
        raise ValueError("Embedding vector missing or empty")
    if not all(isinstance(value, (int, float)) for value in vector):
        raise TypeError("Embedding vector contains non-numeric values")

    return [float(value) for value in vector]


def _generate_local_embedding_vector(text: str, dim: int = MILVUS_LOCAL_EMBEDDING_DIM) -> list[float]:
    """Generate a deterministic local embedding vector from text.

    This fallback avoids external embedding dependencies in environments where
    MILVUS_EMBEDDING_API_KEY / LITELLM_API_KEY is not available.

    Args:
        text: Input text to embed.
        dim: Output vector dimensionality.

    Returns:
        Deterministic, L2-normalized vector representation of ``text``.
    """
    normalized_chars = [ch.lower() if ch.isalnum() else " " for ch in text]
    tokens = "".join(normalized_chars).split()

    vector = [0.0] * dim
    if not tokens:
        return vector

    for token in tokens:
        # Deterministic token hashing into a fixed-size vector space.
        acc = 0
        for ch in token:
            acc = (acc * 131 + ord(ch)) % 4294967291
        idx = acc % dim
        vector[idx] += 1.0

    norm = math.sqrt(sum(value * value for value in vector))
    if norm > 0.0:
        vector = [value / norm for value in vector]
    return vector


def _add_substep_passed(function_name: str, details: str, started_at: float, test_case: str) -> None:
    """Record a passed semantic-workflow sub-step with computed response time.

    Args:
        function_name: Human-readable step name displayed in the report.
        details: Diagnostic details attached to the test result.
        started_at: ``time.perf_counter()`` timestamp captured at step start.
        test_case: Test-case identifier for this sub-step.

    Returns:
        None.
    """
    response_time_ms: int = int((time.perf_counter() - started_at) * 1000)
    results.add_passed(function_name, details, response_time_ms, test_case=test_case)


def _add_substep_failed(function_name: str, details: str, started_at: float, test_case: str) -> None:
    """Record a failed semantic-workflow sub-step with computed response time.

    Args:
        function_name: Human-readable step name displayed in the report.
        details: Failure details attached to the test result.
        started_at: ``time.perf_counter()`` timestamp captured at step start.
        test_case: Test-case identifier for this sub-step.

    Returns:
        None.
    """
    response_time_ms: int = int((time.perf_counter() - started_at) * 1000)
    results.add_failed(function_name, details, response_time_ms, test_case=test_case)


def _query_records_by_ids(client: MilvusClient,
                          collection_name: str,
                          ids: list[int],
                          output_fields: list[str]) -> list[dict[str, Any]]:
    """Query records by primary-key IDs using fallback filter syntax variants.

    Some Milvus client/server combinations accept either ``id in [..]`` or
    ``id in (..)`` filter syntax. This helper tries both and normalizes the
    response to ``list[dict]``.

    Args:
        client: Active Milvus client instance.
        collection_name: Collection to query.
        ids: Primary-key values expected in the collection.
        output_fields: Fields to request in query output.

    Returns:
        List of result rows as dictionaries.

    Raises:
        ValueError: If all filter variants fail or response shape is unsupported.
    """
    expressions = [
        f"id in [{', '.join(str(item) for item in ids)}]",
        f"id in ({', '.join(str(item) for item in ids)})",
    ]

    last_error: Exception | None = None
    for expr in expressions:
        try:
            query_result = client.query(
                collection_name=collection_name,
                filter=expr,
                output_fields=output_fields,
            )
            if isinstance(query_result, list):
                return [item for item in query_result if isinstance(item, dict)]
            if isinstance(query_result, dict):
                data_items: Any = query_result.get("data")
                if isinstance(data_items, list):
                    return [item for item in data_items if isinstance(item, dict)]
            raise ValueError(f"Unsupported query result shape: {type(query_result).__name__}")
        except (MilvusException, TypeError, ValueError) as query_err:
            last_error = query_err

    raise ValueError(f"Failed to query records by ids with all expressions: {last_error}")


def _extract_top_hit(search_result: Any) -> Any:
    """Extract the first search hit from multiple known Milvus response shapes.

    Args:
        search_result: Raw return value of ``MilvusClient.search``.

    Returns:
        First hit object/dict when available, otherwise ``None``.
    """
    if not search_result:
        return None

    if isinstance(search_result, list):
        first_item = search_result[0]
        if isinstance(first_item, list):
            return first_item[0] if first_item else None
        if isinstance(first_item, dict):
            return first_item
        try:
            first_item_list = list(first_item)
        except TypeError:
            return None
        return first_item_list[0] if first_item_list else None

    if isinstance(search_result, dict):
        data_items = search_result.get("data")
        if isinstance(data_items, list) and data_items:
            return data_items[0]

    return None


def _milvus_semantic_step_11a_preflight(state: dict[str, Any], test_case: str = "TC-PRIVATE-MILVUS-011A") -> None:
    """11.1 Preflight: resolve embedding mode/model and generate all vectors.

    This step chooses remote embeddings when an API key is available, otherwise
    falls back to deterministic local embeddings. When remote embeddings are
    configured but temporarily unreachable, local fallback is used unless
    ``MILVUS_EMBEDDING_STRICT=true`` is set. It stores generated vectors and
    metadata in ``state`` for downstream sub-steps.

    Args:
        state: Shared mutable workflow state dictionary.
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    function_name: Final[str] = "Milvus Semantic 11.1 Preflight"
    started_at: float = time.perf_counter()

    if MILVUS_EMBEDDING_API_KEY_EXPLICIT:
        embedding_key_source = "MILVUS_EMBEDDING_API_KEY"
    elif LITELLM_API_KEY_EXPLICIT:
        embedding_key_source = "LITELLM_API_KEY"
    else:
        embedding_key_source = "none"

    if MILVUS_EMBEDDING_ENDPOINT_EXPLICIT:
        embedding_endpoint_source = "MILVUS_EMBEDDING_ENDPOINT"
    elif LITELLM_ENDPOINT_EXPLICIT:
        embedding_endpoint_source = "LITELLM_ENDPOINT"
    else:
        embedding_endpoint_source = "default"

    logger.info(
        "Semantic preflight decision context: key_present=%s (source=%s), strict=%s, endpoint=%s (source=%s), explicit_model=%s",
        bool(MILVUS_EMBEDDING_API_KEY),
        embedding_key_source,
        MILVUS_EMBEDDING_STRICT,
        MILVUS_EMBEDDING_ENDPOINT,
        embedding_endpoint_source,
        bool(MILVUS_SEMANTIC_SEARCH_EMBEDDING_MODEL),
    )

    try:
        if MILVUS_EMBEDDING_API_KEY:
            logger.info(
                "Semantic preflight decision: attempting remote embeddings because an embedding API key is configured (%s).",
                embedding_key_source,
            )
            try:
                embedding_model = _resolve_embedding_model_for_semantic_check()
                star_wars_vector = _generate_embedding_vector(state["star_wars_sentence"], embedding_model)
                moby_dick_vector = _generate_embedding_vector(state["moby_dick_sentence"], embedding_model)
                query_vector = _generate_embedding_vector(state["semantic_query_sentence"], embedding_model)
                vector_source = f"remote:{embedding_model}"
                logger.info(
                    "Semantic preflight decision outcome: remote embeddings selected (model=%s).",
                    embedding_model,
                )
            except (HTTPError, URLError, ValueError, TypeError, OSError) as remote_err:
                if MILVUS_EMBEDDING_STRICT:
                    logger.error(
                        "Remote embedding endpoint failed and MILVUS_EMBEDDING_STRICT=true; failing preflight without local fallback. "
                        "endpoint=%s; error=%s",
                        MILVUS_EMBEDDING_ENDPOINT,
                        remote_err,
                    )
                    raise
                embedding_model = f"local-hash-{MILVUS_LOCAL_EMBEDDING_DIM}d"
                star_wars_vector = _generate_local_embedding_vector(state["star_wars_sentence"])
                moby_dick_vector = _generate_local_embedding_vector(state["moby_dick_sentence"])
                query_vector = _generate_local_embedding_vector(state["semantic_query_sentence"])
                vector_source = f"local-fallback:{embedding_model}"
                logger.warning(
                    "Remote embedding endpoint unavailable (%s). Falling back to deterministic local embeddings (%s). "
                    "Set MILVUS_EMBEDDING_STRICT=true to fail instead.",
                    remote_err,
                    embedding_model,
                )
        else:
            embedding_model = f"local-hash-{MILVUS_LOCAL_EMBEDDING_DIM}d"
            star_wars_vector = _generate_local_embedding_vector(state["star_wars_sentence"])
            moby_dick_vector = _generate_local_embedding_vector(state["moby_dick_sentence"])
            query_vector = _generate_local_embedding_vector(state["semantic_query_sentence"])
            vector_source = f"local:{embedding_model}"
            logger.info(
                "Semantic preflight decision: using deterministic local embeddings because no embedding API key is configured.",
            )
            logger.warning(
                "MILVUS_EMBEDDING_API_KEY/LITELLM_API_KEY not set; using deterministic local embeddings (%s)",
                embedding_model,
            )

        state["embedding_model"] = embedding_model
        state["vector_source"] = vector_source
        state["star_wars_vector"] = star_wars_vector
        state["moby_dick_vector"] = moby_dick_vector
        state["query_vector"] = query_vector

        logger.debug("Semantic preflight resolved mode/model: %s / %s", vector_source, embedding_model)
        _add_substep_passed(
            function_name,
            f"vector_source={vector_source}; model={embedding_model}",
            started_at,
            test_case,
        )
    except HTTPError as e:
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        logger.error("--> %s preflight failed with HTTPError: %s", COMPONENT_NAME_FRIENDLY, e)
        logger.debug("Response details: %s", masked_body)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"embedding_endpoint={MILVUS_EMBEDDING_ENDPOINT}; HTTPError: {e}", started_at, test_case)
        raise
    except URLError as e:
        logger.error("--> %s preflight failed: %s", COMPONENT_NAME_FRIENDLY, e.reason)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"embedding_endpoint={MILVUS_EMBEDDING_ENDPOINT}; URLError: {e.reason}", started_at, test_case)
        raise
    except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError, OSError) as e:
        logger.error("--> %s preflight failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"endpoint={MILVUS_ENDPOINT}; {type(e).__name__}: {e}", started_at, test_case)
        raise


def _milvus_semantic_step_11b_dimension_consistency(state: dict[str, Any], test_case: str = "TC-PRIVATE-MILVUS-011B") -> None:
    """11.2 Validate that all generated vectors share the same dimension.

    Args:
        state: Shared mutable workflow state dictionary.
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    function_name: Final[str] = "Milvus Semantic 11.2 Dimension Consistency"
    started_at: float = time.perf_counter()

    try:
        star_wars_vector: list[float] = state["star_wars_vector"]
        moby_dick_vector: list[float] = state["moby_dick_vector"]
        query_vector: list[float] = state["query_vector"]

        vector_dim = len(star_wars_vector)
        if vector_dim <= 0:
            raise ValueError("Generated embedding dimension must be > 0")
        if len(moby_dick_vector) != vector_dim or len(query_vector) != vector_dim:
            raise ValueError("Embedding dimension mismatch between inserted vectors and query vector")

        state["vector_dim"] = vector_dim
        logger.debug("Semantic dimension consistency validated: dim=%d", vector_dim)
        _add_substep_passed(function_name, f"vector_dim={vector_dim}", started_at, test_case)
    except (ValueError, TypeError, KeyError) as e:
        logger.error("--> %s dimension consistency failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"endpoint={MILVUS_ENDPOINT}; {type(e).__name__}: {e}", started_at, test_case)
        raise


def _milvus_semantic_step_11c_collection_readiness(state: dict[str, Any], test_case: str = "TC-PRIVATE-MILVUS-011C") -> None:
    """11.3 Create, index, and load a temporary collection for the workflow.

    Args:
        state: Shared mutable workflow state dictionary.
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    function_name: Final[str] = "Milvus Semantic 11.3 Collection Readiness"
    started_at: float = time.perf_counter()

    try:
        client = MilvusClient(
            uri=MILVUS_ENDPOINT,
            timeout=MILVUS_CONNECTION_TIMEOUT,
            database=MILVUS_DB_NAME,
        )
        state["client"] = client

        schema = client.create_schema(auto_id=False, enable_dynamic_field=True)
        schema.add_field(field_name="id", datatype=DataType.INT64, is_primary=True)
        schema.add_field(field_name="embedding", datatype=DataType.FLOAT_VECTOR, dim=state["vector_dim"])

        index_params = client.prepare_index_params()
        index_params.add_index(field_name="embedding", index_type="AUTOINDEX", metric_type="COSINE")

        client.create_collection(
            collection_name=state["collection_name"],
            schema=schema,
            index_params=index_params,
        )

        collections = client.list_collections()
        if state["collection_name"] not in collections:
            raise ValueError(f"Collection '{state['collection_name']}' not found after creation")

        client.load_collection(collection_name=state["collection_name"])
        logger.debug("Collection readiness checks passed for '%s'", state["collection_name"])
        _add_substep_passed(function_name, f"collection={state['collection_name']}", started_at, test_case)
    except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError, KeyError) as e:
        logger.error("--> %s collection readiness failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"endpoint={MILVUS_ENDPOINT}; {type(e).__name__}: {e}", started_at, test_case)
        raise


def _milvus_semantic_step_11d_insert_durability(state: dict[str, Any], test_case: str = "TC-PRIVATE-MILVUS-011D") -> None:
    """11.4 Insert test rows and verify they become query-visible and durable.

    Args:
        state: Shared mutable workflow state dictionary.
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    function_name: Final[str] = "Milvus Semantic 11.4 Insert Durability"
    started_at: float = time.perf_counter()

    try:
        client: MilvusClient = state["client"]
        records = [
            {
                "id": state["star_wars_id"],
                "embedding": state["star_wars_vector"],
                "sentence": state["star_wars_sentence"],
            },
            {
                "id": state["moby_dick_id"],
                "embedding": state["moby_dick_vector"],
                "sentence": state["moby_dick_sentence"],
            },
        ]
        client.insert(collection_name=state["collection_name"], data=records)

        # Best-effort flush to reduce eventual-consistency timing gaps before query/search.
        if hasattr(client, "flush"):
            try:
                client.flush(collection_name=state["collection_name"])
            except (MilvusException, TypeError, ValueError) as flush_err:
                logger.debug("Flush not available/failed for '%s': %s", state["collection_name"], flush_err)

        expected_ids = [state["star_wars_id"], state["moby_dick_id"]]
        query_rows: list[dict[str, Any]] = []
        for attempt in range(1, 4):
            query_rows = _query_records_by_ids(
                client,
                state["collection_name"],
                expected_ids,
                output_fields=["id", "sentence"],
            )
            found_ids = {row.get("id") for row in query_rows}
            if all(expected_id in found_ids for expected_id in expected_ids):
                break
            logger.debug(
                "Insert durability attempt %d found ids=%s, expected=%s",
                attempt,
                sorted(value for value in found_ids if isinstance(value, int)),
                expected_ids,
            )
            if attempt < 3:
                time.sleep(1)

        found_ids = {row.get("id") for row in query_rows}
        if not all(expected_id in found_ids for expected_id in expected_ids):
            raise ValueError(f"Inserted rows not durable yet; found_ids={found_ids}, expected_ids={expected_ids}")

        logger.debug("Insert durability validated for '%s': %s", state["collection_name"], expected_ids)
        _add_substep_passed(function_name, f"collection={state['collection_name']}; ids={expected_ids}", started_at, test_case)
    except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError, KeyError) as e:
        logger.error("--> %s insert durability failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"endpoint={MILVUS_ENDPOINT}; {type(e).__name__}: {e}", started_at, test_case)
        raise


def _milvus_semantic_step_11e_semantic_top1(state: dict[str, Any], test_case: str = "TC-PRIVATE-MILVUS-011E") -> None:
    """11.5 Run a semantic top-1 search and validate expected best match.

    Args:
        state: Shared mutable workflow state dictionary.
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    function_name: Final[str] = "Milvus Semantic 11.5 Top-1"
    started_at: float = time.perf_counter()

    try:
        client: MilvusClient = state["client"]
        top_hit = None
        search_result = None

        for attempt in range(1, 4):
            search_result = client.search(
                collection_name=state["collection_name"],
                data=[state["query_vector"]],
                anns_field="embedding",
                search_params={"metric_type": "COSINE", "params": {}},
                limit=1,
                output_fields=["sentence"],
            )
            top_hit = _extract_top_hit(search_result)
            if top_hit is not None:
                break
            logger.debug("Milvus semantic top-1 attempt %d returned no hit", attempt)
            if attempt < 3:
                time.sleep(1)

        if top_hit is None:
            raise ValueError(
                f"Milvus top-1 search returned no hits after retries; shape={type(search_result).__name__}"
            )

        top_id = None
        top_sentence = ""
        top_score = None

        if isinstance(top_hit, dict):
            top_id = top_hit.get("id")
            entity = top_hit.get("entity")
            if isinstance(entity, dict):
                sentence_value = entity.get("sentence")
                if isinstance(sentence_value, str):
                    top_sentence = sentence_value
            if not top_sentence:
                sentence_value = top_hit.get("sentence")
                if isinstance(sentence_value, str):
                    top_sentence = sentence_value
            top_score = top_hit.get("distance", top_hit.get("score"))
        else:
            top_id = getattr(top_hit, "id", None)
            top_score = getattr(top_hit, "distance", getattr(top_hit, "score", None))
            entity = getattr(top_hit, "entity", None)
            if isinstance(entity, dict):
                sentence_value = entity.get("sentence")
                if isinstance(sentence_value, str):
                    top_sentence = sentence_value

        if top_id != state["star_wars_id"] or top_sentence != state["star_wars_sentence"]:
            raise ValueError(
                "Semantic search top-1 mismatch; "
                f"expected_id={state['star_wars_id']}, expected_sentence='{state['star_wars_sentence']}', "
                f"got_id={top_id}, got_sentence='{top_sentence}', score={top_score}"
            )

        state["top_score"] = top_score
        logger.debug(
            "Semantic query result: query=\"%s\" -> top1_id=%s, top1_sentence=\"%s\", top1_score=%s",
            state["semantic_query_sentence"],
            top_id,
            top_sentence,
            top_score,
        )
        _add_substep_passed(
            function_name,
            f"expected_vector_found; score={top_score}; model={state['embedding_model']}",
            started_at,
            test_case,
        )
    except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError, KeyError) as e:
        logger.error("--> %s semantic top-1 failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"endpoint={MILVUS_ENDPOINT}; {type(e).__name__}: {e}", started_at, test_case)
        raise


def _milvus_semantic_step_11f_scalar_query(state: dict[str, Any], test_case: str = "TC-PRIVATE-MILVUS-011F") -> None:
    """11.6 Validate scalar retrieval by querying inserted IDs and sentences.

    Args:
        state: Shared mutable workflow state dictionary.
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    function_name: Final[str] = "Milvus Semantic 11.6 Scalar Query"
    started_at: float = time.perf_counter()

    try:
        client: MilvusClient = state["client"]
        expected_map = {
            state["star_wars_id"]: state["star_wars_sentence"],
            state["moby_dick_id"]: state["moby_dick_sentence"],
        }
        query_rows = _query_records_by_ids(
            client,
            state["collection_name"],
            [state["star_wars_id"], state["moby_dick_id"]],
            output_fields=["id", "sentence"],
        )

        seen_map: dict[int, str] = {}
        for row in query_rows:
            row_id = row.get("id")
            sentence = row.get("sentence")
            if isinstance(row_id, int) and isinstance(sentence, str):
                seen_map[row_id] = sentence

        for expected_id, expected_sentence in expected_map.items():
            if seen_map.get(expected_id) != expected_sentence:
                raise ValueError(
                    "Scalar query mismatch; "
                    f"id={expected_id}, expected_sentence='{expected_sentence}', "
                    f"got_sentence='{seen_map.get(expected_id)}'"
                )

        _add_substep_passed(function_name, f"ids={sorted(expected_map.keys())}; rows={len(query_rows)}", started_at, test_case)
    except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError, KeyError) as e:
        logger.error("--> %s scalar query failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"endpoint={MILVUS_ENDPOINT}; {type(e).__name__}: {e}", started_at, test_case)
        raise


def _milvus_semantic_step_11g_cleanup(state: dict[str, Any], test_case: str = "TC-PRIVATE-MILVUS-011G") -> None:
    """11.7 Drop temporary collection and verify cleanup completion.

    Args:
        state: Shared mutable workflow state dictionary.
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    function_name: Final[str] = "Milvus Semantic 11.7 Cleanup"
    started_at: float = time.perf_counter()
    client: MilvusClient | None = state.get("client")

    if client is None:
        results.add_skipped(
            function_name,
            "Collection was not created; cleanup not required",
            test_case=test_case,
        )
        return

    try:
        collection_name = state["collection_name"]
        client.drop_collection(collection_name=collection_name)

        # Retry a few times to account for metadata propagation delay.
        for attempt in range(1, 4):
            collections = client.list_collections()
            if collection_name not in collections:
                _add_substep_passed(function_name, f"dropped_collection={collection_name}", started_at, test_case)
                return
            if attempt < 3:
                time.sleep(1)

        raise ValueError(f"Collection '{collection_name}' still present after drop")
    except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError, KeyError) as e:
        logger.error("--> %s cleanup failed with %s: %s", COMPONENT_NAME_FRIENDLY, type(e).__name__, e)
        logger.debug("Traceback details:", exc_info=True)
        _add_substep_failed(function_name, f"endpoint={MILVUS_ENDPOINT}; {type(e).__name__}: {e}", started_at, test_case)
        raise
    finally:
        client.close()
        logger.debug("%s client connection closed after semantic vector search check.", COMPONENT_NAME_FRIENDLY)
        state["client"] = None


def check_vector_workflow(test_case: str = "TC-PRIVATE-MILVUS-011") -> None:
    """Execute the end-to-end Milvus vector workflow using sub-steps 011A-011G.

    The workflow creates a temporary collection, inserts test vectors, validates
    semantic and scalar retrieval behavior, and performs guaranteed cleanup.

    Args:
        test_case: Parent test-case identifier used for aggregate reporting.

    Returns:
        None.
    """
    function_name: Final[str] = "Milvus Semantic Vector Search - overall"
    request_started_at: float = time.perf_counter()
    state: dict[str, Any] = {}

    test_case_token = test_case.lower().replace("-", "_")
    state["collection_name"] = f"riai_sanity_milvus_{test_case_token}_{int(time.time())}_{uuid.uuid4().hex[:8]}"
    state["star_wars_id"] = 1
    state["moby_dick_id"] = 2
    state["star_wars_sentence"] = "Obiwan told Luke: May the Force be with you."
    state["moby_dick_sentence"] = "Call me Ishmael."
    state["semantic_query_sentence"] = "What was told to Luke?"
    state["client"] = None

    logger.info(
        "===> [%s] Running Milvus semantic vector search at %s (collection=%s) <===",
        test_case,
        MILVUS_ENDPOINT,
        state["collection_name"],
    )

    semantic_failed = False
    try:
        _milvus_semantic_step_11a_preflight(state)
        _milvus_semantic_step_11b_dimension_consistency(state)
        _milvus_semantic_step_11c_collection_readiness(state)
        _milvus_semantic_step_11d_insert_durability(state)
        _milvus_semantic_step_11e_semantic_top1(state)
        _milvus_semantic_step_11f_scalar_query(state)
    except (HTTPError, URLError, MilvusException, ConnectionError, TimeoutError, ValueError, TypeError, OSError):
        semantic_failed = True
    finally:
        try:
            _milvus_semantic_step_11g_cleanup(state)
        except (MilvusException, ConnectionError, TimeoutError, ValueError, TypeError, OSError):
            semantic_failed = True

    response_time_ms: int = int((time.perf_counter() - request_started_at) * 1000)
    if semantic_failed:
        results.add_failed(
            function_name,
            "One or more semantic sub-steps failed (see TC-PRIVATE-MILVUS-011A..011G entries)",
            response_time_ms,
            test_case=test_case,
        )
    else:
        results.add_passed(
            function_name,
            f"substeps_completed=7; model={state.get('embedding_model')}; top1_score={state.get('top_score')}",
            response_time_ms,
            test_case=test_case,
        )


def check_streamingnode(test_case: str = "TC-PRIVATE-MILVUS-002") -> None:
    """Check the health of the Milvus streaming node via its HTTP health endpoint.

    Security note: Only connects to the configured internal endpoint.

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None. Pass/fail is recorded in the shared results collector.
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
        test_case: Test-case identifier for reporting.

    Security note: Only connects to the configured internal endpoint.

    Returns:
        None. Pass/fail is recorded in the shared results collector.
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
    """Check health/metrics endpoints for QueryNode.

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    _check_healthz_metrics("QueryNode", MILVUS_QUERYNODE_ENDPOINT, test_case)


def check_mixcoord(test_case: str = "TC-PRIVATE-MILVUS-004") -> None:
    """Check health/metrics endpoints for MixCoord.

    MixCoord is the unified coordinator role in newer Milvus deployments.

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    _check_healthz_metrics("MixCoord", MILVUS_MIXCOORD_ENDPOINT, test_case)


def check_datanode(test_case: str = "TC-PRIVATE-MILVUS-005") -> None:
    """Check health/metrics endpoints for DataNode.

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None.
    """
    _check_healthz_metrics("DataNode", MILVUS_DATANODE_ENDPOINT, test_case)


def check_etcd(test_case: str = "TC-PRIVATE-MILVUS-006") -> None:
    """Check the health of the etcd metadata store via its /health endpoint.

    Security note: Only connects to the configured internal endpoint.

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None.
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

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None.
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

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None.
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

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None.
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

    Args:
        test_case: Test-case identifier for reporting.

    Returns:
        None.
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
        12. Semantic vector search check with sub-steps:
            Preflight mode/model resolution
            Embedding dimension consistency
            Collection schema creation and readiness
            Vector insert durability
            Semantic top-1 validation
            Scalar query validation
            Cleanup post-check

    Args:
        None.

    Returns:
        None. Results are printed and exit status is handled by ``_base.execute``.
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

    # Step 12: Semantic vector workflow check (mutating; non-production only)
    if IS_PRODUCTION:
        logger.info("===> Skipping semantic vector workflow check (production/read-only mode) <===")
        results.add_skipped(
            "Milvus Semantic Vector Search - overall",
            f"ENVIRONMENT_TYPE={_base.ENVIRONMENT_TYPE}; production/read-only mode - semantic vector workflow mutation checks are disabled",
            test_case="TC-PRIVATE-MILVUS-011",
        )
    else:
        check_vector_workflow()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(milvus_sanity_main))
