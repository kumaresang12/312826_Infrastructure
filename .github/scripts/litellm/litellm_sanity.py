"""Minimal LiteLLM sanity script
   Part of the 'All AWS Check Availability Workflow' GitHub Actions workflow.
   Debugging: Can be run locally with Python 3.10+ and network access to the LiteLLM service,
   but also requires Kubernetes tooling/configuration (kubectl available on PATH and
   a valid kubeconfig/context), because SanityBase initializes KubernetesCommandHelpers at startup.

     LiteLLM exposes an HTTP proxy service and can optionally expose an internal PostgreSQL service:
         - HTTP proxy API on port 4000/TCP (health, model info, key info)
         - Internal PostgreSQL backend on port 5432/TCP (litellm-postgresql)

     Current default expectation: internal PostgreSQL should NOT be reachable,
     because LiteLLM is configured to use Aurora PostgreSQL externally.
"""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import base64                                        # noqa: E402  # pylint: disable=wrong-import-position
import json                                          # noqa: E402  # pylint: disable=wrong-import-position
import random                                        # noqa: E402  # pylint: disable=wrong-import-position
import logging                                       # noqa: E402  # pylint: disable=wrong-import-position
import os                                            # noqa: E402  # pylint: disable=wrong-import-position
import re                                            # noqa: E402  # pylint: disable=wrong-import-position
import socket                                        # noqa: E402  # pylint: disable=wrong-import-position
import struct                                        # noqa: E402  # pylint: disable=wrong-import-position
from urllib.parse import urlparse                    # noqa: E402  # pylint: disable=wrong-import-position
from enum import Enum                                # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Final                             # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request          # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError         # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data    # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# ---------------------------------------------------------------------------
# Configuration — all values read from environment variables with fallbacks
# ---------------------------------------------------------------------------

# LiteLLM HTTP proxy (port 4000)
LITELLM_ENDPOINT: Final[str] = os.getenv("LITELLM_ENDPOINT", "http://127.0.0.1:4000")
LITELLM_API_KEY: Final[str] = os.getenv("LITELLM_API_KEY", "sk-<not-set>")  # Use a placeholder to avoid accidental exposure of real keys in logs

# Timeout for control-plane callouts (health, model info, key info), typically faster than model-generation endpoints.
LITELLM_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("LITELLM_CONNECTION_TIMEOUT", "30"))

# Timeout for model-generation callouts (chat/embeddings/images/auto-routing), typically slower than control-plane endpoints.
LITELLM_LLM_RESPONSE_TIMEOUT: Final[int] = int(os.getenv("LITELLM_LLM_RESPONSE_TIMEOUT", "300"))

# Maximum number of retry attempts for model checks when a timeout error occurs.
LITELLM_MODEL_CHECK_MAX_RETRIES: Final[int] = int(os.getenv("LITELLM_MODEL_CHECK_MAX_RETRIES", "3"))

# Slow-response warning thresholds by model type (seconds).
LITELLM_CHAT_RESPONSE_WARN_THRESHOLD_SECONDS: Final[int] = int(os.getenv("LITELLM_CHAT_RESPONSE_WARN_THRESHOLD_SECONDS", "30"))
LITELLM_EMBEDDING_RESPONSE_WARN_THRESHOLD_SECONDS: Final[int] = int(os.getenv("LITELLM_EMBEDDING_RESPONSE_WARN_THRESHOLD_SECONDS", "30"))
LITELLM_IMAGE_RESPONSE_WARN_THRESHOLD_SECONDS: Final[int] = int(os.getenv("LITELLM_IMAGE_RESPONSE_WARN_THRESHOLD_SECONDS", "45"))
LITELLM_AUDIO_RESPONSE_WARN_THRESHOLD_SECONDS: Final[int] = int(os.getenv("LITELLM_AUDIO_RESPONSE_WARN_THRESHOLD_SECONDS", "30"))

LITELLM_CHAT_MAX_TOKENS_DEFAULT: Final[int] = int(os.getenv("LITELLM_CHAT_MAX_TOKENS_DEFAULT", "1"))
# GPT-5 models may require a higher max_tokens value to respond to even a simple "ping" message, depending on their configuration.
LITELLM_CHAT_MAX_TOKENS_GPT5: Final[int] = int(os.getenv("LITELLM_CHAT_MAX_TOKENS_GPT5", "8"))
LITELLM_COMPLEXITY_ROUTER_MODEL: Final[str] = os.getenv("LITELLM_COMPLEXITY_ROUTER_MODEL", "auto")
LITELLM_COMPLEXITY_TEST_MAX_TOKENS: Final[int] = int(os.getenv("LITELLM_COMPLEXITY_TEST_MAX_TOKENS", "1024"))
LITELLM_AUDIO_EXPECTED_TEXT_DEFAULT: Final[str] = os.getenv("LITELLM_AUDIO_EXPECTED_TEXT_DEFAULT", "good day").strip()
LITELLM_AUDIO_TEST_FILE: Final[str] = os.getenv(
    "LITELLM_AUDIO_TEST_FILE",
    str(Path(__file__).resolve().parent / "test_content" / "test_audio_content_(Hello).mp3"),
)

# LiteLLM PostgreSQL backend (port 5432)
LITELLM_DB_HOST: Final[str] = os.getenv("LITELLM_DB_HOST", "127.0.0.1")
LITELLM_DB_PORT: Final[int] = int(os.getenv("LITELLM_DB_PORT", "5432"))
LITELLM_DB_NAME: Final[str] = os.getenv("LITELLM_DB_NAME", "litellm")
LITELLM_DB_USER: Final[str] = os.getenv("LITELLM_DB_USER", "")
LITELLM_DB_PASSWORD: Final[str] = os.getenv("LITELLM_DB_PASSWORD", "")
LITELLM_INTERNAL_DB_EXPECT_REACHABLE: Final[bool] = os.getenv("LITELLM_INTERNAL_DB_EXPECT_REACHABLE", "false").strip().lower() == "true"

# Maximum bytes to read when downloading a provider-returned image URL (guards against oversized downloads)
_MAX_IMAGE_DOWNLOAD_BYTES: Final[int] = 5 * 1024 * 1024  # 5 MB

# Component name for logging and results
COMPONENT_NAME: Final[str] = "litellm"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, LITELLM_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results


# ==========================================================================
# Helper functions and classes
# ==========================================================================
class ModelType(Enum):
    """Broad model-capability category used to route sanity checks to the correct endpoint."""
    CHAT = "chat"
    EMBEDDING = "embedding"
    IMAGING = "imaging"
    AUDIO = "audio"


def _classify_model(model_name: str) -> ModelType:
    """Classify a model name into a broad capability category.

    Classification is based on well-known name patterns and is intentionally
    conservative: when no recognised marker is found the model is assumed to be
    a CHAT model so that unclassified models are still exercised via
    /v1/chat/completions.
    """
    normalized_model_name = model_name.lower()

    _EMBEDDING_MARKERS = (
        "text-embedding",
        ".embed-",
        "-embed-",
        "embed-text",
        "cohere.embed-",
        "embeddings",
    )
    _IMAGING_MARKERS = (
        "dall-e",
        "dalle",
        "-image",
        "stability",
        "stable-diffusion",
        "sdxl",
        "imagen",
        "flux",
        "titan-image",
        "midjourney",
    )
    _AUDIO_MARKERS = (
        "whisper",
        "transcrib",
        "speech-to-text",
        "stt",
    )

    if any(marker in normalized_model_name for marker in _EMBEDDING_MARKERS):
        return ModelType.EMBEDDING
    if any(marker in normalized_model_name for marker in _IMAGING_MARKERS):
        return ModelType.IMAGING
    if any(marker in normalized_model_name for marker in _AUDIO_MARKERS):
        return ModelType.AUDIO
    return ModelType.CHAT


# ==========================================================================
# HTTP Proxy Checks (port 4000)
# ==========================================================================

def check_public_model_hub_info(
    litellm_endpoint: str = LITELLM_ENDPOINT,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-LITELLM-001",
) -> None:
    """Validate LiteLLM public model hub info endpoint payload contract."""
    function_name: Final[str] = f"{component_name_friendly} [Public Model Hub Info]"
    expected_docs_title: Final[str] = "LiteLLM API"
    version_pattern: Final[re.Pattern[str]] = re.compile(r"^\d+\.\d+\.\d+$")

    litellm_public_model_hub_info_url: str = f"{litellm_endpoint}/public/model_hub/info"

    run_logger.info(
        "===> [%s] Checking %s public model hub info at %s <===",
        test_case,
        component_name_friendly,
        litellm_public_model_hub_info_url,
    )
    request_started_at: float = perf_counter()

    try:
        req = Request(litellm_public_model_hub_info_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={litellm_public_model_hub_info_url}; "
                    f"expected HTTP 200, got HTTP {status_code}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        payload: dict = json.loads(body)
        required_keys: list[str] = [
            "docs_title",
            "custom_docs_description",
            "litellm_version",
            "useful_links",
        ]
        missing_keys = [key for key in required_keys if key not in payload]
        if missing_keys:
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={litellm_public_model_hub_info_url}; "
                    f"missing required keys: {missing_keys}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        if payload.get("docs_title") != expected_docs_title:
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={litellm_public_model_hub_info_url}; "
                    f"unexpected docs_title: {payload.get('docs_title')}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        if payload.get("custom_docs_description") is not None:
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={litellm_public_model_hub_info_url}; "
                    "custom_docs_description must be null"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        if payload.get("useful_links") != {}:
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={litellm_public_model_hub_info_url}; "
                    f"unexpected useful_links: {payload.get('useful_links')}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        litellm_version = str(payload.get("litellm_version", ""))
        if not version_pattern.match(litellm_version):
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={litellm_public_model_hub_info_url}; "
                    f"litellm_version does not match pattern x.y.z: {litellm_version}"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        run_logger.debug("--> %s LiteLLM public model hub info endpoint check passed (LiteLLM Version='%s'; Response time: %d ms)!",
                         component_name_friendly, litellm_version, response_time_ms)
        run_results.add_passed(function_name, f"endpoint={litellm_public_model_hub_info_url}; LiteLLM Version='{litellm_version}', HTTP status={status_code}", response_time_ms, test_case=test_case)

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s public model hub info check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            function_name,
            f"endpoint={litellm_public_model_hub_info_url}; HTTPError: {e}",
            response_time_ms,
            test_case=test_case,
        )

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s public model hub info check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            function_name,
            f"endpoint={litellm_public_model_hub_info_url}; URLError: {e.reason}",
            response_time_ms,
            test_case=test_case,
        )

    except (OSError, ValueError, json.JSONDecodeError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s public model hub info check failed with %s: %s", component_name_friendly, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            function_name,
            f"endpoint={litellm_public_model_hub_info_url}; {type(e).__name__}: {e}",
            response_time_ms,
            test_case=test_case,
        )


def check_health(
    litellm_endpoint: str = LITELLM_ENDPOINT,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-LITELLM-002",
) -> None:
    """Check LiteLLM health via its /health/liveliness endpoint.

    LiteLLM exposes /health/liveliness (returns HTTP 200 when the proxy is alive)
    and /health/readiness (returns HTTP 200 when models are ready).

    Security note: Only connects to the configured internal endpoint.
    No credentials are required for the health endpoints.
    """
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [Health Check]"

    liveliness_url: str = f"{litellm_endpoint}/health/liveliness"
    readiness_url: str = f"{litellm_endpoint}/health/readiness"

    run_logger.info(
        "===> [%s] Checking %s health at %s <===",
        test_case,
        component_name_friendly,
        liveliness_url,
    )
    request_started_at: float = perf_counter()

    try:
        # Liveliness check
        req = Request(liveliness_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8").strip()
            run_logger.debug("%s /health/liveliness responded with HTTP %d: %s", component_name_friendly, status_code, body or "(empty)")

            if status_code != 200:
                run_logger.error("--> %s liveliness check returned non-200 status: %d", component_name_friendly, status_code)
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={liveliness_url}; liveliness check returned HTTP {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

        # Readiness check
        run_logger.debug("Checking %s readiness at %s", component_name_friendly, readiness_url)
        req = Request(readiness_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code = response.status
            body = response.read().decode("utf-8").strip()
            run_logger.debug("%s /health/readiness responded with HTTP %d: %s", component_name_friendly, status_code, body or "(empty)")

            if status_code != 200:
                run_logger.error("--> %s readiness check returned non-200 status: %d", component_name_friendly, status_code)
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                run_results.add_failed(
                    FUNCTION_NAME,
                    f"endpoint={readiness_url}; readiness check returned HTTP {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug("--> %s health checks passed (Response time: %d ms)!", component_name_friendly, response_time_ms)
            run_results.add_passed(
                FUNCTION_NAME,
                f"liveliness_endpoint={liveliness_url}; readiness_endpoint={readiness_url}",
                response_time_ms,
                test_case=test_case,
            )

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s health check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"liveliness_endpoint={liveliness_url}; readiness_endpoint={readiness_url}; HTTPError: {e}",
            response_time_ms,
            test_case=test_case,
        )

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s health check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"liveliness_endpoint={liveliness_url}; readiness_endpoint={readiness_url}; URLError: {e.reason}",
            response_time_ms,
            test_case=test_case,
        )

    except (OSError, ValueError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s health check failed with %s: %s", component_name_friendly, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            FUNCTION_NAME,
            f"liveliness_endpoint={liveliness_url}; readiness_endpoint={readiness_url}; {type(e).__name__}: {e}",
            response_time_ms,
            test_case=test_case,
        )


def check_auth_required_endpoint_reachability(
    endpoint_url: str,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PUB-LITELLM-003",
) -> None:
    """Validate a LiteLLM protected endpoint is reachable and requires authentication (HTTP 401)."""
    function_name: Final[str] = f"{component_name_friendly} [Connectivity Check]"

    run_logger.info(
        "===> [%s] Checking %s connectivity at %s (expecting HTTP 401) <===",
        test_case,
        component_name_friendly,
        endpoint_url,
    )
    request_started_at: float = perf_counter()

    try:
        req = Request(endpoint_url, method="GET")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        # NOTE: urllib.request.urlopen raises HTTPError for 401 responses, which is handled in the except block below.
        # If we receive a 200 here, it means the endpoint is publicly accessible without authentication, which is a
        # security issue.
        if status_code == 200:
            run_results.add_failed(
                function_name,
                (
                    f"endpoint={endpoint_url}; expected HTTP 401, got HTTP 200 "
                    "(security breach: protected endpoint is publicly accessible)"
                ),
                response_time_ms,
                test_case=test_case,
            )
            return

        run_results.add_failed(
            function_name,
            f"endpoint={endpoint_url}; expected HTTP 401, got HTTP {status_code}",
            response_time_ms,
            test_case=test_case,
        )

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)

        if e.code == 401:
            run_results.add_passed(
                function_name,
                f"endpoint={endpoint_url}, HTTP status={e.code}",
                response_time_ms,
                test_case=test_case,
            )
            return

        # NOTE: HTTPError is only raised for non-2xx responses; a 200 status will not reach this branch.
        run_results.add_failed(
            function_name,
            f"endpoint={endpoint_url}; expected HTTP 401, got HTTPError {e.code}: {e}",
            response_time_ms,
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_results.add_failed(
            function_name,
            f"endpoint={endpoint_url}; URLError: {e.reason}",
            response_time_ms,
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)

    except (OSError, ValueError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_results.add_failed(
            function_name,
            f"endpoint={endpoint_url}; {type(e).__name__}: {e}",
            response_time_ms,
            test_case=test_case,
        )
        run_logger.debug("Traceback details:", exc_info=True)


def check_models_endpoint(
        litellm_endpoint: str = LITELLM_ENDPOINT,
        litellm_api_key: str = LITELLM_API_KEY,
        timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
        component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
        run_logger: logging.Logger = logger,
        run_results: TestResult = results,
        test_case: str = "TC-AUTH-LITELLM-003",
    ) -> list[str]:
    """Query /v1/models (OpenAI-compatible) to verify the proxy serves model listings.

    Returns:
        List of discovered model IDs on success, empty list otherwise.

    Security note: Uses the API key if provided. Read-only operation.
    """
    models_url: str = f"{litellm_endpoint}/v1/models"
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [Models Endpoint (/v1/models)]"
    request_started_at: float = perf_counter()

    if not litellm_api_key:
        run_logger.info("===> Skipping /v1/models check (LITELLM_API_KEY not set) <===")
        run_results.add_skipped(FUNCTION_NAME, f"endpoint={models_url}; LITELLM_API_KEY not set", None, test_case=test_case)
        return []

    run_logger.info("===> Checking %s OpenAI-compatible models list at %s <===", component_name_friendly, models_url)

    # Basic sanity check for API key format (not a guarantee of validity, but can catch common misconfigurations)
    if litellm_api_key.startswith("sk-"):
        run_logger.debug("LITELLM_API_KEY starts with 'sk-' prefix — compatible with recommended LiteLLM master key format")
    else:
        run_logger.warning("LITELLM_API_KEY does not start with the expected 'sk-' prefix — "
                        "this may cause authentication issues with the LiteLLM proxy; proceeding anyway")

    try:
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "Authorization": f"Bearer {litellm_api_key}",
        }

        req = Request(models_url, method="GET", headers=headers)
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

            if status_code != 200:
                run_logger.error("--> %s /v1/models returned non-200 status: %d", component_name_friendly, status_code)
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                run_results.add_failed(FUNCTION_NAME, f"endpoint={models_url}; /v1/models returned HTTP {status_code}", response_time_ms, test_case=test_case)
                return []

            data: dict = json.loads(body)
            model_list: list = data.get("data", [])
            ids: list[str] = [m.get("id", "unknown") for m in model_list]
            run_logger.debug("%s /v1/models returned %d model(s): %s", component_name_friendly, len(model_list), ids)

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.debug("--> %s /v1/models check passed (Response time: %d ms)!", component_name_friendly, response_time_ms)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={models_url}; /v1/models returned {len(model_list)} model(s): {ids}", response_time_ms, test_case=test_case)
        return ids

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s /v1/models check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={models_url}; HTTPError: {e}", response_time_ms, test_case=test_case)

    except URLError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s /v1/models check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={models_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s /v1/models check failed with %s: %s", component_name_friendly, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={models_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)

    return []


def check_runtime_complexity_config_discovery(
    litellm_endpoint: str = LITELLM_ENDPOINT,
    litellm_api_key: str = LITELLM_API_KEY,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-AUTH-LITELLM-005",
) -> dict[str, dict[str, str]]:
    """Discover runtime complexity config and extract tier model names and IDs.

    This check calls /v1/model/info, parses the response payload,
    and extracts SIMPLE/MEDIUM/COMPLEX/REASONING tier model names from the "auto" model's
    litellm_params.complexity_router_config.tiers block. For each tier model name,
    it also resolves model_info.id from the same /v1/model/info payload.

    Returns:
        A dict keyed by tier name (SIMPLE/MEDIUM/COMPLEX/REASONING). Each value contains:
            - model_name: Routed model name configured for the tier.
            - model_id: Resolved model_info.id for that model when available,
              or an empty string if not present in the payload.

        Returns {} when API access is unavailable, parsing fails, or required tiers
        are missing.
    """
    function_name: Final[str] = f"{component_name_friendly} [Runtime Complexity Config Discovery]"

    if not litellm_api_key:
        run_logger.info("===> Skipping runtime complexity config discovery (LITELLM_API_KEY not set) <===")
        run_results.add_skipped(
            function_name,
            "LITELLM_API_KEY not set",
            None,
            test_case=test_case,
        )
        return {}

    path = "/v1/model/info"

    run_logger.info(
        "===> [%s] Discovering runtime complexity config from \"%s\" <===",
        test_case,
        path,
    )

    endpoint_succeeded = False
    endpoint_attempt_summary = ""
    extracted_tiers: dict[str, dict[str, str]] = {}
    url = f"{litellm_endpoint.rstrip('/')}/{path.lstrip('/')}"
    request_started_at: float = perf_counter()

    try:
        headers: dict[str, str] = {
            "Accept": "application/json",
            "Authorization": f"Bearer {litellm_api_key}",
        }
        req = Request(url, method="GET", headers=headers)
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        endpoint_attempt_summary = f"{path}:HTTP {status_code}"

        if status_code != 200:
            run_logger.debug("Runtime config endpoint %s returned HTTP %d", url, status_code)
        else:
            endpoint_succeeded = True

            try:
                parsed_payload = json.loads(body)
            except (ValueError, json.JSONDecodeError):
                parsed_payload = None

            run_logger.debug(
                "Runtime config endpoint succeeded: endpoint=%s, response_time_ms=%d",
                url,
                response_time_ms,
            )

            if isinstance(parsed_payload, dict):
                model_entries = parsed_payload.get("data", [])
            else:
                model_entries = []

            if isinstance(model_entries, list):
                # Pass 1: build complete model_name -> model_id mapping first.
                model_id_by_name: dict[str, str] = {}
                for item in model_entries:
                    if not isinstance(item, dict):
                        continue

                    model_name = item.get("model_name")
                    model_info = item.get("model_info", {})
                    model_id = model_info.get("id") if isinstance(model_info, dict) else None
                    if isinstance(model_name, str) and isinstance(model_id, str):
                        model_id_by_name[model_name] = model_id
                        run_logger.debug(
                            "Runtime model mapping from %s: %s -> %s",
                            path,
                            model_name,
                            model_id,
                        )

                # Pass 2: locate the router model entry and extract configured tiers.
                configured_router_model = LITELLM_COMPLEXITY_ROUTER_MODEL.strip()
                router_model_candidates: list[str] = []
                if configured_router_model:
                    router_model_candidates.append(configured_router_model)
                if "auto" not in router_model_candidates:
                    router_model_candidates.append("auto")

                router_item = None
                for item in model_entries:
                    if not isinstance(item, dict):
                        continue
                    model_name = item.get("model_name")
                    if isinstance(model_name, str) and model_name in router_model_candidates:
                        router_item = item
                        if model_name != configured_router_model:
                            run_logger.debug(
                                "Runtime router model '%s' not found; using fallback '%s' from %s",
                                configured_router_model if configured_router_model else "<empty>",
                                model_name,
                                path,
                            )
                        break

                if isinstance(router_item, dict):
                    litellm_params = router_item.get("litellm_params", {})
                    if isinstance(litellm_params, dict):
                        complexity_router_config = litellm_params.get("complexity_router_config", {})
                        if isinstance(complexity_router_config, dict):
                            tiers = complexity_router_config.get("tiers", {})
                            if isinstance(tiers, dict):
                                simple_model = tiers.get("SIMPLE")
                                medium_model = tiers.get("MEDIUM")
                                complex_model = tiers.get("COMPLEX")
                                reasoning_model = tiers.get("REASONING")
                                if isinstance(simple_model, str):
                                    extracted_tiers["SIMPLE"] = {
                                        "model_name": simple_model,
                                        "model_id": model_id_by_name.get(simple_model, ""),
                                    }
                                if isinstance(medium_model, str):
                                    extracted_tiers["MEDIUM"] = {
                                        "model_name": medium_model,
                                        "model_id": model_id_by_name.get(medium_model, ""),
                                    }
                                if isinstance(complex_model, str):
                                    extracted_tiers["COMPLEX"] = {
                                        "model_name": complex_model,
                                        "model_id": model_id_by_name.get(complex_model, ""),
                                    }
                                if isinstance(reasoning_model, str):
                                    extracted_tiers["REASONING"] = {
                                        "model_name": reasoning_model,
                                        "model_id": model_id_by_name.get(reasoning_model, ""),
                                    }

                                run_logger.debug(
                                    "Runtime tier id mapping from %s: SIMPLE=%s, MEDIUM=%s, COMPLEX=%s, REASONING=%s",
                                    path,
                                    extracted_tiers.get("SIMPLE", {}).get("model_id", "unknown"),
                                    extracted_tiers.get("MEDIUM", {}).get("model_id", "unknown"),
                                    extracted_tiers.get("COMPLEX", {}).get("model_id", "unknown"),
                                    extracted_tiers.get("REASONING", {}).get("model_id", "unknown"),
                                )

                                run_logger.info(
                                    "Extracted runtime complexity tier models from %s: SIMPLE=%s, MEDIUM=%s, COMPLEX=%s, REASONING=%s",
                                    path,
                                    simple_model,
                                    medium_model,
                                    complex_model,
                                    reasoning_model,
                                )

    except HTTPError as e:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        endpoint_attempt_summary = f"{path}:HTTPError {getattr(e, 'code', 'unknown')}"
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        run_logger.debug(
            "Runtime config endpoint failed with HTTPError: endpoint=%s, response_time_ms=%d, error=%s, body=%s",
            url,
            response_time_ms,
            e,
            mask_sensitive_data(response_body),
        )

    except URLError as e:
        endpoint_attempt_summary = f"{path}:URLError"
        run_logger.debug("Runtime config endpoint failed with URLError: endpoint=%s, reason=%s", url, e.reason)

    except (OSError, ValueError) as e:
        endpoint_attempt_summary = f"{path}:{type(e).__name__}"
        run_logger.debug("Runtime config endpoint failed: endpoint=%s, error=%s: %s", url, type(e).__name__, e)

    if endpoint_succeeded:
        tiers_model_name_only = {
            tier: tier_data.get("model_name", "unknown")
            for tier, tier_data in extracted_tiers.items()
            if isinstance(tier_data, dict)
        }
        details = (
            f"successful_endpoint={path}; "
            f"tiers={tiers_model_name_only if tiers_model_name_only else 'none'}"
        )
        run_logger.debug("Runtime complexity discovery attempt summary: %s", endpoint_attempt_summary)
        required_tiers = {"SIMPLE", "MEDIUM", "COMPLEX"}
        
        if required_tiers.issubset(extracted_tiers.keys()):
            run_results.add_passed(function_name, details, None, test_case=test_case)
            return extracted_tiers

        run_results.add_failed(
            function_name,
            f"Missing required tiers SIMPLE/MEDIUM/COMPLEX in runtime config; {details}",
            None,
            test_case=test_case,
        )
        return {}

    run_results.add_warned(
        function_name,
        f"Runtime config endpoint did not return HTTP 200; attempt={endpoint_attempt_summary or 'unknown'}",
        None,
        test_case=test_case,
    )
    return {}


def check_auto_routing_complexity_prompts(
    expected_tiers: dict[str, dict[str, str]],
    litellm_endpoint: str = LITELLM_ENDPOINT,
    litellm_api_key: str = LITELLM_API_KEY,
    timeout_seconds: int = LITELLM_LLM_RESPONSE_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case_prefix: str = "TC-AUTH-LITELLM-006",
) -> None:
    """Validate strict auto-router tier mapping with one prompt per complexity tier.

    For each tier prompt, the function calls /v1/chat/completions with model=auto,
    extracts the effective routed model and routed model_id, and compares the actual
    route against the expected tier mapping discovered from /v1/model/info.

    Matching rules:
        - Pass if model name matches expected tier model name, or
        - Pass if model_id matches expected tier model_id.

    Fallback handling:
        - If model_id is missing, resolution falls back to model-name extraction.
        - If model_id is present but cannot be resolved to one of the discovered
          tier models, model-name extraction is used and diagnostics are logged.

    Result details include model_id_match to keep routing diagnostics concise.
    """
    chat_url: str = f"{litellm_endpoint}/v1/chat/completions"

    if not litellm_api_key:
        run_results.add_skipped(
            f"{component_name_friendly} [Auto Routing Complexity Prompts]",
            "LITELLM_API_KEY not set",
            None,
            test_case=f"{test_case_prefix}",
        )
        return

    if not expected_tiers:
        run_results.add_skipped(
            f"{component_name_friendly} [Auto Routing Complexity Prompts]",
            "Expected tier mapping unavailable from runtime config",
            None,
            test_case=f"{test_case_prefix}",
        )
        return

    ############################################################################
    # Define one prompt per complexity tier for testing auto-routing behavior. #
    ############################################################################
    tier_prompts: list[tuple[str, str, str]] = [
        (
            "SIMPLE",
            # Working prompt for SIMPLE tier: a short, straightforward question that should be routed to the simplest model.
            #"What is the capital of France?",
            "What is a REST API?",
            f"{test_case_prefix}.1"
        ),
        (
            "MEDIUM",
            # Working prompt for MEDIUM tier: a moderately complex question that requires some reasoning or explanation.
            "What are the main HTTP status codes? Which ones indicate client errors vs server errors? When should an API return a 202 instead of a 200?",
            #"Write a Python function to read a CSV file and return rows where the 'status' column equals 'active'.",
            #"Analyze the pros and cons of GraphQL vs REST for a mobile API.",
            f"{test_case_prefix}.2",
        ),
        (
            "COMPLEX",
            # Not working prompt for COMPLEX tier: a complex, multi-step task that requires reasoning, design, or code generation.
            "Design a microservices architecture for an e-commerce checkout service. Include the async event flow using Kafka, the database schema for orders, and a TypeScript class for the OrderService with methods for create, update, and rollback.",
            #"Explain how TLS 1.3 handshake works at the packet level, including the cryptographic key exchange and certificate chain validation. Then compare it to mTLS and explain when to use each in a zero-trust Kubernetes cluster.",
            f"{test_case_prefix}.3",
        ),
        (
            "REASONING",
            # Working prompt for REASONING tier: a complex reasoning task that requires multi-step analysis and decision-making.
            "Think step by step: analyze the tradeoffs of using a CRDT vs an OT algorithm for conflict resolution in a real-time collaborative editor. Reason through consistency, latency, and implementation complexity, then recommend one approach.",
            f"{test_case_prefix}.4",
        ),
    ]

    model_name_by_id: dict[str, str] = {
        tier_data["model_id"]: tier_data["model_name"]
        for tier_data in expected_tiers.values()
        if isinstance(tier_data, dict)
        and isinstance(tier_data.get("model_id"), str)
        and tier_data.get("model_id")
        and isinstance(tier_data.get("model_name"), str)
    }

    # Run one prompt per tier and validate the routed model against the expected tier mapping.
    for tier, prompt, test_case in tier_prompts:
        function_name = f"{component_name_friendly} [Auto Routing Complexity '{tier}']"
        expected_tier = expected_tiers.get(tier, {})
        expected_model = expected_tier.get("model_name") if isinstance(expected_tier, dict) else None
        expected_model_id = expected_tier.get("model_id") if isinstance(expected_tier, dict) else None

        run_logger.info(
            "===> [%s] Checking strict auto-routing for tier=%s at %s (router_model=%s; expected_model=%s; expected_model_id=%s) <===",
            test_case,
            tier,
            chat_url,
            LITELLM_COMPLEXITY_ROUTER_MODEL,
            expected_model if expected_model else "unknown",
            expected_model_id if expected_model_id else "unknown",
        )

        if not expected_model:
            run_results.add_failed(
                function_name,
                f"Missing expected model for tier '{tier}' in runtime mapping: {expected_tiers}",
                None,
                test_case=test_case,
            )
            continue

        request_payload = {
            "model": LITELLM_COMPLEXITY_ROUTER_MODEL,
            "messages": [{"role": "user", "content": prompt}],
            "max_tokens": LITELLM_COMPLEXITY_TEST_MAX_TOKENS,
        }
        payload = json.dumps(request_payload).encode("utf-8")

        request_started_at: float = perf_counter()

        try:
            headers: dict[str, str] = {
                "Content-Type": "application/json",
                "Authorization": f"Bearer {litellm_api_key}",
            }
            req = Request(chat_url, data=payload, headers=headers, method="POST")
            with urlopen(req, timeout=timeout_seconds) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8")
                response_headers: dict[str, str] = {
                    str(key).lower(): str(value)
                    for key, value in response.headers.items()
                }
            masked_response_body = mask_sensitive_data(body)

            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            if status_code != 200:
                run_logger.debug(
                    "Auto routing request failed for tier=%s: non-200 response from %s (HTTP %d)",
                    tier,
                    chat_url,
                    status_code,
                )
                run_logger.debug("LiteLLM response body: %s", masked_response_body)
                run_results.add_failed(
                    function_name,
                    f"endpoint={chat_url}; expected HTTP 200, got HTTP {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                continue

            data: dict = json.loads(body)
            choices: list = data.get("choices", [])

            # Extract the routed model name from the response payload.
            used_model, used_model_source = _extract_used_model_from_chat_response(
                data,
                response_headers,
            )

            # Extract the routed model_id from the response payload and headers.
            used_model_id, used_model_id_source = _extract_used_model_id_from_chat_response(
                data,
                response_headers,
            )

            # Validate that the response contains at least one choice
            if not choices:
                run_logger.debug(
                    "Auto routing request failed for tier=%s: response contained no choices", tier
                )
                run_logger.debug("LiteLLM response body: %s", masked_response_body)
                run_logger.debug(
                    "LiteLLM response headers: %s",
                    mask_sensitive_data(json.dumps(response_headers, ensure_ascii=True)),
                )
                run_results.add_failed(
                    function_name,
                    f"endpoint={chat_url}; response contained no choices",
                    response_time_ms,
                    test_case=test_case,
                )
                continue

            # Validate that the response contains a model field
            if not used_model:
                run_logger.debug(
                    "Auto routing request failed for tier=%s: response missing model field", tier
                )
                run_logger.debug("LiteLLM response body: %s", masked_response_body)
                run_logger.debug(
                    "LiteLLM response headers: %s",
                    mask_sensitive_data(json.dumps(response_headers, ensure_ascii=True)),
                )
                run_results.add_failed(
                    function_name,
                    f"endpoint={chat_url}; response missing 'model'",
                    response_time_ms,
                    test_case=test_case,
                )
                continue

            run_logger.debug(
                "Auto routing used-model extraction for tier=%s: used_model=%s (source=%s); used_model_id=%s (source=%s)",
                tier,
                used_model,
                used_model_source,
                used_model_id if used_model_id else "unknown",
                used_model_id_source,
            )

            resolved_model_from_id = model_name_by_id.get(used_model_id) if used_model_id else ""
            if not used_model_id:
                run_logger.warning(
                    "Auto routing returned no model_id for tier=%s; falling back to model name extraction only.",
                    tier,
                )
            elif not resolved_model_from_id:
                run_logger.warning(
                    "Auto routing model_id could not be resolved for tier=%s: model_id=%s is not among discovered tier model IDs.",
                    tier,
                    used_model_id,
                )

            matched_by_name = used_model == expected_model
            matched_by_id = bool(expected_model_id and used_model_id and used_model_id == expected_model_id)
            model_id_match = "yes" if matched_by_id else "no"
            actual_model_via_id = resolved_model_from_id or (used_model if used_model else "unknown")

            # Keep PASS rows compact. In mismatch rows, encode root-cause hints in used_model.
            failed_used_model = actual_model_via_id
            if not used_model_id:
                failed_used_model = f"{actual_model_via_id} [hint:model_id_missing]"
            elif not resolved_model_from_id:
                failed_used_model = f"{actual_model_via_id} [hint:model_id_unresolved]"
            elif not (matched_by_name or matched_by_id):
                failed_used_model = f"{actual_model_via_id} [hint:routing_mismatch]"

            run_logger.debug(
                "expected_model_id=%s -> expected_model=%s",
                expected_model_id if expected_model_id else "unknown",
                expected_model,
            )
            run_logger.debug(
                "actual_model_id=%s -> actual_model=%s",
                used_model_id if used_model_id else "unknown",
                actual_model_via_id,
            )
            run_logger.info(
                "Match via model_id %s (expected_model=%s <-> actual_model=%s)",
                "passed" if matched_by_id else "failed",
                expected_model,
                actual_model_via_id,
            )

            if not (matched_by_name or matched_by_id):
                run_logger.debug(
                    "Auto routing strict model mismatch for tier=%s: expected_model=%s, used_model=%s (source=%s), expected_model_id=%s, used_model_id=%s (source=%s)",
                    tier,
                    expected_model,
                    used_model,
                    used_model_source,
                    expected_model_id if expected_model_id else "unknown",
                    used_model_id if used_model_id else "unknown",
                    used_model_id_source,
                )
                run_logger.debug("LiteLLM response body: %s", masked_response_body)
                run_logger.debug(
                    "LiteLLM response headers: %s",
                    mask_sensitive_data(json.dumps(response_headers, ensure_ascii=True)),
                )
                run_results.add_warned(
                    function_name,
                    (
                        f"endpoint={chat_url}; tier={tier}; expected_model={expected_model}; "
                        f"used_model={failed_used_model}; model_id_match={model_id_match}"
                    ),
                    response_time_ms,
                    test_case=test_case,
                )
                continue

            run_logger.debug(
                "Auto routing strict match for tier=%s: expected_model=%s, used_model=%s",
                tier,
                expected_model,
                used_model,
            )
            warning_threshold_ms = LITELLM_CHAT_RESPONSE_WARN_THRESHOLD_SECONDS * 1000
            if response_time_ms >= warning_threshold_ms:
                run_results.add_warned(
                    function_name,
                    (
                        f"endpoint={chat_url}; tier={tier}; expected_model={expected_model}; "
                        f"used_model={actual_model_via_id}; model_id_match={model_id_match}; "
                        f"took >= {LITELLM_CHAT_RESPONSE_WARN_THRESHOLD_SECONDS}sec"
                    ),
                    response_time_ms,
                    test_case=test_case,
                )
                continue

            run_results.add_passed(
                function_name,
                (
                    f"endpoint={chat_url}; tier={tier}; expected_model={expected_model}; "
                    f"used_model={actual_model_via_id}; model_id_match={model_id_match}"
                ),
                response_time_ms,
                test_case=test_case,
            )

        except HTTPError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            response_body = e.read().decode("utf-8") if e.fp else "No response body"
            masked_body = mask_sensitive_data(response_body)
            concise_http_error = _format_http_error_summary(e, response_body)
            run_logger.debug(
                "Auto routing request failed for tier=%s with HTTPError: endpoint=%s, error=%s, expected_model=%s",
                tier,
                chat_url,
                e,
                expected_model,
            )
            run_logger.debug("Response details: %s", masked_body)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(
                function_name,
                f"endpoint={chat_url}; {concise_http_error}",
                response_time_ms,
                test_case=test_case,
            )

        except URLError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_results.add_failed(
                function_name,
                f"endpoint={chat_url}; URLError: {e.reason}",
                response_time_ms,
                test_case=test_case,
            )

        except (OSError, ValueError, json.JSONDecodeError) as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_results.add_failed(
                function_name,
                f"endpoint={chat_url}; {type(e).__name__}: {e}",
                response_time_ms,
                test_case=test_case,
            )


def _extract_used_model_from_chat_response(payload: dict, response_headers: dict[str, str]) -> tuple[str, str]:
    """Extract used model from LiteLLM chat response body/headers and return value with source.
    Returns:
        Tuple of (used_model, source) where source indicates the origin of the model name.
    """

    def _is_opaque_model_id(value: str) -> bool:
        # Ignore hash-like IDs (e.g. x-litellm-model-id) when a model name is required.
        return bool(re.fullmatch(r"[0-9a-f]{32,}", value.strip().lower()))

    header_candidates = (
        "x-litellm-model",
        "x-routed-model",
        "x-model-id",
        "x-actual-model",
    )

    # Check LiteLLM response headers first for a routed model name.
    for header_name in header_candidates:
        header_value = response_headers.get(header_name)
        if isinstance(header_value, str) and header_value.strip():
            value = header_value.strip()
            if not _is_opaque_model_id(value):
                return value, f"header:{header_name}"

    # Check LiteLLM response body for a routed model name in known fields.
    candidate_values: list[tuple[str, object]] = [
        ("body:model", payload.get("model")),
        ("body:model_name", payload.get("model_name")),
        ("body:routed_model", payload.get("routed_model")),
        ("body:provider_model", payload.get("provider_model")),
    ]

    # Check the first choice's model and provider_specific_fields for a routed model name.
    choices = payload.get("choices")
    if isinstance(choices, list) and choices and isinstance(choices[0], dict):
        candidate_values.append(("body:choices[0].model", choices[0].get("model")))
        message = choices[0].get("message")
        if isinstance(message, dict):
            provider_specific = message.get("provider_specific_fields")
            if isinstance(provider_specific, dict):
                candidate_values.extend([
                    ("body:provider_specific_fields.model", provider_specific.get("model")),
                    ("body:provider_specific_fields.model_name", provider_specific.get("model_name")),
                    ("body:provider_specific_fields.routed_model", provider_specific.get("routed_model")),
                ])

    #  Return the first non-empty, non-opaque model name found in headers or body.
    for source, value in candidate_values:
        if isinstance(value, str) and value.strip():
            normalized_value = value.strip()
            if not _is_opaque_model_id(normalized_value):
                return normalized_value, source

    return "", "not-found"


def _extract_used_model_id_from_chat_response(payload: dict, response_headers: dict[str, str]) -> tuple[str, str]:
    """Extract routed model_id from LiteLLM chat response headers/body and return value with source.
    Returns:
        Tuple of (used_model_id, source) where source indicates the origin of the model_id
    """
    header_candidates = (
        "x-litellm-model-id",
        "x-model-id",
    )
    for header_name in header_candidates:
        header_value = response_headers.get(header_name)
        if isinstance(header_value, str) and header_value.strip():
            return header_value.strip(), f"header:{header_name}"

    candidate_values: list[tuple[str, object]] = [
        ("body:model_id", payload.get("model_id")),
    ]

    # Check the first choice's provider_specific_fields for a routed model_id.
    choices = payload.get("choices")
    if isinstance(choices, list) and choices and isinstance(choices[0], dict):
        message = choices[0].get("message")
        if isinstance(message, dict):
            provider_specific = message.get("provider_specific_fields")
            if isinstance(provider_specific, dict):
                candidate_values.extend([
                    ("body:provider_specific_fields.model_id", provider_specific.get("model_id")),
                ])

    for source, value in candidate_values:
        if isinstance(value, str) and value.strip():
            return value.strip(), source

    return "", "not-found"


def _extract_http_error_reason(response_body: str) -> str:
    """Extract a masked, single-line HTTP error reason truncated to 100 chars."""
    if not response_body:
        return ""

    try:
        payload = json.loads(response_body)
    except (ValueError, json.JSONDecodeError, TypeError):
        return ""

    error_obj = payload.get("error") if isinstance(payload, dict) else None
    if not isinstance(error_obj, dict):
        return ""

    raw_message = error_obj.get("message")
    if not isinstance(raw_message, str) or not raw_message.strip():
        return ""

    # Keep full upstream message details where available; flatten newlines for table output.
    detailed_message = mask_sensitive_data(raw_message.strip())
    detailed_message = detailed_message.replace("\r\n", "\n").replace("\r", "\n")
    detailed_message = re.sub(r"\n+", " / ", detailed_message)
    detailed_message = re.sub(r"\s{2,}", " ", detailed_message).strip()

    # Truncate to 100 characters for table display; the (masked) full response body is logged in debug mode.
    return detailed_message[:100]


def _format_http_error_summary(e: HTTPError, response_body: str) -> str:
    """Helper: Build a concise HTTP error summary for result rows."""
    status_code = getattr(e, "code", None)
    reason = str(getattr(e, "reason", "")).strip()

    if status_code is not None:
        http_summary = f"HTTP {status_code}: {reason or 'Error'}"
    else:
        http_summary = f"HTTPError: {e}"

    extracted_reason = _extract_http_error_reason(response_body)
    if extracted_reason:
        return f"{http_summary}; {extracted_reason}"

    return http_summary


def _extract_image_generation_reason(payload: dict) -> str:
    """Extract a concise reason from image-generation payloads without image items."""
    if not isinstance(payload, dict):
        return ""

    error_obj = payload.get("error")
    if isinstance(error_obj, dict):
        error_message = error_obj.get("message")
        if isinstance(error_message, str) and error_message.strip():
            return mask_sensitive_data(error_message.strip())[:160]

    for key in ("message", "detail", "reason"):
        value = payload.get(key)
        if isinstance(value, str) and value.strip():
            return mask_sensitive_data(value.strip())[:160]

    warnings = payload.get("warnings")
    if isinstance(warnings, list) and warnings:
        first_warning = warnings[0]
        if isinstance(first_warning, str) and first_warning.strip():
            return mask_sensitive_data(first_warning.strip())[:160]
        if isinstance(first_warning, dict):
            warning_message = first_warning.get("message")
            if isinstance(warning_message, str) and warning_message.strip():
                return mask_sensitive_data(warning_message.strip())[:160]

    # Fallback diagnostics for payloads that omit explicit error fields.
    diagnostics: list[str] = []

    usage = payload.get("usage")
    if isinstance(usage, dict):
        output_tokens = usage.get("output_tokens")
        total_tokens = usage.get("total_tokens")
        input_tokens = usage.get("input_tokens")
        if isinstance(output_tokens, int):
            diagnostics.append(f"usage.output_tokens={output_tokens}")
        if isinstance(total_tokens, int):
            diagnostics.append(f"usage.total_tokens={total_tokens}")
        if isinstance(input_tokens, int):
            diagnostics.append(f"usage.input_tokens={input_tokens}")

    data_items = payload.get("data")
    if isinstance(data_items, list):
        diagnostics.append(f"data_items={len(data_items)}")
        if not data_items and isinstance(usage, dict) and usage.get("output_tokens") == 0:
            diagnostics.append("provider returned empty output")
        if data_items and isinstance(data_items[0], dict):
            first_item_keys = sorted(str(key) for key in data_items[0].keys())
            if first_item_keys:
                diagnostics.append(f"first_item_keys={first_item_keys[:5]}")

    if diagnostics:
        return mask_sensitive_data("; ".join(diagnostics))[:160]

    return "payload contained no explicit error details"


def _normalize_transcript_text(value: str) -> str:
    """Normalize transcript text for lightweight, case-insensitive matching."""
    normalized = re.sub(r"[^a-z0-9]+", "", value.lower())
    return normalized


def _extract_transcription_text(payload: dict) -> str:
    """Extract transcription text from common response payload shapes."""
    if not isinstance(payload, dict):
        return ""

    text_value = payload.get("text")
    if isinstance(text_value, str) and text_value.strip():
        return text_value.strip()

    data_value = payload.get("data")
    if isinstance(data_value, dict):
        nested_text = data_value.get("text")
        if isinstance(nested_text, str) and nested_text.strip():
            return nested_text.strip()

    return ""


def _extract_expected_audio_text_from_filename(audio_file_path: Path) -> str:
    """Extract expected transcript text from test audio filename.

    Expected pattern:
        test_audio_content_(<expected text>).mp3

    When no pattern match is found, falls back to
    LITELLM_AUDIO_EXPECTED_TEXT_DEFAULT.
    """
    filename = audio_file_path.name
    pattern = r"^test_audio_content_\((.*?)\)(?:\.[^.]+)+$"
    match = re.match(pattern, filename, flags=re.IGNORECASE)
    if match:
        extracted = match.group(1).strip()
        if extracted:
            return extracted
    return LITELLM_AUDIO_EXPECTED_TEXT_DEFAULT


def _check_chat_completion(
    model_name: str,
    litellm_endpoint: str,
    litellm_api_key: str,
    timeout_seconds: int,
    component_name_friendly: str,
    run_logger: logging.Logger,
    run_results: TestResult,
    test_case: str,
) -> None:
    """Helper function: Send a minimal /v1/chat/completions request for one model."""
    function_name: str = f"{component_name_friendly} [Chat Completion '{model_name}']"
    chat_url: str = f"{litellm_endpoint}/v1/chat/completions"

    normalized_model = model_name.lower()
    max_tokens = (
        LITELLM_CHAT_MAX_TOKENS_GPT5
        if normalized_model.startswith("gpt-5") or "gpt5" in normalized_model
        else LITELLM_CHAT_MAX_TOKENS_DEFAULT
    )

    request_payload = {
        "model": model_name,
        "messages": [{"role": "user", "content": "ping"}],
        "max_tokens": max_tokens,
    }
    payload: bytes = json.dumps(request_payload).encode("utf-8")

    run_logger.info("===> Checking %s chat completions at %s (model=%s) <===", component_name_friendly, chat_url, model_name)
    run_logger.debug("Using chat payload for model '%s': max_tokens=%s", model_name, max_tokens)
    run_logger.debug(
        "Chat request prepared: payload_size_bytes=%d; timeout_s=%d; endpoint=%s",
        len(payload),
        timeout_seconds,
        chat_url,
    )

    for attempt in range(1, LITELLM_MODEL_CHECK_MAX_RETRIES + 1):
        request_started_at: float = perf_counter()
        try:
            headers: dict[str, str] = {
                "Content-Type": "application/json",
                "Authorization": f"Bearer {litellm_api_key}",
            }
            run_logger.debug(
                "Chat request attempt %d/%d: endpoint=%s; model=%s",
                attempt,
                LITELLM_MODEL_CHECK_MAX_RETRIES,
                chat_url,
                model_name,
            )
            req = Request(chat_url, data=payload, headers=headers, method="POST")
            with urlopen(req, timeout=timeout_seconds) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8")

            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug(
                "Chat response received: status=%d; response_time_ms=%d; body_preview=%s",
                status_code,
                response_time_ms,
                mask_sensitive_data(body)[:240],
            )

            if status_code != 200:
                run_logger.warning(
                    "--> %s chat completions check for model '%s' returned HTTP %d; recording as warning",
                    component_name_friendly,
                    model_name,
                    status_code,
                )
                run_results.add_warned(
                    function_name,
                    f"endpoint={chat_url}; /v1/chat/completions returned HTTP {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            choices: list = data.get("choices", [])
            used_model: str = data.get("model", "unknown")
            usage: dict = data.get("usage", {})
            run_logger.debug(
                "Chat response parsed payload: keys=%s",
                sorted(str(key) for key in data.keys()),
            )
            run_logger.debug(
                "%s /v1/chat/completions responded — requested model=%s, http status=%d, returned model=%s, choices=%d, usage=%s",
                component_name_friendly,
                model_name,
                status_code,
                used_model,
                len(choices),
                usage,
            )

            if not choices:
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                run_results.add_failed(
                    function_name,
                    f"endpoint={chat_url}; response contained no choices",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            warning_threshold_ms = LITELLM_CHAT_RESPONSE_WARN_THRESHOLD_SECONDS * 1000
            if response_time_ms >= warning_threshold_ms:
                run_results.add_warned(
                    function_name,
                    (
                        f"endpoint={chat_url}; /v1/chat/completions returned model={used_model}, choices={len(choices)}; "
                        f"took >= {LITELLM_CHAT_RESPONSE_WARN_THRESHOLD_SECONDS}sec"
                    ),
                    response_time_ms,
                    test_case=test_case,
                )
                return

            run_results.add_passed(
                function_name,
                f"endpoint={chat_url}; /v1/chat/completions returned model={used_model}, choices={len(choices)}",
                response_time_ms,
                test_case=test_case,
            )
            return

        except HTTPError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            response_body = e.read().decode("utf-8") if e.fp else "No response body"
            concise_http_error = _format_http_error_summary(e, response_body)
            run_logger.warning(
                "--> %s chat completions check for model '%s' returned HTTPError; recording as warning: %s",
                component_name_friendly,
                model_name,
                concise_http_error,
            )
            masked_body = mask_sensitive_data(response_body)
            run_logger.debug("Response details: %s", masked_body)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_warned(function_name, f"endpoint={chat_url}; {concise_http_error}", response_time_ms, test_case=test_case)
            return

        except URLError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            if isinstance(e.reason, socket.timeout) and attempt < LITELLM_MODEL_CHECK_MAX_RETRIES:
                run_logger.warning(
                    "--> %s chat completions check for model '%s' timed out (attempt %d/%d); retrying...",
                    component_name_friendly, model_name, attempt, LITELLM_MODEL_CHECK_MAX_RETRIES,
                )
                continue
            run_logger.error("--> %s chat completions check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={chat_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)
            return

        except (OSError, ValueError, json.JSONDecodeError) as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.error("--> %s chat completions check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={chat_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)
            return


def _check_embedding_completion(
    model_name: str,
    litellm_endpoint: str,
    litellm_api_key: str,
    timeout_seconds: int,
    component_name_friendly: str,
    run_logger: logging.Logger,
    run_results: TestResult,
    test_case: str,
) -> None:
    """Helper function: Send a minimal /v1/embeddings request for one embedding model."""
    function_name: str = f"{component_name_friendly} [Embeddings '{model_name}']"
    embeddings_url: str = f"{litellm_endpoint}/v1/embeddings"

    request_payload = {
        "model": model_name,
        "input": "ping",
    }
    payload: bytes = json.dumps(request_payload).encode("utf-8")

    run_logger.info("===> Checking %s embeddings at %s (model=%s) <===", component_name_friendly, embeddings_url, model_name)
    run_logger.debug(
        "Embeddings request prepared: payload_size_bytes=%d; timeout_s=%d; endpoint=%s",
        len(payload),
        timeout_seconds,
        embeddings_url,
    )

    for attempt in range(1, LITELLM_MODEL_CHECK_MAX_RETRIES + 1):
        request_started_at: float = perf_counter()
        try:
            headers: dict[str, str] = {
                "Content-Type": "application/json",
                "Authorization": f"Bearer {litellm_api_key}",
            }
            run_logger.debug(
                "Embeddings request attempt %d/%d: endpoint=%s; model=%s",
                attempt,
                LITELLM_MODEL_CHECK_MAX_RETRIES,
                embeddings_url,
                model_name,
            )
            req = Request(embeddings_url, data=payload, headers=headers, method="POST")
            with urlopen(req, timeout=timeout_seconds) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8")

            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug(
                "Embeddings response received: status=%d; response_time_ms=%d; body_preview=%s",
                status_code,
                response_time_ms,
                mask_sensitive_data(body)[:240],
            )

            if status_code != 200:
                run_logger.warning(
                    "--> %s embeddings check for model '%s' returned HTTP %d; recording as warning",
                    component_name_friendly,
                    model_name,
                    status_code,
                )
                run_results.add_warned(
                    function_name,
                    f"endpoint={embeddings_url}; /v1/embeddings returned HTTP {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            items: list = data.get("data", [])
            run_logger.debug(
                "Embeddings response parsed payload: keys=%s; items=%d",
                sorted(str(key) for key in data.keys()),
                len(items),
            )
            if not items:
                run_results.add_failed(
                    function_name,
                    f"endpoint={embeddings_url}; response contained no embedding items",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            embedding = items[0].get("embedding") if isinstance(items[0], dict) else None
            embedding_size = len(embedding) if isinstance(embedding, list) else 0
            if embedding_size == 0:
                run_results.add_failed(
                    function_name,
                    f"endpoint={embeddings_url}; first embedding vector missing or empty",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            warning_threshold_ms = LITELLM_EMBEDDING_RESPONSE_WARN_THRESHOLD_SECONDS * 1000
            if response_time_ms >= warning_threshold_ms:
                run_results.add_warned(
                    function_name,
                    (
                        f"endpoint={embeddings_url}; /v1/embeddings returned {len(items)} item(s); embedding_size={embedding_size}; "
                        f"took >= {LITELLM_EMBEDDING_RESPONSE_WARN_THRESHOLD_SECONDS}sec"
                    ),
                    response_time_ms,
                    test_case=test_case,
                )
                return

            run_results.add_passed(
                function_name,
                f"endpoint={embeddings_url}; /v1/embeddings returned {len(items)} item(s); embedding_size={embedding_size}",
                response_time_ms,
                test_case=test_case,
            )
            return

        except HTTPError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            response_body = e.read().decode("utf-8") if e.fp else "No response body"
            concise_http_error = _format_http_error_summary(e, response_body)
            run_logger.warning(
                "--> %s embeddings check for model '%s' returned HTTPError; recording as warning: %s",
                component_name_friendly,
                model_name,
                concise_http_error,
            )
            masked_body = mask_sensitive_data(response_body)
            run_logger.debug("Response details: %s", masked_body)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_warned(function_name, f"endpoint={embeddings_url}; {concise_http_error}", response_time_ms, test_case=test_case)
            return

        except URLError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            if isinstance(e.reason, socket.timeout) and attempt < LITELLM_MODEL_CHECK_MAX_RETRIES:
                run_logger.warning(
                    "--> %s embeddings check for model '%s' timed out (attempt %d/%d); retrying...",
                    component_name_friendly, model_name, attempt, LITELLM_MODEL_CHECK_MAX_RETRIES,
                )
                continue
            run_logger.error("--> %s embeddings check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={embeddings_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)
            return

        except (OSError, ValueError, json.JSONDecodeError, TypeError) as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.error("--> %s embeddings check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={embeddings_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)
            return


def _check_imaging_completion(
    model_name: str,
    litellm_endpoint: str,
    litellm_api_key: str,
    timeout_seconds: int,
    component_name_friendly: str,
    run_logger: logging.Logger,
    run_results: TestResult,
    test_case: str,
) -> None:
    """Helper function: Send a /v1/images/generations request for one imaging model.

    A prompt is selected at random from a pool of pixel-art themed prompts and ``n=1``
    is used to minimise token consumption.  The requested size varies by model:
    ``1024x1024`` for ``gpt-image-*`` models (which enforce a 1024 minimum), and
    ``256x256`` for all others as a lowest-common-denominator hint; providers that
    only support larger resolutions will honour their own minimum silently.
    Success is recorded when the response contains at least one item with either
    a ``url`` or ``b64_json`` field, confirming the model can produce an image.
    """
    function_name: str = f"{component_name_friendly} [Image Generation '{model_name}']"
    images_url: str = f"{litellm_endpoint}/v1/images/generations"

    _TEST_PROMPTS: Final[tuple[str, ...]] = (
        "pixel art robot waving hello, 8-bit style, chunky pixels",
        "pixel art sailing boat on the sea, 8-bit style, chunky pixels",
        "pixel art space cat floating in zero gravity, 8-bit style, chunky pixels",
        "pixel art spaceship in zero gravity, 8-bit style, chunky pixels",
        "pixel art unicorn with rainbow mane, 8-bit style, chunky pixels",
        "pixel art dragon with a fiery mane, 8-bit style, chunky pixels",
        "pixel art wizard casting a spell, 8-bit style, chunky pixels",
        "pixel art elf drawing a bow, 8-bit style, chunky pixels",
        "pixel art tiefling warlock with glowing eldritch sigils, 8-bit style, chunky pixels",
        "pixel art dwarven cleric with a radiant hammer and holy aura, 8-bit style, chunky pixels",
        "pixel art half-elf ranger with wolf companion in an enchanted forest, 8-bit style, chunky pixels",
        "pixel art dragonborn paladin in shining armor before a ruined keep, 8-bit style, chunky pixels",
        "pixel art mimic treasure chest in a torchlit dungeon corridor, 8-bit style, chunky pixels",
        "pixel art beholder floating above ancient stone runes, 8-bit style, chunky pixels",
        "pixel art gelatinous cube in a dungeon hallway with scattered loot, 8-bit style, chunky pixels",
        "pixel art wizard tower on a cliff during a magical storm, 8-bit style, chunky pixels",
        "pixel art airship over a floating island with waterfalls, 8-bit style, chunky pixels",
        "pixel art adventuring party around a campfire at night, 8-bit style, chunky pixels",
        "pixel art halfling rogue sneaking past a sleeping owlbear, 8-bit style, chunky pixels",
        "pixel art gnome artificer with a clockwork dragon familiar, 8-bit style, chunky pixels",
        "pixel art necromancer raising skeletons in a moonlit graveyard, 8-bit style, chunky pixels",
        "pixel art bard playing a lute in a crowded tavern, 8-bit style, chunky pixels",
        "pixel art druid in bear form guarding an ancient stone circle, 8-bit style, chunky pixels",
        "pixel art illithid mind flayer in a crystal-lit underdark cavern, 8-bit style, chunky pixels",
        "pixel art red dragon perched on a mountain of gold, 8-bit style, chunky pixels",
        "pixel art lich king on a frozen throne with blue arcane flames, 8-bit style, chunky pixels",
        "pixel art party crossing a trapped bridge in a ruined dungeon, 8-bit style, chunky pixels",
        "pixel art portal to the Feywild opening in a glowing mushroom grove, 8-bit style, chunky pixels"
    )

    # A simple, deterministic default image generation prompt to reduce provider variability
    # while staying policy-safe for broad image-model compatibility checks.
    _DEFAULT_TEST_PROMPT: Final[str] = "A green triangle on a plain white background, flat icon style, no text."

    # Use a random pixel-art prompt for dev/test environments to better exercise model behavior,
    # but fall back to the deterministic default prompt in other environments to keep checks stable.
    test_prompt = (
        random.choice(_TEST_PROMPTS)
        if _base.ENVIRONMENT_NAME == "devops18"
        else _DEFAULT_TEST_PROMPT
    )

    request_payload = {
        "model": model_name,
        "prompt": test_prompt,
        "n": 1,
        # gpt-image-* models require a minimum of 1024x1024; other providers (e.g. DALL-E 2) accept 256x256.
        "size": "1024x1024" if model_name.lower().startswith("gpt-image") else "256x256",
    }
    payload: bytes = json.dumps(request_payload).encode("utf-8")

    run_logger.info("===> Checking %s image generation at %s (model=%s) <===", component_name_friendly, images_url, model_name)
    run_logger.debug(
        "Image request prepared: payload_size_bytes=%d; prompt_length=%d; size=%s; timeout_s=%d; endpoint=%s",
        len(payload),
        len(test_prompt),
        request_payload.get("size", "unknown"),
        timeout_seconds,
        images_url,
    )

    for attempt in range(1, LITELLM_MODEL_CHECK_MAX_RETRIES + 1):
        request_started_at: float = perf_counter()
        try:
            headers: dict[str, str] = {
                "Content-Type": "application/json",
                "Authorization": f"Bearer {litellm_api_key}",
            }
            run_logger.debug(
                "Image request attempt %d/%d: endpoint=%s; model=%s",
                attempt,
                LITELLM_MODEL_CHECK_MAX_RETRIES,
                images_url,
                model_name,
            )
            req = Request(images_url, data=payload, headers=headers, method="POST")
            with urlopen(req, timeout=timeout_seconds) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8")
            api_response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug(
                "Image response received: status=%d; response_time_ms=%d; body_preview=%s",
                status_code,
                api_response_time_ms,
                mask_sensitive_data(body)[:240],
            )

            if status_code != 200:
                run_logger.warning(
                    "--> %s image generation check for model '%s' returned HTTP %d; recording as warning",
                    component_name_friendly,
                    model_name,
                    status_code,
                )
                run_results.add_warned(
                    function_name,
                    f"endpoint={images_url}; /v1/images/generations returned HTTP {status_code}",
                    api_response_time_ms,
                    test_case=test_case,
                )
                return

            data: dict = json.loads(body)
            items: list = data.get("data", [])
            run_logger.debug(
                "Image response parsed payload: keys=%s; items=%d",
                sorted(str(key) for key in data.keys()),
                len(items),
            )
            if not items:
                masked_body = mask_sensitive_data(body)
                response_reason = _extract_image_generation_reason(data)
                run_logger.debug("Image generation returned no image items for model '%s'", model_name)
                run_logger.debug("Response details: %s", masked_body)
                run_results.add_failed(
                    function_name,
                    (
                        f"endpoint={images_url}; response contained no image items; "
                        f"response_reason={response_reason if response_reason else 'details not provided'}"
                    ),
                    api_response_time_ms,
                    test_case=test_case,
                )
                return

            first_item = items[0] if isinstance(items[0], dict) else {}
            has_image = bool(first_item.get("url") or first_item.get("b64_json"))
            if not has_image:
                masked_body = mask_sensitive_data(body)
                response_reason = _extract_image_generation_reason(data)
                run_logger.debug(
                    "Image generation returned first item without url/b64_json for model '%s'",
                    model_name,
                )
                run_logger.debug("Response details: %s", masked_body)
                run_results.add_failed(
                    function_name,
                    (
                        f"endpoint={images_url}; first image item missing both url and b64_json; "
                        f"response_reason={response_reason if response_reason else 'details not provided'}"
                    ),
                    api_response_time_ms,
                    test_case=test_case,
                )
                return

            # Save the test image to the logs folder so it is included in the workflow artifact.
            try:
                logs_dir = Path(__file__).resolve().parent.parent / "__logs__"
                logs_dir.mkdir(parents=True, exist_ok=True)
                env_slug = re.sub(r"[^A-Za-z0-9_-]", "_", _base.ENVIRONMENT_NAME)
                model_slug = re.sub(r"[^A-Za-z0-9_-]", "_", model_name)
                if first_item.get("b64_json"):
                    image_bytes = base64.b64decode(first_item["b64_json"], validate=True)
                    image_filename = f"{env_slug}_{model_slug}_test_image.png"
                    (logs_dir / image_filename).write_bytes(image_bytes)
                    run_logger.debug("Test image (b64_json) saved to %s (%d bytes)", logs_dir / image_filename, len(image_bytes))
                elif first_item.get("url"):
                    image_url = first_item["url"]
                    parsed_image_url = urlparse(image_url)
                    if parsed_image_url.scheme not in ("http", "https"):
                        raise ValueError(f"Image URL has disallowed scheme '{parsed_image_url.scheme}'")
                    raw_ext = Path(parsed_image_url.path).suffix.lstrip(".").lower()
                    url_ext = raw_ext if raw_ext in {"png", "jpg", "jpeg", "gif", "webp"} else "png"
                    image_filename = f"{env_slug}_{model_slug}_test_image.{url_ext}"
                    image_path = logs_dir / image_filename
                    with urlopen(image_url, timeout=timeout_seconds) as img_response:  # noqa: S310
                        image_bytes = img_response.read(_MAX_IMAGE_DOWNLOAD_BYTES + 1)
                    if len(image_bytes) > _MAX_IMAGE_DOWNLOAD_BYTES:
                        raise ValueError(f"Image download exceeded {_MAX_IMAGE_DOWNLOAD_BYTES} byte limit")
                    image_path.write_bytes(image_bytes)
                    run_logger.debug("Test image (url) saved to %s (%d bytes)", image_path, len(image_bytes))
            except Exception as img_exc:  # pylint: disable=broad-except
                run_logger.warning("Failed to save test image for model '%s': %s", model_name, img_exc)

            warning_threshold_ms = LITELLM_IMAGE_RESPONSE_WARN_THRESHOLD_SECONDS * 1000
            if api_response_time_ms >= warning_threshold_ms:
                run_results.add_warned(
                    function_name,
                    (
                        f"endpoint={images_url}; /v1/images/generations returned {len(items)} item(s); "
                        f"took >= {LITELLM_IMAGE_RESPONSE_WARN_THRESHOLD_SECONDS}sec"
                    ),
                    api_response_time_ms,
                    test_case=test_case,
                )
                return

            run_results.add_passed(
                function_name,
                f"endpoint={images_url}; /v1/images/generations returned {len(items)} item(s)",
                api_response_time_ms,
                test_case=test_case,
            )
            return

        except HTTPError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            response_body = e.read().decode("utf-8") if e.fp else "No response body"
            concise_http_error = _format_http_error_summary(e, response_body)
            run_logger.warning(
                "--> %s image generation check for model '%s' returned HTTPError; recording as warning: %s",
                component_name_friendly,
                model_name,
                concise_http_error,
            )
            masked_body = mask_sensitive_data(response_body)
            run_logger.debug("Response details: %s", masked_body)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_warned(function_name, f"endpoint={images_url}; {concise_http_error}", response_time_ms, test_case=test_case)
            return

        except URLError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            if isinstance(e.reason, socket.timeout) and attempt < LITELLM_MODEL_CHECK_MAX_RETRIES:
                run_logger.warning(
                    "--> %s image generation check for model '%s' timed out (attempt %d/%d); retrying...",
                    component_name_friendly, model_name, attempt, LITELLM_MODEL_CHECK_MAX_RETRIES,
                )
                continue
            run_logger.error("--> %s image generation check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={images_url}; URLError: {e.reason}", response_time_ms, test_case=test_case)
            return

        except (OSError, ValueError, json.JSONDecodeError) as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.error("--> %s image generation check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={images_url}; {type(e).__name__}: {e}", response_time_ms, test_case=test_case)
            return


def check_model_accessibility(
    models_to_check: list[str],
    litellm_endpoint: str = LITELLM_ENDPOINT,
    litellm_api_key: str = LITELLM_API_KEY,
    timeout_seconds: int = LITELLM_LLM_RESPONSE_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-AUTH-LITELLM-004",
) -> None:
    """Validate model accessibility using model-type specific endpoints.

    Routes each discovered model to the correct check based on its inferred type:
    - CHAT    -> /v1/chat/completions
    - EMBEDDING -> /v1/embeddings
    - IMAGING -> /v1/images/generations
    - AUDIO -> /v1/audio/transcriptions
    """
    base_function_name: Final[str] = f"{component_name_friendly} [Model Accessibility]"
    chat_url: str = f"{litellm_endpoint}/v1/chat/completions"

    if not litellm_api_key:
        run_logger.info("===> Skipping model accessibility check (LITELLM_API_KEY not set) <===")
        run_results.add_skipped(base_function_name, f"endpoint={chat_url}; LITELLM_API_KEY not set", None, test_case=test_case)
        return

    if not models_to_check:
        run_logger.info("===> Skipping model accessibility check (no models available) <===")
        run_results.add_skipped(base_function_name, f"endpoint={chat_url}; no models available from /v1/models", None, test_case=test_case)
        return

    for model_name in models_to_check:
        model_type = _classify_model(model_name)
        run_logger.debug("Model '%s' classified as %s", model_name, model_type.value)

        if model_type == ModelType.EMBEDDING:
            _check_embedding_completion(
                model_name=model_name,
                litellm_endpoint=litellm_endpoint,
                litellm_api_key=litellm_api_key,
                timeout_seconds=timeout_seconds,
                component_name_friendly=component_name_friendly,
                run_logger=run_logger,
                run_results=run_results,
                test_case=test_case,
            )
        elif model_type == ModelType.IMAGING:
            _check_imaging_completion(
                model_name=model_name,
                litellm_endpoint=litellm_endpoint,
                litellm_api_key=litellm_api_key,
                timeout_seconds=timeout_seconds,
                component_name_friendly=component_name_friendly,
                run_logger=run_logger,
                run_results=run_results,
                test_case=test_case,
            )
        elif model_type == ModelType.AUDIO:
            _check_audio_completion(
                model_name=model_name,
                litellm_endpoint=litellm_endpoint,
                litellm_api_key=litellm_api_key,
                timeout_seconds=timeout_seconds,
                component_name_friendly=component_name_friendly,
                run_logger=run_logger,
                run_results=run_results,
                test_case=test_case,
            )
        else:
            _check_chat_completion(
                model_name=model_name,
                litellm_endpoint=litellm_endpoint,
                litellm_api_key=litellm_api_key,
                timeout_seconds=timeout_seconds,
                component_name_friendly=component_name_friendly,
                run_logger=run_logger,
                run_results=run_results,
                test_case=test_case,
            )


def _check_audio_completion(
    model_name: str,
    litellm_endpoint: str,
    litellm_api_key: str,
    timeout_seconds: int,
    component_name_friendly: str,
    run_logger: logging.Logger,
    run_results: TestResult,
    test_case: str,
) -> None:
    """Send a minimal speech-to-text request for one audio model."""
    function_name: str = f"{component_name_friendly} [Audio '{model_name}']"
    transcriptions_url: str = f"{litellm_endpoint}/v1/audio/transcriptions"

    audio_file_path = Path(LITELLM_AUDIO_TEST_FILE)
    if not audio_file_path.exists():
        run_results.add_skipped(
            function_name,
            f"endpoint={transcriptions_url}; audio test file not found: {audio_file_path}",
            None,
            test_case=test_case,
        )
        return

    audio_bytes = audio_file_path.read_bytes()
    if not audio_bytes:
        run_results.add_failed(
            function_name,
            f"endpoint={transcriptions_url}; audio test file is empty: {audio_file_path}",
            None,
            test_case=test_case,
        )
        return

    boundary = f"----litellm-audio-{int(perf_counter() * 1000)}"
    filename = audio_file_path.name
    expected_audio_text = _extract_expected_audio_text_from_filename(audio_file_path)

    body_prefix = (
        f"--{boundary}\r\n"
        "Content-Disposition: form-data; name=\"model\"\r\n\r\n"
        f"{model_name}\r\n"
        f"--{boundary}\r\n"
        "Content-Disposition: form-data; name=\"response_format\"\r\n\r\n"
        "json\r\n"
        f"--{boundary}\r\n"
        f"Content-Disposition: form-data; name=\"file\"; filename=\"{filename}\"\r\n"
        "Content-Type: audio/mpeg\r\n\r\n"
    ).encode("utf-8")
    body_suffix = f"\r\n--{boundary}--\r\n".encode("utf-8")
    payload = body_prefix + audio_bytes + body_suffix

    run_logger.info(
        "===> Checking %s audio transcription at %s (model=%s; file=%s) <===",
        component_name_friendly,
        transcriptions_url,
        model_name,
        audio_file_path,
    )
    run_logger.debug(
        "Audio transcription request prepared: file_exists=%s; file_size_bytes=%d; payload_size_bytes=%d; "
        "content_type=%s; timeout_s=%d; expected_text='%s'",
        audio_file_path.exists(),
        len(audio_bytes),
        len(payload),
        "audio/mpeg",
        timeout_seconds,
        expected_audio_text,
    )

    for attempt in range(1, LITELLM_MODEL_CHECK_MAX_RETRIES + 1):
        request_started_at: float = perf_counter()
        try:
            headers: dict[str, str] = {
                "Authorization": f"Bearer {litellm_api_key}",
                "Content-Type": f"multipart/form-data; boundary={boundary}",
            }
            run_logger.debug(
                "Audio transcription request attempt %d/%d: endpoint=%s; model=%s; filename=%s",
                attempt,
                LITELLM_MODEL_CHECK_MAX_RETRIES,
                transcriptions_url,
                model_name,
                filename,
            )
            req = Request(transcriptions_url, data=payload, headers=headers, method="POST")
            with urlopen(req, timeout=timeout_seconds) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8")

            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.debug(
                "Audio transcription response received: status=%d; response_time_ms=%d; body_preview=%s",
                status_code,
                response_time_ms,
                mask_sensitive_data(body)[:240],
            )
            if status_code != 200:
                run_results.add_warned(
                    function_name,
                    f"endpoint={transcriptions_url}; /v1/audio/transcriptions returned HTTP {status_code}",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            payload_json: dict = json.loads(body)
            transcript = _extract_transcription_text(payload_json)
            run_logger.debug(
                "Audio transcription parsed payload: keys=%s; transcript_preview='%s'",
                sorted(str(key) for key in payload_json.keys()),
                mask_sensitive_data(transcript)[:120],
            )
            if not transcript:
                run_results.add_failed(
                    function_name,
                    f"endpoint={transcriptions_url}; response did not include transcription text",
                    response_time_ms,
                    test_case=test_case,
                )
                return

            expected = _normalize_transcript_text(expected_audio_text)
            actual = _normalize_transcript_text(transcript)
            run_logger.debug(
                "Audio transcription expectation check: expected_normalized='%s'; actual_normalized='%s'",
                expected,
                actual,
            )
            if expected and expected not in actual:
                run_results.add_warned(
                    function_name,
                    (
                        f"endpoint={transcriptions_url}; transcript='{mask_sensitive_data(transcript)[:120]}' "
                        f"did not contain expected text '{expected_audio_text}'"
                    ),
                    response_time_ms,
                    test_case=test_case,
                )
                return

            warning_threshold_ms = LITELLM_AUDIO_RESPONSE_WARN_THRESHOLD_SECONDS * 1000
            if response_time_ms >= warning_threshold_ms:
                run_results.add_warned(
                    function_name,
                    (
                        f"endpoint={transcriptions_url}; transcript='{mask_sensitive_data(transcript)[:120]}'; "
                        f"took >= {LITELLM_AUDIO_RESPONSE_WARN_THRESHOLD_SECONDS}sec"
                    ),
                    response_time_ms,
                    test_case=test_case,
                )
                return

            run_results.add_passed(
                function_name,
                f"endpoint={transcriptions_url}; transcript='{mask_sensitive_data(transcript)[:120]}'",
                response_time_ms,
                test_case=test_case,
            )
            return

        except HTTPError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            response_body = e.read().decode("utf-8") if e.fp else "No response body"
            concise_http_error = _format_http_error_summary(e, response_body)
            run_logger.debug(
                "Audio transcription HTTPError response: status=%s; response_time_ms=%d; body_preview=%s",
                getattr(e, "code", "unknown"),
                response_time_ms,
                mask_sensitive_data(response_body)[:240],
            )
            run_results.add_warned(
                function_name,
                f"endpoint={transcriptions_url}; {concise_http_error}",
                response_time_ms,
                test_case=test_case,
            )
            return

        except URLError as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            if isinstance(e.reason, socket.timeout) and attempt < LITELLM_MODEL_CHECK_MAX_RETRIES:
                run_logger.warning(
                    "--> %s audio transcription check for model '%s' timed out (attempt %d/%d); retrying...",
                    component_name_friendly,
                    model_name,
                    attempt,
                    LITELLM_MODEL_CHECK_MAX_RETRIES,
                )
                continue
            run_results.add_failed(
                function_name,
                f"endpoint={transcriptions_url}; URLError: {e.reason}",
                response_time_ms,
                test_case=test_case,
            )
            return

        except (OSError, ValueError, json.JSONDecodeError) as e:
            response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_results.add_failed(
                function_name,
                f"endpoint={transcriptions_url}; {type(e).__name__}: {e}",
                response_time_ms,
                test_case=test_case,
            )
            return


# ==========================================================================
# PostgreSQL Backend Checks (port 5432 — litellm-postgresql)
# ==========================================================================

def check_db_tcp_reachability(
    db_host: str = LITELLM_DB_HOST,
    db_port: int = LITELLM_DB_PORT,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PRIVATE-LITELLM-007",
) -> None:
    """Verify internal LiteLLM PostgreSQL exposure matches expectation.

    If LITELLM_INTERNAL_DB_EXPECT_REACHABLE=true, a successful TCP connection is expected.
    If LITELLM_INTERNAL_DB_EXPECT_REACHABLE=false (default), inability to connect is expected.

    Security note: Opens and immediately closes a TCP connection. No data is sent.
    """
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [DB TCP Exposure Policy]"
    request_started_at: float = perf_counter()

    run_logger.info(
        "===> Checking DB TCP policy at %s:%d (expect_reachable=%s) <===",
        db_host,
        db_port,
        LITELLM_INTERNAL_DB_EXPECT_REACHABLE,
    )

    try:
        with socket.create_connection((db_host, db_port), timeout=timeout_seconds) as sock:
            peer: tuple = sock.getpeername()
            run_logger.debug("TCP connection established to %s:%d (peer: %s:%d)", db_host, db_port, peer[0], peer[1])

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if LITELLM_INTERNAL_DB_EXPECT_REACHABLE:
            run_logger.debug("--> DB TCP policy check passed (reachable as expected; Response time: %d ms)!", response_time_ms)
            run_results.add_passed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; reachable as expected", response_time_ms, test_case=test_case)
            return

        run_logger.error("--> Internal LiteLLM DB is reachable but policy expects it to be unreachable")
        run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; reachable but expected unreachable", response_time_ms, test_case=test_case)

    except socket.timeout:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if LITELLM_INTERNAL_DB_EXPECT_REACHABLE:
            run_logger.error("--> TCP connection to %s:%d timed out after %ds", db_host, db_port, timeout_seconds)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; connection timed out after {timeout_seconds}s", response_time_ms, test_case=test_case)
            return

        run_logger.debug("--> DB TCP policy check passed (unreachable as expected: timeout)")
        run_results.add_passed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; unreachable as expected (timeout)", response_time_ms, test_case=test_case)

    except OSError as e:
        error_msg = mask_sensitive_data(str(e))
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if LITELLM_INTERNAL_DB_EXPECT_REACHABLE:
            run_logger.error("--> DB TCP reachability check failed: %s", error_msg)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; {type(e).__name__}: {error_msg}", response_time_ms, test_case=test_case)
            return

        run_logger.debug("--> DB TCP policy check passed (unreachable as expected: %s: %s)", type(e).__name__, error_msg)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; unreachable as expected ({type(e).__name__}: {error_msg})", response_time_ms, test_case=test_case)


def check_db_ssl_probe(
    db_host: str = LITELLM_DB_HOST,
    db_port: int = LITELLM_DB_PORT,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PRIVATE-LITELLM-008",
) -> None:
    """Verify internal LiteLLM PostgreSQL protocol exposure matches expectation.

    Sends the PostgreSQL SSLRequest message (8 bytes) and reads the server's
    single-byte response: 'S' (SSL supported) or 'N' (SSL not supported).

    If LITELLM_INTERNAL_DB_EXPECT_REACHABLE=true, 'S'/'N' is expected.
    If LITELLM_INTERNAL_DB_EXPECT_REACHABLE=false (default), inability to connect is expected.

    Security note: Only sends the standard SSLRequest startup packet. No
    authentication data is transmitted.
    """
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [DB PostgreSQL Exposure Probe]"
    request_started_at: float = perf_counter()

    # PostgreSQL SSLRequest: 8-byte message (length=8, code=80877103)
    ssl_request: bytes = struct.pack("!II", 8, 80877103)

    run_logger.info(
        "===> Sending PostgreSQL SSL probe to %s:%d (expect_reachable=%s) <===",
        db_host,
        db_port,
        LITELLM_INTERNAL_DB_EXPECT_REACHABLE,
    )

    try:
        with socket.create_connection((db_host, db_port), timeout=timeout_seconds) as sock:
            sock.sendall(ssl_request)
            response: bytes = sock.recv(1)

            if not response:
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                if LITELLM_INTERNAL_DB_EXPECT_REACHABLE:
                    run_logger.error("--> PostgreSQL SSL probe: server closed connection without response")
                    run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; server closed connection without response", response_time_ms, test_case=test_case)
                    return

                run_logger.debug("--> DB PostgreSQL exposure probe passed (unreachable as expected: closed without response)")
                run_results.add_passed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; unreachable as expected (closed without response)", response_time_ms, test_case=test_case)
                return

            reply_char: str = response.decode("ascii", errors="replace")

            if reply_char == "S":
                run_logger.debug("PostgreSQL server responded with 'S' (SSL supported)")
            elif reply_char == "N":
                run_logger.debug("PostgreSQL server responded with 'N' (SSL not supported)")
            else:
                run_logger.warning("Unexpected SSL probe response byte: 0x%02X ('%s')", response[0], reply_char)
                response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
                run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; unexpected response byte: 0x{response[0]:02X}", response_time_ms, test_case=test_case)
                return

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if LITELLM_INTERNAL_DB_EXPECT_REACHABLE:
            run_logger.debug("--> PostgreSQL SSL probe passed! Service is a PostgreSQL-compatible server (Response time: %d ms)", response_time_ms)
            run_results.add_passed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; server responded with '{reply_char}' (SSL {'supported' if reply_char == 'S' else 'not supported'})", response_time_ms, test_case=test_case)
            return

        run_logger.error("--> Internal LiteLLM DB responded to PostgreSQL SSL probe but policy expects it to be unreachable")
        run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; server responded with '{reply_char}' but expected unreachable", response_time_ms, test_case=test_case)

    except socket.timeout:
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if LITELLM_INTERNAL_DB_EXPECT_REACHABLE:
            run_logger.error("--> PostgreSQL SSL probe timed out after %ds", timeout_seconds)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; timed out after {timeout_seconds}s", response_time_ms, test_case=test_case)
            return

        run_logger.debug("--> DB PostgreSQL exposure probe passed (unreachable as expected: timeout)")
        run_results.add_passed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; unreachable as expected (timeout)", response_time_ms, test_case=test_case)

    except OSError as e:
        error_msg = mask_sensitive_data(str(e))
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        if LITELLM_INTERNAL_DB_EXPECT_REACHABLE:
            run_logger.error("--> PostgreSQL SSL probe failed: %s", error_msg)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; {type(e).__name__}: {error_msg}", response_time_ms, test_case=test_case)
            return

        run_logger.debug("--> DB PostgreSQL exposure probe passed (unreachable as expected: %s: %s)", type(e).__name__, error_msg)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}; unreachable as expected ({type(e).__name__}: {error_msg})", response_time_ms, test_case=test_case)


def check_db_connection(
    db_host: str = LITELLM_DB_HOST,
    db_port: int = LITELLM_DB_PORT,
    db_name: str = LITELLM_DB_NAME,
    db_user: str = LITELLM_DB_USER,
    db_password: str = LITELLM_DB_PASSWORD,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PRIVATE-LITELLM-009",
) -> None:
    """Connect to the LiteLLM PostgreSQL backend and run basic queries.

    This check requires valid credentials (LITELLM_DB_USER / LITELLM_DB_PASSWORD).
    If credentials are not configured, this check is skipped gracefully.

    Security note: Connects using configured credentials. Connection is closed
    in the finally block to prevent resource leakage.
    """
    FUNCTION_NAME: Final[str] = f"{component_name_friendly} [DB Connection]"
    request_started_at: float = perf_counter()

    if not LITELLM_INTERNAL_DB_EXPECT_REACHABLE:
        run_logger.info("===> Skipping DB connection check (internal LiteLLM DB is expected to be unreachable) <===")
        run_results.add_skipped(
            FUNCTION_NAME,
            f"endpoint={db_host}:{db_port}/{db_name}; skipped because LITELLM_INTERNAL_DB_EXPECT_REACHABLE=false",
            None,
            test_case=test_case,
        )
        return

    if not db_user or not db_password:
        run_logger.info("===> Skipping DB connection check (LITELLM_DB_USER / LITELLM_DB_PASSWORD not set) <===")
        run_results.add_skipped(FUNCTION_NAME, f"endpoint={db_host}:{db_port}/{db_name}; LITELLM_DB_USER / LITELLM_DB_PASSWORD not set", None, test_case=test_case)
        return

    run_logger.info("===> Checking %s DB connection at %s:%d/%s <===", component_name_friendly, db_host, db_port, db_name)

    # psycopg2 is imported locally to avoid hard dependency when only HTTP checks are needed
    try:
        import psycopg2                                      # pylint: disable=import-outside-toplevel
        from psycopg2 import OperationalError, DatabaseError  # pylint: disable=import-outside-toplevel
    except ImportError:
        run_logger.warning("psycopg2 not installed — skipping DB connection check")
        run_results.add_skipped(FUNCTION_NAME, f"endpoint={db_host}:{db_port}/{db_name}; psycopg2 not installed", None, test_case=test_case)
        return

    connection = None

    try:
        run_logger.debug("psycopg2 version: %s", psycopg2.__version__)  # type: ignore[attr-defined]

        connection = psycopg2.connect(
            host=db_host,
            port=db_port,
            dbname=db_name,
            user=db_user,
            password=db_password,
            connect_timeout=timeout_seconds,
            sslmode="prefer",
        )

        run_logger.debug("Connected to %s DB at %s:%d/%s", component_name_friendly, db_host, db_port, db_name)

        with connection.cursor() as cursor:
            # Check server version
            cursor.execute("SELECT version();")
            version_result = cursor.fetchone()
            if version_result is None:
                raise ValueError("Failed to retrieve database version: query returned no results")
            db_version: str = version_result[0]
            run_logger.debug("Database server version: %s", db_version)

            # List all databases as a basic sanity check
            cursor.execute("SELECT datname FROM pg_database WHERE datistemplate = false ORDER BY datname;")
            databases: list[str] = [row[0] for row in cursor.fetchall()]
            run_logger.debug("Available databases: %s", databases)

            # Verify current database is accessible
            cursor.execute("SELECT current_database(), current_user, inet_server_addr(), inet_server_port();")
            db_info = cursor.fetchone()
            if db_info is None:
                raise ValueError("Failed to retrieve current database info: query returned no results")
            run_logger.debug("Current database: %s, user: %s, server: %s:%s", db_info[0], db_info[1], db_info[2], db_info[3])

        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.debug("--> %s DB connection check passed (Response time: %d ms)!", component_name_friendly, response_time_ms)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}/{db_name}; current_database={db_info[0]}, current_user={db_info[1]}", response_time_ms, test_case=test_case)

    except (OperationalError, DatabaseError, ConnectionError, TimeoutError, ValueError, TypeError) as e:
        error_msg = mask_sensitive_data(str(e))
        run_logger.error("--> %s DB connection check failed with %s: %s", component_name_friendly, type(e).__name__, error_msg)
        run_logger.debug("Traceback details:", exc_info=True)
        response_time_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={db_host}:{db_port}/{db_name}; {type(e).__name__}: {error_msg}", response_time_ms, test_case=test_case)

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
        1. Public model hub info check — public model metadata lookup           (no credentials)
        2. Health check                — /health/liveliness + /health/readiness (no credentials)
        3. Models list                 — /v1/models (OpenAI-compatible)         (API key if provided)
        4. Model accessibility test    — /v1/chat/completions, /v1/embeddings,
                                         or /v1/images/generations (requires models from step 3)
        5. Runtime complexity config discovery                                  (API key if provided)
        6. Strict auto-routing complexity prompt validation                     (API key required)
        7. DB TCP exposure policy check                                         (no credentials)
        8. DB PostgreSQL exposure probe                                         (no credentials)
        9. DB connection and query check                                        (only when internal DB is expected reachable)

    Returns:
        TestResult object containing the results of all sanity checks.
    """
    # Context information for summary logs
    _base.context_info()
    logger.debug(
        "Timeout configuration: connection_timeout_s=%s; llm_response_timeout_s=%s; model_check_max_retries=%s",
        LITELLM_CONNECTION_TIMEOUT,
        LITELLM_LLM_RESPONSE_TIMEOUT,
        LITELLM_MODEL_CHECK_MAX_RETRIES,
    )
    logger.debug(
        "Slow-response warning thresholds: chat_s=%s; embedding_s=%s; image_s=%s",
        LITELLM_CHAT_RESPONSE_WARN_THRESHOLD_SECONDS,
        LITELLM_EMBEDDING_RESPONSE_WARN_THRESHOLD_SECONDS,
        LITELLM_IMAGE_RESPONSE_WARN_THRESHOLD_SECONDS,
    )

    # --- HTTP proxy checks (port 4000) ---
    # Step 1: Public model hub info check
    check_public_model_hub_info()

    # Step 2: Health check (liveliness + readiness)
    check_health()

    # Step 3: Discover available models
    runtime_models: list[str] = check_models_endpoint()

    # Step 4: Model accessibility checks (chat or embeddings depending on model type)
    check_model_accessibility(models_to_check=runtime_models)

    # Step 5: Discover runtime complexity tier mapping from /v1/model/info.
    runtime_complexity_tiers: dict[str, dict[str, str]] = check_runtime_complexity_config_discovery()

    # Step 6: Validate strict tier-to-model mapping with one prompt per complexity level.
    check_auto_routing_complexity_prompts(expected_tiers=runtime_complexity_tiers)

    # --- Internal PostgreSQL exposure policy checks (port 5432) ---
    # Step 7: TCP exposure policy check (credential-free)
    check_db_tcp_reachability()

    # Step 8: PostgreSQL exposure probe (credential-free)
    check_db_ssl_probe()

    # Step 9: Full DB connection (only if internal DB is expected reachable)
    check_db_connection()

    # Print all results and return appropriate exit code based on overall success
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(litellm_sanity_main))
