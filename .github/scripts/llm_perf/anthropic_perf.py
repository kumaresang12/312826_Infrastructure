"""Anthropic direct performance / latency measurement script.

Measures response time and token usage for Anthropic chat models
accessed directly via the Anthropic Messages API (no LiteLLM proxy).
Uses the same reference prompts as litellm_perf.py for comparable results.

Requires:
  - Network access to the Anthropic API (https://api.anthropic.com)
  - ANTHROPIC_API_KEY environment variable set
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

_ANTHROPIC_CONFIG: Final[dict[str, str]] = require_provider_values(
    "anthropic",
    ["api_endpoint", "api_key", "api_version"],
)
ANTHROPIC_API_ENDPOINT: Final[str] = _ANTHROPIC_CONFIG["api_endpoint"]
ANTHROPIC_API_KEY: Final[str] = _ANTHROPIC_CONFIG["api_key"]
ANTHROPIC_API_VERSION: Final[str] = _ANTHROPIC_CONFIG["api_version"]
ANTHROPIC_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("ANTHROPIC_CONNECTION_TIMEOUT", "600"))
ANTHROPIC_PERF_STATS_CSV: Final[str] = os.getenv("ANTHROPIC_PERF_STATS_CSV", ".github/scripts/__perf_results__/anthropic_perf_stats.csv")
ANTHROPIC_RAW_RESPONSES_JSONL: Final[str] = os.getenv("ANTHROPIC_RAW_RESPONSES_JSONL", ".github/scripts/__perf_results__/anthropic_raw_responses.jsonl")

ANTHROPIC_LLM_MEASURE_COUNT: Final[int] = int(os.getenv("ANTHROPIC_LLM_MEASURE_COUNT", "5"))
RESPONSE_CONTENT_LENGTH_FOR_LOGGING: Final[int] = int(os.getenv("RESPONSE_CONTENT_LENGTH_FOR_LOGGING", "300"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "anthropic_perf"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, ANTHROPIC_API_ENDPOINT)
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results
perf_stats = LlmPerfStats(logger, series_size=ANTHROPIC_LLM_MEASURE_COUNT)


def _to_console_safe_text(text: str) -> str:
    """Convert arbitrary Unicode text to an ASCII-safe representation for logging sinks."""
    return text.encode("ascii", errors="backslashreplace").decode("ascii")


def _anthropic_usage_to_openai_format(data: dict[str, Any]) -> dict[str, Any]:
    """Translate Anthropic Messages API response into the OpenAI-compatible usage shape
    expected by LlmPerfStats.add_entry().

    Anthropic usage keys:
      input_tokens, output_tokens, cache_creation_input_tokens, cache_read_input_tokens
    OpenAI-compatible keys expected by LlmPerfStats:
      usage.prompt_tokens, usage.completion_tokens, usage.total_tokens,
      usage.completion_tokens_details.reasoning_tokens / text_tokens,
      usage.prompt_tokens_details.cached_tokens / cache_creation_tokens
    """
    usage: dict[str, Any] = data.get("usage", {})
    input_tokens: int = usage.get("input_tokens", 0)
    output_tokens: int = usage.get("output_tokens", 0)

    return {
        "usage": {
            "prompt_tokens": input_tokens,
            "completion_tokens": output_tokens,
            "total_tokens": input_tokens + output_tokens,
            "completion_tokens_details": {
                "reasoning_tokens": 0,
                "text_tokens": output_tokens,
            },
            "prompt_tokens_details": {
                "cached_tokens": usage.get("cache_read_input_tokens", 0),
                "cache_creation_tokens": usage.get("cache_creation_input_tokens", 0),
            },
        },
    }


# ==========================================================================
# Check functions
# ==========================================================================

def check_model_readiness(
    model_name: str,
    model_details_prompt: str = MODEL_DETAILS_PROMPT,
    anthropic_endpoint: str = ANTHROPIC_API_ENDPOINT,
    anthropic_api_key: str = ANTHROPIC_API_KEY,
    timeout_seconds: int = ANTHROPIC_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PERF-ANTHRO-001",
) -> bool:
    """Verify that the model is accessible via the Anthropic Messages API.

    Returns:
        True if the model responded successfully, False otherwise.
    """
    messages_url: str = f"{anthropic_endpoint}/v1/messages"
    function_name: str = f"{component_name_friendly} [Model Ready '{model_name}']"
    request_started_at: float = perf_counter()

    if not anthropic_api_key:
        run_logger.info("===> Skipping readiness check (ANTHROPIC_API_KEY not set) <===")
        run_results.add_skipped(function_name, f"endpoint={messages_url}; ANTHROPIC_API_KEY not set", None, test_case=test_case)
        return False

    run_logger.info(
        "===> [%s] Verifying readiness of model '%s' at %s <===",
        test_case, model_name, messages_url,
    )

    request_payload = {
        "model": model_name,
        "max_tokens": 200,
        "messages": [{"role": "user", "content": model_details_prompt}],
    }
    payload: bytes = json.dumps(request_payload).encode("utf-8")

    try:
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "x-api-key": anthropic_api_key,
            "anthropic-version": ANTHROPIC_API_VERSION,
        }
        req = Request(messages_url, data=payload, headers=headers, method="POST")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            run_logger.error("--> %s readiness check returned non-200 status: %d", model_name, status_code)
            run_results.add_failed(function_name, f"endpoint={messages_url}; HTTP {status_code}", latency_ms, test_case=test_case)
            return False

        data: dict = json.loads(body)
        response_model: str = str(data.get("model", "")).strip()
        if not response_model:
            run_results.add_failed(function_name, f"endpoint={messages_url}; response context missing 'model'", latency_ms, test_case=test_case)
            return False

        response_model_safe: str = _to_console_safe_text(response_model)

        run_logger.info(
            "--->>> %s requested_model='%s' readiness verified in %d ms | response_model='%s'",
            component_name_friendly, model_name, latency_ms, response_model_safe,
        )

        run_results.add_passed(function_name, f"endpoint={messages_url}; requested_model={model_name}; response_model={response_model_safe}", latency_ms, test_case=test_case)
        return True

    except HTTPError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s readiness check failed for model '%s' with HTTPError: %s", component_name_friendly, model_name, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={messages_url}; HTTPError: {e}", latency_ms, test_case=test_case)

    except URLError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s readiness check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={messages_url}; URLError: {e.reason}", latency_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s readiness check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={messages_url}; {type(e).__name__}: {e}", latency_ms, test_case=test_case)

    return False


def check_model_latency(
    model_name: str,
    anthropic_endpoint: str = ANTHROPIC_API_ENDPOINT,
    anthropic_api_key: str = ANTHROPIC_API_KEY,
    timeout_seconds: int = ANTHROPIC_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    run_perf_stats: LlmPerfStats = perf_stats,
    test_case: str = "TC-PERF-ANTHRO-002",
    prompt_name: str | None = None,
    prompt_config: dict[str, Any] | None = None,
) -> None:
    """Measure response latency and token usage for a single Anthropic model.

    Sends the configured prompt via /v1/messages and records:
      - Total response time (ms)
      - Input tokens
      - Output tokens
    """
    function_name: str = f"{component_name_friendly} [Latency '{model_name}']"
    messages_url: str = f"{anthropic_endpoint}/v1/messages"
    request_started_at: float = perf_counter()
    if prompt_config is None:
        prompt_config = DEFAULT_PERF_TEST_PROMPT

    if prompt_name is None:
        prompt_name = "Unknown prompt"
    test_prompt: str = str(prompt_config.get("prompt", ""))
    max_tokens: int = int(prompt_config.get("max_tokens", 200))

    run_logger.info(
        "===> [%s] Measuring %s latency at %s (model=%s) <===",
        test_case, component_name_friendly, messages_url, model_name,
    )

    request_payload = {
        "model": model_name,
        "max_tokens": max_tokens,
        "messages": [{"role": "user", "content": test_prompt}],
    }
    payload: bytes = json.dumps(request_payload).encode("utf-8")

    try:
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "x-api-key": anthropic_api_key,
            "anthropic-version": ANTHROPIC_API_VERSION,
        }
        req = Request(messages_url, data=payload, headers=headers, method="POST")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            run_logger.error("--> %s latency check returned non-200 status: %d", model_name, status_code)
            run_results.add_failed(function_name, f"endpoint={messages_url}; HTTP {status_code}", latency_ms, test_case=test_case)
            return

        data: dict = json.loads(body)
        usage: dict = data.get("usage", {})
        input_tokens: int = usage.get("input_tokens", 0)
        output_tokens: int = usage.get("output_tokens", 0)
        total_tokens: int = input_tokens + output_tokens
        content_blocks: list = data.get("content", [])

        if not content_blocks:
            run_results.add_failed(function_name, f"endpoint={messages_url}; response contained no content blocks", latency_ms, test_case=test_case)
            return

        response_content: str = str(content_blocks[0].get("text", ""))
        response_chars: int = len(response_content)
        response_preview_safe: str = _to_console_safe_text(response_content[:RESPONSE_CONTENT_LENGTH_FOR_LOGGING]) # Truncate preview to first RESPONSE_CONTENT_LENGTH_FOR_LOGGING chars for logging

        # Validate response against JSON schema if one is defined for this prompt
        validation_result: str = "-"
        response_schema = prompt_config.get("response_schema") if prompt_config else None
        custom_validator = prompt_config.get("custom_validator") if prompt_config else None
        if isinstance(response_schema, dict):
            validator_cb = cast(RuntimeValidator, custom_validator) if callable(custom_validator) else None
            validation_result = validate_json_response(response_content, response_schema, run_logger, validator_cb)

        # Translate Anthropic usage to OpenAI-compatible format for LlmPerfStats
        openai_compat_data: dict[str, Any] = _anthropic_usage_to_openai_format(data)

        run_perf_stats.add_entry(
            model_name=model_name,
            prompt_name=prompt_name,
            input_text=test_prompt,
            response_text=response_content,
            max_tokens=max_tokens,
            latency_ms=latency_ms,
            data=openai_compat_data,
            validation=validation_result,
        )

        run_logger.info(
            "--> %s model='%s', prompt='%s', max_tokens=%d, responded in %d ms | input_tokens=%d, output_tokens=%d, total_tokens=%d",
            component_name_friendly, model_name, prompt_name, max_tokens,
            latency_ms, input_tokens, output_tokens, total_tokens,
        )

        run_logger.info(
            "--> Model response content (truncated to %d chars): >>%s ...<<",
            RESPONSE_CONTENT_LENGTH_FOR_LOGGING,
            response_preview_safe,
        )

        run_results.add_passed(
            function_name,
            f"endpoint={messages_url}; prompt_name={prompt_name}; response_chars={response_chars}",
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
        run_results.add_failed(function_name, f"endpoint={messages_url}; HTTPError: {e}", latency_ms, test_case=test_case)

    except URLError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s latency check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={messages_url}; URLError: {e.reason}", latency_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s latency check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={messages_url}; {type(e).__name__}: {e}", latency_ms, test_case=test_case)


# ==========================================================================
# Main entry point
# ==========================================================================

def anthropic_perf_main() -> None:
    """Main function for the Anthropic direct performance/latency measurement script.

    Steps:
        1. Verify ANTHROPIC_API_KEY is available
        2. Verify model readiness for each target model
        3. Measure latency for each ready model
        4. Print and export perf stats summary
    """
    _base.context_info()

    if not ANTHROPIC_API_KEY:
        logger.error("ANTHROPIC_API_KEY is not set — cannot run Anthropic perf tests.")
        return

    # Models to benchmark directly against the Anthropic API
    chat_models: list[str] = [
        "claude-sonnet-4-5",
        "claude-sonnet-4-6",
    ]

    # Step 1: Verify model readiness
    ready_models: list[str] = []
    for model_name in chat_models:
        if check_model_readiness(model_name=model_name):
            ready_models.append(model_name)

    if not ready_models:
        logger.info("No models passed readiness check — skipping latency measurements.")
        results.print_results()
        return

    logger.info(
        "===>>> Running latency checks for %d Anthropic model(s): %s, iterations: %d",
        len(ready_models), ready_models, ANTHROPIC_LLM_MEASURE_COUNT,
    )

    # Step 2: Select prompts for benchmarking
    selected_prompt_entries: list[tuple[str, dict[str, Any]]] = [
        (name, PERF_TEST_PROMPTS[name])
        for name in ["long"] #, "medium", "long", "very long"
        if name in PERF_TEST_PROMPTS
    ]

    if not selected_prompt_entries:
        logger.warning("No matching prompts found in PERF_TEST_PROMPTS; using default prompt config!")
        selected_prompt_entries = [("Short 100 chars", DEFAULT_PERF_TEST_PROMPT)]

    # Step 3: Measure latency for each ready model
    for model_name in ready_models:
        for selected_prompt_name, selected_prompt_config in selected_prompt_entries:
            logger.info(
                " ===> Measuring latency for model '%s' using prompt '%s'",
                model_name, selected_prompt_name,
            )
            for _ in range(ANTHROPIC_LLM_MEASURE_COUNT):
                check_model_latency(
                    model_name=model_name,
                    prompt_name=selected_prompt_name,
                    prompt_config=selected_prompt_config,
                )

    # Step 4: Print and export perf stats summary
    perf_stats.print_summary()
    perf_stats.export_summary_csv(ANTHROPIC_PERF_STATS_CSV)
    perf_stats.export_raw_responses_jsonl(ANTHROPIC_RAW_RESPONSES_JSONL)

    # Print all results
    results.print_results()


if __name__ == "__main__":
    sys.exit(_base.execute(anthropic_perf_main))

