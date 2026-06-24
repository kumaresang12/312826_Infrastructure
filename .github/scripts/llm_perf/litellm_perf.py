"""LiteLLM performance / latency measurement script.

Measures response time and token usage for each chat-compatible model
exposed by the LiteLLM proxy. Uses a reference prompt of ~1000 characters
to produce comparable results across models.

Requires:
  - Network access to the LiteLLM service (HTTP proxy on port 4000/TCP)
    - Local credentials file (.github/scripts/llm_perf/llm_perf_credentials)
        with litellm.endpoint and litellm.api_key
  - Kubernetes tooling (kubectl) available on PATH (SanityBase dependency)
"""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                          # noqa: E402  # pylint: disable=wrong-import-position
import logging                                       # noqa: E402  # pylint: disable=wrong-import-position
import os                                            # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Any, Final, cast                  # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request          # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError         # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data    # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from llm_perf_stats import LlmPerfStats              # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from litellm_perf_prompts import (                   # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
    DEFAULT_PERF_TEST_PROMPT,
    MODEL_DETAILS_PROMPT,
    PERF_TEST_PROMPTS,
    RuntimeValidator,
    validate_json_response,
)
from llm_perf_credentials_helper import require_provider_values  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

# ---------------------------------------------------------------------------
# Configuration — all values read from environment variables with fallbacks
# ---------------------------------------------------------------------------

_LITELLM_CONFIG: Final[dict[str, str]] = require_provider_values(
    "litellm",
    ["endpoint", "api_key"],
)
LITELLM_ENDPOINT: Final[str] = _LITELLM_CONFIG["endpoint"]
LITELLM_API_KEY: Final[str] = _LITELLM_CONFIG["api_key"]
LITELLM_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("LITELLM_CONNECTION_TIMEOUT", "600"))
LITELLM_PERF_STATS_CSV: Final[str] = os.getenv("LITELLM_PERF_STATS_CSV", ".github/scripts/__perf_results__/litellm_perf_stats.csv")
LITELLM_RAW_RESPONSES_JSONL: Final[str] = os.getenv("LITELLM_RAW_RESPONSES_JSONL", ".github/scripts/__perf_results__/litellm_raw_responses.jsonl")

LITELLM_LLM_MEASURE_COUNT: Final[int] = int(os.getenv("LITELLM_LLM_MEASURE_COUNT", "50"))
RESPONSE_CONTENT_LENGTH_FOR_LOGGING: Final[int] = int(os.getenv("RESPONSE_CONTENT_LENGTH_FOR_LOGGING", "300"))

# Model name patterns that support Anthropic-style extended thinking (opt-in via request payload).
# - Sonnet models use thinking.type = "enabled" with a budget_tokens cap.
# - Opus models use thinking.type = "adaptive" with output_config.effort instead.
THINKING_ENABLED_PATTERNS: Final[list[str]] = ["claude-sonnet"]
THINKING_ADAPTIVE_PATTERNS: Final[list[str]] = ["claude-opus"]
THINKING_BUDGET_TOKENS: Final[int] = int(os.getenv("LITELLM_THINKING_BUDGET_TOKENS", "4096"))
THINKING_ENABLED_ANTHROPIC_MODELS: Final[bool] = os.getenv("THINKING_ENABLED_ANTHROPIC_MODELS", "true").lower() == "true"

# Component name for logging and results
COMPONENT_NAME: Final[str] = "litellm_perf"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, LITELLM_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results
perf_stats = LlmPerfStats(logger, series_size=LITELLM_LLM_MEASURE_COUNT)


def _to_console_safe_text(text: str) -> str:
    """Convert arbitrary Unicode text to an ASCII-safe representation for logging sinks.

    Some Windows console/log handlers use cp1252 and fail on characters like emoji.
    """
    return text.encode("ascii", errors="backslashreplace").decode("ascii")


# ==========================================================================
# Check functions
# ==========================================================================

def check_models_endpoint(
    litellm_endpoint: str = LITELLM_ENDPOINT,
    litellm_api_key: str = LITELLM_API_KEY,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PERF-LITELLM-001",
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

    run_logger.info("===> [%s] Checking %s OpenAI-compatible models list at %s <===", test_case, component_name_friendly, models_url)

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
                latency_ms: int = int((perf_counter() - request_started_at) * 1000)
                run_results.add_failed(FUNCTION_NAME, f"endpoint={models_url}; /v1/models returned HTTP {status_code}", latency_ms, test_case=test_case)
                return []

            data: dict = json.loads(body)
            model_list: list = data.get("data", [])
            ids: list[str] = [m.get("id", "unknown") for m in model_list]
            run_logger.debug("%s /v1/models returned %d model(s): %s", component_name_friendly, len(model_list), ids)

        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.debug("--> %s /v1/models check passed (Response time: %d ms)!", component_name_friendly, latency_ms)
        run_results.add_passed(FUNCTION_NAME, f"endpoint={models_url}; /v1/models returned {len(model_list)} model(s): {ids}", latency_ms, test_case=test_case)
        return ids

    except HTTPError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s /v1/models check failed with HTTPError: %s", component_name_friendly, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={models_url}; HTTPError: {e}", latency_ms, test_case=test_case)

    except URLError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s /v1/models check failed: %s", component_name_friendly, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={models_url}; URLError: {e.reason}", latency_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s /v1/models check failed with %s: %s", component_name_friendly, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(FUNCTION_NAME, f"endpoint={models_url}; {type(e).__name__}: {e}", latency_ms, test_case=test_case)

    return []


def check_model_readiness_and_version(
    chat_models: list[str],
    model_details_prompt: str = MODEL_DETAILS_PROMPT,
    litellm_endpoint: str = LITELLM_ENDPOINT,
    litellm_api_key: str = LITELLM_API_KEY,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PERF-LITELLM-02",
    log_complete_response: bool = False,
) -> list[str]:
    """Verify each discovered model is ready and capture exact model/version details
    from response context metadata.

    Returns:
        List of model names that passed readiness verification.
    """
    chat_url: str = f"{litellm_endpoint}/v1/chat/completions"
    ready_models: list[str] = []

    if not chat_models:
        run_logger.info("===> [%s] No chat-compatible models provided for readiness check <===", test_case)
        return ready_models

    for model_name in chat_models:
        function_name: str = f"{component_name_friendly} [Model Ready '{model_name}']"
        request_started_at: float = perf_counter()
        request_payload = {
            "model": model_name,
            "messages": [{"role": "user", "content": model_details_prompt}],
            "max_tokens": 200,
        }
        payload: bytes = json.dumps(request_payload).encode("utf-8")

        run_logger.info(
            "===> [%s] Verifying readiness and model details at %s (model=%s) <===",
            test_case,
            chat_url,
            model_name,
        )

        try:
            headers: dict[str, str] = {
                "Content-Type": "application/json",
                "Authorization": f"Bearer {litellm_api_key}",
            }
            req = Request(chat_url, data=payload, headers=headers, method="POST")
            with urlopen(req, timeout=timeout_seconds) as response:
                status_code: int = response.status
                body: str = response.read().decode("utf-8")

            latency_ms: int = int((perf_counter() - request_started_at) * 1000)

            if status_code != 200:
                run_logger.error("--> %s readiness check returned non-200 status: %d", model_name, status_code)
                run_results.add_failed(
                    function_name,
                    f"endpoint={chat_url}; HTTP {status_code}",
                    latency_ms,
                    test_case=test_case,
                )
                continue

            data: dict = json.loads(body)
            choices: list = data.get("choices", [])

            if not choices:
                run_results.add_failed(
                    function_name,
                    f"endpoint={chat_url}; response contained no choices",
                    latency_ms,
                    test_case=test_case,
                )
                continue

            response_model: str = str(data.get("model", "")).strip()
            if not response_model:
                run_results.add_failed(
                    function_name,
                    f"endpoint={chat_url}; response context missing 'model'",
                    latency_ms,
                    test_case=test_case,
                )
                continue

            ready_models.append(model_name)
            response_model_safe: str = _to_console_safe_text(response_model)

            # Log the complete model info response for debugging if enabled, but always log a sanitized preview in the main message.
            if log_complete_response:
                logger.info("Complete model readiness response data: %s", json.dumps(data, indent=2))

            if not log_complete_response:
                run_logger.info(
                    "--->>> %s requested_model='%s' readiness verified in %d ms | response_model='%s'",
                    component_name_friendly,
                    model_name,
                    latency_ms,
                    response_model_safe,
                )

            run_results.add_passed(
                function_name,
                f"endpoint={chat_url}; requested_model={model_name}; response_model={response_model_safe}",
                latency_ms,
                test_case=test_case,
            )

        except HTTPError as e:
            latency_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.error("--> %s readiness check failed for model '%s' with HTTPError: %s", component_name_friendly, model_name, e)
            response_body = e.read().decode("utf-8") if e.fp else "No response body"
            masked_body = mask_sensitive_data(response_body)
            run_logger.debug("Response details: %s", masked_body)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={chat_url}; HTTPError: {e}", latency_ms, test_case=test_case)

        except URLError as e:
            latency_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.error("--> %s readiness check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={chat_url}; URLError: {e.reason}", latency_ms, test_case=test_case)

        except (OSError, ValueError, json.JSONDecodeError) as e:
            latency_ms: int = int((perf_counter() - request_started_at) * 1000)
            run_logger.error("--> %s readiness check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
            run_logger.debug("Traceback details:", exc_info=True)
            run_results.add_failed(function_name, f"endpoint={chat_url}; {type(e).__name__}: {e}", latency_ms, test_case=test_case)

    return ready_models


def check_model_latency(
    model_name: str,
    litellm_endpoint: str = LITELLM_ENDPOINT,
    litellm_api_key: str = LITELLM_API_KEY,
    timeout_seconds: int = LITELLM_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    run_perf_stats: LlmPerfStats = perf_stats,
    test_case: str = "TC-PERF-LITELLM-003",
    prompt_name: str | None = None,
    prompt_config: dict[str, Any] | None = None,
) -> None:
    """Measure response latency and token usage for a single chat-compatible model.

    Sends the REFERENCE_PROMPT (~1000 chars) via /v1/chat/completions and records:
      - Total response time (ms)
      - Input tokens (prompt_tokens from usage)
      - Output tokens (completion_tokens from usage)

    Security note: Uses the API key for authentication. Read-only inference call.
    """
    function_name: str = f"{component_name_friendly} [Latency '{model_name}']"
    chat_url: str = f"{litellm_endpoint}/v1/chat/completions"
    request_started_at: float = perf_counter()
    if prompt_config is None:
        prompt_config = DEFAULT_PERF_TEST_PROMPT

    if prompt_name is None:
        prompt_name = "Unknown prompt"
    test_prompt: str = str(prompt_config.get("prompt", ""))
    max_tokens: int = int(prompt_config.get("max_tokens", 200))

    run_logger.info(
        "===> [%s] Measuring %s latency at %s (model=%s) <===",
        test_case, component_name_friendly, chat_url, model_name,
    )

    request_payload: dict[str, Any] = {
        "model": model_name,
        "messages": [{"role": "user", "content": test_prompt}],
        "max_tokens": max_tokens,
    }

    # Enable extended thinking for Anthropic models matching the pattern whitelist
    if THINKING_ENABLED_ANTHROPIC_MODELS:
        if any(pattern in model_name for pattern in THINKING_ENABLED_PATTERNS):
            request_payload["thinking"] = {"type": "enabled", "budget_tokens": THINKING_BUDGET_TOKENS}
        elif any(pattern in model_name for pattern in THINKING_ADAPTIVE_PATTERNS):
            request_payload["thinking"] = {"type": "adaptive"}

    payload: bytes = json.dumps(request_payload).encode("utf-8")

    try:
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "Authorization": f"Bearer {litellm_api_key}",
        }
        req = Request(chat_url, data=payload, headers=headers, method="POST")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            run_logger.error("--> %s latency check returned non-200 status: %d", model_name, status_code)
            run_results.add_failed(
                function_name,
                f"endpoint={chat_url}; HTTP {status_code}",
                latency_ms,
                test_case=test_case,
            )
            return

        data: dict = json.loads(body)
        usage: dict = data.get("usage", {})
        prompt_tokens: int = usage.get("prompt_tokens", 0)
        completion_tokens: int = usage.get("completion_tokens", 0)
        total_tokens: int = usage.get("total_tokens", 0)
        choices: list = data.get("choices", [])

        if not choices:
            run_results.add_failed(
                function_name,
                f"endpoint={chat_url}; response contained no choices",
                latency_ms,
                test_case=test_case,
            )
            return

        response_content: str = str(choices[0].get("message", {}).get("content", ""))
        response_chars: int = len(response_content)


        response_preview_safe: str = _to_console_safe_text(response_content[:RESPONSE_CONTENT_LENGTH_FOR_LOGGING]) # Truncate preview to first RESPONSE_CONTENT_LENGTH_FOR_LOGGING chars for logging

        # Validate response against JSON schema if one is defined for this prompt
        validation_result: str = "-"
        response_schema = prompt_config.get("response_schema") if prompt_config else None
        custom_validator = prompt_config.get("custom_validator") if prompt_config else None
        if isinstance(response_schema, dict):
            validator_cb = cast(RuntimeValidator, custom_validator) if callable(custom_validator) else None
            validation_result = validate_json_response(response_content, response_schema, run_logger, validator_cb)

        run_perf_stats.add_entry(
            model_name=model_name,
            prompt_name=prompt_name,
            input_text=test_prompt,
            response_text=response_content,
            max_tokens=max_tokens,
            latency_ms=latency_ms,
            data=data,
            validation=validation_result,
        )

        run_logger.info(
            "--> %s model='%s', prompt='%s', max_tokens=%d, responded in %d ms | input_tokens=%d, output_tokens=%d, total_tokens=%d",
            component_name_friendly,
            model_name,
            prompt_name,
            max_tokens,
            latency_ms,
            prompt_tokens,
            completion_tokens,
            total_tokens,
        )

        run_logger.info(
            "--> Model response content (truncated to %d chars): >>%s ...<<",
            RESPONSE_CONTENT_LENGTH_FOR_LOGGING,
            response_preview_safe,
        )

        run_results.add_passed(
            function_name,
            (
                f"endpoint={chat_url}; prompt_name={prompt_name}; response_chars={response_chars}"
            ),
            latency_ms,
            test_case=test_case,
        )

    except HTTPError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s latency check failed for model '%s' with HTTPError: %s", component_name_friendly, model_name, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={chat_url}; HTTPError: {e}", latency_ms, test_case=test_case)

    except URLError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s latency check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={chat_url}; URLError: {e.reason}", latency_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s latency check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={chat_url}; {type(e).__name__}: {e}", latency_ms, test_case=test_case)


# ==========================================================================
# Main entry point
# ==========================================================================

def litellm_perf_main() -> None:
    """Main function for the LiteLLM performance/latency measurement script.

    Steps:
        1. Discover available models via /v1/models
        1.1. Verify model readiness and retrieve exact model details/version text
        2. Filter to chat-compatible models (exclude embedding models)
        3. Measure latency for each chat-compatible model
    """
    _base.context_info()

    # Step 1: Discover available models
    runtime_models: list[str] = check_models_endpoint()

    if not runtime_models:
        logger.info("No models discovered — skipping latency checks.")
        return

    # Step 2: Filter out embedding and auto models (keep only chat-compatible)
    chat_models: list[str] = [
        m for m in runtime_models
        if not (m.lower().startswith("cohere.embed-") or ".embed-" in m.lower() or "auto" in m.lower())
    ]

    # Step 3: Verify discovered models are ready and capture exact model details
    ready_models: list[str] = check_model_readiness_and_version(
        chat_models=chat_models,
        model_details_prompt=MODEL_DETAILS_PROMPT,
        log_complete_response=False,  # Enable detailed logging of model info responses for debugging
    )
    if ready_models:
        logger.info("Ready models discovered: %s", ready_models)
    else:
        logger.info("No ready models passed readiness check.")

    # Stop if only model discovery and readiness checks were requested (no latency measurements)
    # results.print_results()
    # return

    # Focusing on a predefined list of chat-compatible models for now
    # You can override this with all ready models or a specific subset as needed.
    # chat_models: list[str] = [
    #     # 'bedrock-claude-haiku-4-5',
    #     # 'bedrock-qwen.qwen3-vl-235b-a22b', 
    #     # 'qwen.qwen3-next-80b-a3b', 
    #     # 'gpt-4o',
    #     # 'gpt-4o-mini',
    #     # 'gpt-5-mini',
    #     # 'gpt-5.1-chat',
    #     # 'bedrock-claude-haiku-4-5'
    #     # 'azure-claude-sonnet-4-5',
    #     # 'bedrock-claude-sonnet-4-5',
    #     # 'bedrock-claude-sonnet-4-5-us',
    #     # 'azure-claude-sonnet-4-6', 
    #     # 'bedrock-claude-sonnet-4-6',
    #     # 'bedrock-claude-sonnet-4-6-us',
    #     # 'bedrock-claude-opus-4-7-us',
    #     #'bedrock-mantle-openai.gpt-oss-120b',
    #     'bedrock-mantle-qwen.qwen3-next-80b-a3b-instruct',
    #     ]   #ready_models

    if not chat_models:
        logger.info("No chat-compatible models found — skipping latency checks.")
        return

    logger.info("===>>> Running latency checks for %d chat-compatible model(s): %s, iterations: %d", len(chat_models), chat_models, LITELLM_LLM_MEASURE_COUNT)

    # Using multiple prompts for more comprehensive performance profiling across different input types/sizes
    selected_prompt_entries: list[tuple[str, dict[str, Any]]] = [
        (name, PERF_TEST_PROMPTS[name])
        for name in ["json expert"] #, "short", "medium", "long", "very long", "json", "json expert"
        if name in PERF_TEST_PROMPTS
    ]

    # Add the creative prompt to the selected prompts
    # MODEL_CREATIVE_PROMPT: Final[str] = "Write a creative story about a heroic AI named LiteLLM who saves the world from slow response times and high latency. The story should be around 5000 characters and include a thrilling adventure, a wise mentor, and a triumphant victory. Do not use markdown tables."
    # selected_prompt_entries: list[tuple[str, dict[str, Any]]] = [("Creative Story", {"group": 99, "prompt": MODEL_CREATIVE_PROMPT, "max_tokens": 5000})]

    if not selected_prompt_entries:
        logger.warning("No matching prompts found in PERF_TEST_PROMPTS for specified names!; using default prompt config!")
        selected_prompt_entries = [("Short 100 chars", DEFAULT_PERF_TEST_PROMPT)]

    for model_name in chat_models:
        for selected_prompt_name, selected_prompt_config in selected_prompt_entries:
            logger.info(
                "===> Measuring latency for model '%s' using prompt '%s'",
                model_name,
                selected_prompt_name,
            )
            for _ in range(0, LITELLM_LLM_MEASURE_COUNT):
                check_model_latency(
                    model_name=model_name,
                    prompt_name=selected_prompt_name,
                    prompt_config=selected_prompt_config,
                )

    # Step 4: Print and export perf stats summary
    perf_stats.print_summary()
    perf_stats.export_summary_csv(LITELLM_PERF_STATS_CSV)
    perf_stats.export_raw_responses_jsonl(LITELLM_RAW_RESPONSES_JSONL)

    # Print all results
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(litellm_perf_main))

