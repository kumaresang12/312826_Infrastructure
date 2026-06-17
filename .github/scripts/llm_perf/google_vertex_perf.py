"""Google Vertex direct performance / latency measurement script.

Measures response time and token usage for Google models accessed directly
via Vertex AI publisher model endpoints (no LiteLLM proxy).
Uses the same reference prompts as litellm_perf.py for comparable results.

Flow:
  1. Discover available models from Vertex AI
  2. Verify which discovered models are callable for text generation
  3. Run latency measurements on all working models

Requires:
  - requests installed
  - google-auth installed
  - google_cloud_models.py service-account constants configured
  - Kubernetes tooling (kubectl) available on PATH (SanityBase dependency)
"""
# ---------------------------------------------------------------------------
# sys.path setup - must happen before importing local packages (utilities.*)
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

import requests                                      # noqa: E402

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
from google_cloud_models import (                    # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
    GCP_PROJECT_ID,
    GCP_VERTEX_LOCATION,
    get_available_vertex_models,
    get_vertex_access_token,
)


# ---------------------------------------------------------------------------
# Configuration - all values read from environment variables with fallbacks
# ---------------------------------------------------------------------------
GOOGLE_VERTEX_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("GOOGLE_VERTEX_CONNECTION_TIMEOUT", "600"))
GOOGLE_VERTEX_PERF_STATS_CSV: Final[str] = os.getenv("GOOGLE_VERTEX_PERF_STATS_CSV", ".github/scripts/__perf_results__/google_vertex_perf_stats.csv")
GOOGLE_VERTEX_RAW_RESPONSES_JSONL: Final[str] = os.getenv("GOOGLE_VERTEX_RAW_RESPONSES_JSONL", ".github/scripts/__perf_results__/google_vertex_raw_responses.jsonl")

GOOGLE_VERTEX_LLM_MEASURE_COUNT: Final[int] = int(os.getenv("GOOGLE_VERTEX_LLM_MEASURE_COUNT", "5"))
RESPONSE_CONTENT_LENGTH_FOR_LOGGING: Final[int] = int(os.getenv("RESPONSE_CONTENT_LENGTH_FOR_LOGGING", "300"))

# Component name for logging and results
COMPONENT_NAME: Final[str] = "google_vertex_perf"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, f"{GCP_VERTEX_LOCATION}-aiplatform.googleapis.com")
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results
perf_stats = LlmPerfStats(logger, series_size=GOOGLE_VERTEX_LLM_MEASURE_COUNT)


def _to_console_safe_text(text: str) -> str:
    """Convert arbitrary Unicode text to an ASCII-safe representation for logging sinks."""
    return text.encode("ascii", errors="backslashreplace").decode("ascii")


def _vertex_generate_content_url(model_name: str, location: str = GCP_VERTEX_LOCATION) -> str:
    """Build Vertex AI generateContent URL for a publisher model resource name."""
    return (
        f"https://{location}-aiplatform.googleapis.com/v1/"
        f"projects/{GCP_PROJECT_ID}/locations/{location}/{model_name}:generateContent"
    )


def _vertex_usage_to_openai_format(data: dict[str, Any]) -> dict[str, Any]:
    """Translate Vertex usageMetadata into OpenAI-compatible usage shape.

    Vertex usageMetadata keys seen in responses:
      promptTokenCount, candidatesTokenCount, totalTokenCount,
      cachedContentTokenCount
    """
    usage: dict[str, Any] = data.get("usageMetadata", {})
    input_tokens: int = int(usage.get("promptTokenCount", 0))
    output_tokens: int = int(usage.get("candidatesTokenCount", 0))
    total_tokens: int = int(usage.get("totalTokenCount", input_tokens + output_tokens))
    cached_tokens: int = int(usage.get("cachedContentTokenCount", 0))

    return {
        "usage": {
            "prompt_tokens": input_tokens,
            "completion_tokens": output_tokens,
            "total_tokens": total_tokens,
            "completion_tokens_details": {
                "reasoning_tokens": 0,
                "text_tokens": output_tokens,
            },
            "prompt_tokens_details": {
                "cached_tokens": cached_tokens,
                "cache_creation_tokens": 0,
            },
        },
    }


def _extract_candidate_text(data: dict[str, Any]) -> str:
    """Extract text content from the first Vertex candidate."""
    candidates: list[dict[str, Any]] = data.get("candidates", [])
    if not candidates:
        return ""

    first_candidate: dict[str, Any] = candidates[0]
    content: dict[str, Any] = first_candidate.get("content", {})
    parts: list[dict[str, Any]] = content.get("parts", [])
    text_parts: list[str] = [str(part.get("text", "")) for part in parts if part.get("text")]
    return "\n".join(text_parts).strip()


# ==========================================================================
# Check functions
# ==========================================================================

def check_model_readiness(
    model_name: str,
    access_token: str,
    model_details_prompt: str = MODEL_DETAILS_PROMPT,
    timeout_seconds: int = GOOGLE_VERTEX_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PERF-GOOGLE-001",
    log_complete_response: bool = False,
    max_output_tokens: int = 200,
) -> bool:
    """Verify that the model is accessible via Vertex generateContent.

    Returns:
        True if the model responded successfully, False otherwise.
    """
    function_name: str = f"{component_name_friendly} [Model Ready '{model_name}']"
    generate_url: str = _vertex_generate_content_url(model_name)
    request_started_at: float = perf_counter()

    run_logger.info(
        "===> [%s] Verifying readiness of model '%s' at %s <===",
        test_case, model_name, generate_url,
    )

    request_payload: dict[str, Any] = {
        "contents": [
            {
                "role": "user",
                "parts": [{"text": model_details_prompt}],
            }
        ],
        "generationConfig": {
            "maxOutputTokens": max_output_tokens,
            "temperature": 0.2,
        },
    }

    try:
        response = requests.post(
            generate_url,
            headers={
                "Authorization": f"Bearer {access_token}",
                "Content-Type": "application/json",
            },
            data=json.dumps(request_payload),
            timeout=timeout_seconds,
        )
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        if response.status_code != 200:
            masked_body: str = mask_sensitive_data(response.text[:1200])
            run_logger.debug("Model readiness non-200 body: %s", masked_body)
            run_results.add_failed(
                function_name,
                f"endpoint={generate_url}; HTTP {response.status_code}",
                latency_ms,
                test_case=test_case,
            )
            return False

        data: dict[str, Any] = response.json()
        response_model: str = str(data.get("model", data.get("modelVersion", ""))).strip()
        if not response_model:
            run_results.add_failed(
                function_name,
                f"endpoint={generate_url}; response context missing 'model'/'modelVersion'",
                latency_ms,
                test_case=test_case,
            )
            return False

        # Log the complete model info response for debugging if enabled, but always log a sanitized preview in the main message.
        if log_complete_response:
            logger.info("Complete model readiness response data: %s", json.dumps(data, indent=2))

        # Sanitize response model metadata for safe logging.
        response_model_safe: str = _to_console_safe_text(response_model)
        if not log_complete_response:
            run_logger.info(
                "--->>> %s requested_model='%s' readiness verified in %d ms | response_model='%s'",
                component_name_friendly, model_name, latency_ms, response_model_safe,
            )

        run_results.add_passed(
            function_name,
            f"endpoint={generate_url}; requested_model={model_name}; response_model={response_model_safe}",
            latency_ms,
            test_case=test_case,
        )
        return True

    except (requests.RequestException, OSError, ValueError, json.JSONDecodeError) as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error(
            "--> %s readiness check failed for model '%s' with %s: %s",
            component_name_friendly, model_name, type(e).__name__, e,
        )
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            function_name,
            f"endpoint={generate_url}; {type(e).__name__}: {e}",
            latency_ms,
            test_case=test_case,
        )

    return False


def check_model_latency(
    model_name: str,
    access_token: str,
    timeout_seconds: int = GOOGLE_VERTEX_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    run_perf_stats: LlmPerfStats = perf_stats,
    test_case: str = "TC-PERF-GOOGLE-002",
    prompt_name: str | None = None,
    prompt_config: dict[str, Any] | None = None,
) -> None:
    """Measure response latency and token usage for a single Vertex model."""
    function_name: str = f"{component_name_friendly} [Latency '{model_name}']"
    generate_url: str = _vertex_generate_content_url(model_name)
    request_started_at: float = perf_counter()

    if prompt_config is None:
        prompt_config = DEFAULT_PERF_TEST_PROMPT
    if prompt_name is None:
        prompt_name = "Unknown prompt"

    test_prompt: str = str(prompt_config.get("prompt", ""))
    max_tokens: int = int(prompt_config.get("max_tokens", 200))

    run_logger.info(
        "===> [%s] Measuring %s latency at %s (model=%s) <===",
        test_case, component_name_friendly, generate_url, model_name,
    )

    request_payload: dict[str, Any] = {
        "contents": [
            {
                "role": "user",
                "parts": [{"text": test_prompt}],
            }
        ],
        "generationConfig": {
            "maxOutputTokens": max_tokens,
            "temperature": 0.2,
        },
    }

    try:
        response = requests.post(
            generate_url,
            headers={
                "Authorization": f"Bearer {access_token}",
                "Content-Type": "application/json",
            },
            data=json.dumps(request_payload),
            timeout=timeout_seconds,
        )
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        if response.status_code != 200:
            masked_body: str = mask_sensitive_data(response.text[:1200])
            run_logger.debug("Model latency non-200 body: %s", masked_body)
            run_results.add_failed(
                function_name,
                f"endpoint={generate_url}; HTTP {response.status_code}",
                latency_ms,
                test_case=test_case,
            )
            return

        data: dict[str, Any] = response.json()
        usage: dict[str, Any] = data.get("usageMetadata", {})
        input_tokens: int = int(usage.get("promptTokenCount", 0))
        output_tokens: int = int(usage.get("candidatesTokenCount", 0))
        total_tokens: int = int(usage.get("totalTokenCount", input_tokens + output_tokens))

        response_content: str = _extract_candidate_text(data)
        if not response_content:
            run_results.add_failed(
                function_name,
                f"endpoint={generate_url}; response contained no text candidate",
                latency_ms,
                test_case=test_case,
            )
            return

        response_chars: int = len(response_content)
        response_preview_safe: str = _to_console_safe_text(response_content[:RESPONSE_CONTENT_LENGTH_FOR_LOGGING]) # Truncate preview to first RESPONSE_CONTENT_LENGTH_FOR_LOGGING chars for logging

        # Validate response against JSON schema if one is defined for this prompt
        validation_result: str = "-"
        response_schema = prompt_config.get("response_schema") if prompt_config else None
        custom_validator = prompt_config.get("custom_validator") if prompt_config else None
        if isinstance(response_schema, dict):
            validator_cb = cast(RuntimeValidator, custom_validator) if callable(custom_validator) else None
            validation_result = validate_json_response(response_content, response_schema, run_logger, validator_cb)

        # Translate Vertex usage to OpenAI-compatible format for LlmPerfStats
        openai_compat_data: dict[str, Any] = _vertex_usage_to_openai_format(data)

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
            component_name_friendly,
            model_name,
            prompt_name,
            max_tokens,
            latency_ms,
            input_tokens,
            output_tokens,
            total_tokens,
        )

        run_logger.info(
            "--> Model response content (truncated to %d chars): >>%s ...<<",
            RESPONSE_CONTENT_LENGTH_FOR_LOGGING,
            response_preview_safe,
        )

        run_results.add_passed(
            function_name,
            f"endpoint={generate_url}; prompt_name={prompt_name}; response_chars={response_chars}",
            latency_ms,
            test_case=test_case,
        )

    except (requests.RequestException, OSError, ValueError, json.JSONDecodeError) as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error(
            "--> %s latency check failed for model '%s' with %s: %s",
            component_name_friendly, model_name, type(e).__name__, e,
        )
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(
            function_name,
            f"endpoint={generate_url}; {type(e).__name__}: {e}",
            latency_ms,
            test_case=test_case,
        )


# ==========================================================================
# Main entry point
# ==========================================================================

def google_vertex_perf_main() -> None:
    """Main function for Google Vertex direct performance/latency measurement."""
    _base.context_info()

    # Step 0: Authenticate once and reuse token for all calls in this run.
    try:
        access_token: str = get_vertex_access_token()
    except Exception as e:
        logger.error("Failed to get Vertex access token: %s: %s", type(e).__name__, e)
        return

    # Step 1: Discover all available models.
    try:
        discovered_models: list[str] = get_available_vertex_models(location=GCP_VERTEX_LOCATION)
    except Exception as e:
        logger.error("Failed to discover Vertex models: %s: %s", type(e).__name__, e)
        return

    if not discovered_models:
        logger.info("No models discovered from Vertex model listing endpoint.")
        results.print_results()
        return

    logger.info(
        "===>>> Discovered %d Vertex model(s) for location '%s': %s",
        len(discovered_models), GCP_VERTEX_LOCATION, discovered_models,
    )

    # Step 2: Verify model readiness for each discovered model.
    # ready_models: list[str] = []
    # for model_name in discovered_models:
    #     if check_model_readiness(model_name=model_name, access_token=access_token):
    #         ready_models.append(model_name)

    # For initial perf testing, hardcode the known working model(s) to save time and costs.
    ready_models: list[str] = ["publishers/google/models/gemini-2.5-pro",]

    if not ready_models:
        logger.info("No models passed readiness check - skipping latency measurements.")
        results.print_results()
        return

    logger.info(
        "===>>> Running latency checks for %d Vertex model(s): %s, iterations: %d",
        len(ready_models), ready_models, GOOGLE_VERTEX_LLM_MEASURE_COUNT,
    )

    # Step 3: Select prompts for benchmarking.
    selected_prompt_entries: list[tuple[str, dict[str, Any]]] = [
        (name, PERF_TEST_PROMPTS[name])
        for name in ["long"]  # "short", "medium", "long", "very long"
        if name in PERF_TEST_PROMPTS
    ]

    if not selected_prompt_entries:
        logger.warning("No matching prompts found in PERF_TEST_PROMPTS; using default prompt config!")
        selected_prompt_entries = [("Short 100 chars", DEFAULT_PERF_TEST_PROMPT)]

    # Step 4: Measure latency for each ready model.
    for model_name in ready_models:
        for selected_prompt_name, selected_prompt_config in selected_prompt_entries:
            logger.info(
                " ===> Measuring latency for model '%s' using prompt '%s'",
                model_name,
                selected_prompt_name,
            )
            for _ in range(GOOGLE_VERTEX_LLM_MEASURE_COUNT):
                check_model_latency(
                    model_name=model_name,
                    access_token=access_token,
                    prompt_name=selected_prompt_name,
                    prompt_config=selected_prompt_config,
                )

    # Step 5: Print and export perf stats summary.
    perf_stats.print_summary()
    perf_stats.export_summary_csv(GOOGLE_VERTEX_PERF_STATS_CSV)
    perf_stats.export_raw_responses_jsonl(GOOGLE_VERTEX_RAW_RESPONSES_JSONL)

    # Print all results.
    results.print_results()


if __name__ == "__main__":

    # test_prompt: str = "Consider a post-apocalyptic world where nature has reclaimed urban areas. " \
    # "Describe a day in the life of a survivor navigating this new landscape, including interactions with any remaining technology or wildlife." \
    # "Provide vivid details and sensory descriptions to bring the scene to life." \
    # "Include a mix of action, emotion, and reflection in the survivor's experience." \
    # "Limit the response to around at least 150 words."

    # check_model_readiness(
    #     model_name="publishers/google/models/gemini-2.5-pro",
    #     access_token=get_vertex_access_token(),
    #     model_details_prompt=test_prompt,
    #     log_complete_response=True,
    #     max_output_tokens=5000,
    # )

    sys.exit(_base.execute(google_vertex_perf_main))

