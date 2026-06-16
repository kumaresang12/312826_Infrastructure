"""Azure OpenAI direct performance / latency measurement script.

Measures response time and token usage for GPT models accessed directly
via the Azure OpenAI Chat Completions API (no LiteLLM proxy).
Uses the same reference prompts as litellm_perf.py for comparable results.

Azure OpenAI exposes GPT models through the standard Chat Completions
endpoint at {resource}/openai/deployments/{deployment}/chat/completions,
authenticated with an API key.

Requires:
  - Network access to the Azure OpenAI endpoint
    - Local credentials file (.github/scripts/llm_perf/llm_perf_credentials.json)
                with azure_openai.api_endpoint, azure_openai.api_key,
                azure_openai.api_version
  - Kubernetes tooling (kubectl) available on PATH (SanityBase dependency)
"""
# ---------------------------------------------------------------------------
# sys.path setup — must happen before importing local packages (utilities.*)
# ---------------------------------------------------------------------------
import sys
import csv
import re
from pathlib import Path
from io import StringIO

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

# Standard-library imports
import json                                          # noqa: E402  # pylint: disable=wrong-import-position
import logging                                       # noqa: E402  # pylint: disable=wrong-import-position
import os                                            # noqa: E402  # pylint: disable=wrong-import-position
from datetime import datetime, timedelta, timezone   # noqa: E402  # pylint: disable=wrong-import-position
from time import perf_counter                        # noqa: E402  # pylint: disable=wrong-import-position
from typing import Any, Final, cast                  # noqa: E402  # pylint: disable=wrong-import-position
from urllib.request import urlopen, Request          # noqa: E402  # pylint: disable=wrong-import-position
from urllib.error import HTTPError, URLError         # noqa: E402  # pylint: disable=wrong-import-position

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data    # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
try:
    # Package-import mode (e.g., Lambda handler "llm_perf.azure_openai_perf.lambda_handler")
    from . import llm_perf_stats as _llm_perf_stats  # type: ignore[attr-defined]  # noqa: E402
    from . import litellm_perf_prompts as _prompts   # type: ignore[attr-defined]  # noqa: E402
    from .llm_perf_credentials_helper import require_provider_values  # type: ignore[attr-defined]  # noqa: E402
except ImportError:
    # Script mode (local runs from this folder)
    import llm_perf_stats as _llm_perf_stats         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
    import litellm_perf_prompts as _prompts          # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
    from llm_perf_credentials_helper import require_provider_values  # noqa: E402  # pylint: disable=wrong-import-position disable=import-error

LlmPerfStats = _llm_perf_stats.LlmPerfStats
DEFAULT_PERF_TEST_PROMPT = _prompts.DEFAULT_PERF_TEST_PROMPT
MODEL_DETAILS_PROMPT = _prompts.MODEL_DETAILS_PROMPT
PERF_TEST_PROMPTS = _prompts.PERF_TEST_PROMPTS
RuntimeValidator = _prompts.RuntimeValidator
validate_json_response = _prompts.validate_json_response

# ---------------------------------------------------------------------------
# Configuration — all values read from environment variables with fallbacks
# ---------------------------------------------------------------------------

OUTFILE_NAME: Final[str] = "azure_openai_perf"

_AZURE_OPENAI_CONFIG: Final[dict[str, str]] = require_provider_values(
    "azure_openai",
    ["api_endpoint", "api_key", "api_version"],
)
AZURE_OPENAI_ENDPOINT: Final[str] = _AZURE_OPENAI_CONFIG["api_endpoint"]
AZURE_OPENAI_API_KEY: Final[str] = _AZURE_OPENAI_CONFIG["api_key"]
AZURE_OPENAI_API_VERSION: Final[str] = _AZURE_OPENAI_CONFIG["api_version"]

AZURE_OPENAI_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("AZURE_OPENAI_CONNECTION_TIMEOUT", "600"))
AZURE_OPENAI_PERF_STATS_CSV: Final[str] = os.getenv("AZURE_OPENAI_PERF_STATS_CSV", f".github/scripts/__perf_results__/{OUTFILE_NAME}_stats.csv")
AZURE_OPENAI_RAW_RESPONSES_JSONL: Final[str] = os.getenv("AZURE_OPENAI_RAW_RESPONSES_JSONL", f".github/scripts/__perf_results__/{OUTFILE_NAME}_raw_responses.jsonl")

# Number of times to repeat each prompt/model combination for performance measurement (for more stable averages)
DEFAULT_LLM_MEASURE_COUNT: Final[int] = int(os.getenv("AZURE_OPENAI_LLM_MEASURE_COUNT", "2"))

# Default chat models used when no override is provided
DEFAULT_CHAT_MODELS: Final[list[str]] = [
    "gpt-4o",
    "gpt-4o-mini",
    #"gpt-5-mini",
    #"gpt-5.1-chat",
]

# Default prompt names used when no override is provided
DEFAULT_PROMPT_NAMES: Final[list[str]] = ["short"]  # Options: "short", "medium", "long", "very long"

RESPONSE_CONTENT_LENGTH_FOR_LOGGING: Final[int] = int(os.getenv("RESPONSE_CONTENT_LENGTH_FOR_LOGGING", "300"))

_S3_EXPORT_CONFIG: dict[str, str] = require_provider_values(
    "s3_bucket",
    ["bucket", "prefix_raw", "prefix_daily"],
)

# S3 bucket and prefixes for exporting results (must have write permissions in the target bucket)
PERF_S3_BUCKET: Final[str] = os.getenv("PERF_S3_BUCKET", _S3_EXPORT_CONFIG["bucket"])
PERF_S3_PREFIX_RAW: Final[str] = os.getenv("PERF_S3_PREFIX_RAW", _S3_EXPORT_CONFIG["prefix_raw"])
PERF_S3_PREFIX_DAILY: Final[str] = os.getenv("PERF_S3_PREFIX_DAILY", _S3_EXPORT_CONFIG["prefix_daily"])

# Component name for logging and results
COMPONENT_NAME: Final[str] = "azure_openai_perf"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, AZURE_OPENAI_ENDPOINT or "https://not-configured.openai.azure.com")
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results

_s3_client: Any = None


def _to_console_safe_text(text: str) -> str:
    """Convert arbitrary Unicode text to an ASCII-safe representation for logging sinks."""
    return text.encode("ascii", errors="backslashreplace").decode("ascii")


def _build_chat_completions_url(azure_endpoint: str, deployment_name: str, api_version: str) -> str:
    """Build the Azure OpenAI Chat Completions URL for a given deployment.

    Azure OpenAI exposes GPT models at:
      POST {endpoint}/openai/deployments/{deployment}/chat/completions?api-version={version}
    """
    base = azure_endpoint.rstrip("/")
    return f"{base}/openai/deployments/{deployment_name}/chat/completions?api-version={api_version}"


# GPT-5 family models require 'max_completion_tokens' instead of 'max_tokens'.
_MAX_COMPLETION_TOKENS_MODELS: set[str] = {"gpt-5", "gpt-5-mini", "gpt-5.1-chat"}


def _max_tokens_payload(model_name: str, max_tokens: int) -> dict[str, int]:
    """Return the correct max-tokens parameter for the model."""
    if model_name in _MAX_COMPLETION_TOKENS_MODELS:
        return {"max_completion_tokens": max_tokens}
    return {"max_tokens": max_tokens}


def _get_s3_client() -> Any:
    """Return a cached boto3 S3 client, creating it on first call."""
    global _s3_client  # noqa: PLW0603
    if _s3_client is None:
        try:
            import boto3  # noqa: E402  # pylint: disable=import-outside-toplevel
            _s3_client = boto3.client("s3")
        except ImportError:
            logger.error("boto3 is not installed. Install it with: pip install boto3")
            raise
    return _s3_client


def _upload_file_to_s3(local_path: Path, bucket: str, key: str) -> None:
    """Upload a local file to S3 with server-side encryption."""
    body = local_path.read_bytes()

    _get_s3_client().put_object(
        Bucket=bucket,
        Key=key,
        Body=body,
        ContentType="text/plain",
        ServerSideEncryption="AES256",
    )


def _upload_text_to_s3(text: str, bucket: str, key: str, content_type: str) -> None:
    """Upload text content to S3 with server-side encryption."""
    _get_s3_client().put_object(
        Bucket=bucket,
        Key=key,
        Body=text.encode("utf-8"),
        ContentType=content_type,
        ServerSideEncryption="AES256",
    )


def _seconds_to_next_utc_midnight(now_utc: datetime) -> int:
    """Return whole seconds remaining until next UTC midnight."""
    tomorrow = (now_utc + timedelta(days=1)).date()
    next_midnight = datetime.combine(tomorrow, datetime.min.time(), tzinfo=timezone.utc)
    return int((next_midnight - now_utc).total_seconds())


def _list_s3_keys(bucket: str, prefix: str) -> list[str]:
    """List all object keys in S3 under a prefix."""
    paginator = _get_s3_client().get_paginator("list_objects_v2")
    keys: list[str] = []
    for page in paginator.paginate(Bucket=bucket, Prefix=prefix):
        for obj in page.get("Contents", []):
            key = str(obj.get("Key", ""))
            if key:
                keys.append(key)
    return keys


def _get_s3_text(bucket: str, key: str) -> str:
    """Fetch S3 object and return its UTF-8 decoded text content."""
    response = _get_s3_client().get_object(Bucket=bucket, Key=key)
    body_bytes: bytes = response["Body"].read()
    return body_bytes.decode("utf-8")


def _extract_model_slug_from_key(s3_key: str) -> str:
    """Extract model slug from a raw artifact S3 key.

    Raw keys follow the pattern:
        {prefix}/{day}/{OUTFILE_NAME}_{model_slug}_{HHMMSS}_stats.csv
        {prefix}/{day}/{OUTFILE_NAME}_{model_slug}_{HHMMSS}_raw_responses.jsonl
    Returns 'unknown-model' if the slug cannot be determined.
    """
    filename = s3_key.rsplit("/", 1)[-1]
    prefix = f"{OUTFILE_NAME}_"
    if not filename.startswith(prefix):
        return "unknown-model"
    remainder = filename[len(prefix):]  # e.g. "gpt-4o_143022_stats.csv"
    # The timestamp is a 6-digit group before the final suffix
    match = re.match(r"^(.+)_\d{6}_(stats\.csv|raw_responses\.jsonl)$", remainder)
    if match:
        return match.group(1)
    return "unknown-model"


def _merge_raw_day_artifacts_to_daily(day_folder: str) -> dict[str, Any]:
    """Merge raw CSV/JSONL artifacts for one day into per-model daily S3 outputs."""
    raw_prefix = f"{PERF_S3_PREFIX_RAW.rstrip('/')}/{day_folder}/"
    daily_prefix = f"{PERF_S3_PREFIX_DAILY.rstrip('/')}/{day_folder}/"

    all_keys = _list_s3_keys(PERF_S3_BUCKET, raw_prefix)
    csv_keys = sorted([k for k in all_keys if k.endswith("_stats.csv")])
    jsonl_keys = sorted([k for k in all_keys if k.endswith("_raw_responses.jsonl")])

    if not csv_keys and not jsonl_keys:
        return {
            "merged": False,
            "reason": "no-raw-artifacts",
            "raw_prefix": raw_prefix,
            "csv_files": 0,
            "jsonl_files": 0,
        }

    # Group keys by model slug
    csv_by_model: dict[str, list[str]] = {}
    for key in csv_keys:
        slug = _extract_model_slug_from_key(key)
        csv_by_model.setdefault(slug, []).append(key)

    jsonl_by_model: dict[str, list[str]] = {}
    for key in jsonl_keys:
        slug = _extract_model_slug_from_key(key)
        jsonl_by_model.setdefault(slug, []).append(key)

    all_model_slugs = sorted(set(list(csv_by_model.keys()) + list(jsonl_by_model.keys())))
    merge_ts = datetime.now(timezone.utc).strftime("%H%M%S")

    per_model_results: dict[str, dict[str, Any]] = {}
    total_csv_rows = 0
    total_jsonl_lines = 0

    for model_slug in all_model_slugs:
        model_csv_keys = csv_by_model.get(model_slug, [])
        model_jsonl_keys = jsonl_by_model.get(model_slug, [])

        merged_csv_key = f"{daily_prefix}{OUTFILE_NAME}_{model_slug}_{day_folder}_{merge_ts}_merged_stats.csv"
        merged_jsonl_key = f"{daily_prefix}{OUTFILE_NAME}_{model_slug}_{day_folder}_{merge_ts}_merged_raw_responses.jsonl"

        model_csv_rows = 0
        if model_csv_keys:
            csv_buffer = StringIO()
            writer = csv.DictWriter(csv_buffer, fieldnames=list(LlmPerfStats.ENTRY_KEYS))
            writer.writeheader()
            for key in model_csv_keys:
                csv_text = _get_s3_text(PERF_S3_BUCKET, key)
                reader = csv.DictReader(StringIO(csv_text))
                for row in reader:
                    writer.writerow({field: row.get(field, "") for field in LlmPerfStats.ENTRY_KEYS})
                    model_csv_rows += 1

            _upload_text_to_s3(
                text=csv_buffer.getvalue(),
                bucket=PERF_S3_BUCKET,
                key=merged_csv_key,
                content_type="text/csv",
            )

        model_jsonl_lines = 0
        if model_jsonl_keys:
            merged_jsonl_chunks: list[str] = []
            for key in model_jsonl_keys:
                jsonl_text = _get_s3_text(PERF_S3_BUCKET, key)
                lines = [line for line in jsonl_text.splitlines() if line.strip()]
                merged_jsonl_chunks.extend(lines)

            model_jsonl_lines = len(merged_jsonl_chunks)
            merged_jsonl_text = "\n".join(merged_jsonl_chunks)
            if merged_jsonl_text:
                merged_jsonl_text += "\n"

            _upload_text_to_s3(
                text=merged_jsonl_text,
                bucket=PERF_S3_BUCKET,
                key=merged_jsonl_key,
                content_type="application/x-ndjson",
            )

        total_csv_rows += model_csv_rows
        total_jsonl_lines += model_jsonl_lines

        per_model_results[model_slug] = {
            "csv_files": len(model_csv_keys),
            "jsonl_files": len(model_jsonl_keys),
            "merged_csv_rows": model_csv_rows,
            "merged_jsonl_lines": model_jsonl_lines,
            "merged_csv_key": merged_csv_key if model_csv_keys else None,
            "merged_jsonl_key": merged_jsonl_key if model_jsonl_keys else None,
        }

    return {
        "merged": True,
        "raw_prefix": raw_prefix,
        "daily_prefix": daily_prefix,
        "model_count": len(all_model_slugs),
        "csv_files": len(csv_keys),
        "jsonl_files": len(jsonl_keys),
        "merged_csv_rows": total_csv_rows,
        "merged_jsonl_lines": total_jsonl_lines,
        "per_model": per_model_results,
    }


def _model_slug(model_name: str) -> str:
    """Return filesystem/S3 safe model slug."""
    return re.sub(r"[^a-zA-Z0-9._-]+", "-", model_name).strip("-") or "unknown-model"


def _export_perf_outputs(
    output_target: str,
    model_name: str,
    model_perf_stats: LlmPerfStats,
) -> dict[str, Any]:
    """Export one model's perf artifacts to local filesystem or S3."""
    target = output_target.lower().strip()
    if target not in {"local", "s3"}:
        raise ValueError(f"Unsupported output_target '{output_target}'. Use 'local' or 's3'.")

    model_slug = _model_slug(model_name)

    # output to local filesystem
    if target == "local":
        base_csv_path = Path(AZURE_OPENAI_PERF_STATS_CSV)
        base_jsonl_path = Path(AZURE_OPENAI_RAW_RESPONSES_JSONL)

        csv_path = base_csv_path.with_name(f"{base_csv_path.stem}_{model_slug}{base_csv_path.suffix}")
        jsonl_path = base_jsonl_path.with_name(f"{base_jsonl_path.stem}_{model_slug}{base_jsonl_path.suffix}")

        csv_path = model_perf_stats.export_summary_csv(csv_path)
        jsonl_path = model_perf_stats.export_raw_responses_jsonl(jsonl_path)
        return {
            "output_target": "local",
            "model_name": model_name,
            "csv_path": str(csv_path),
            "jsonl_path": str(jsonl_path),
        }

    # output to AWS S3 bucket
    run_dt = datetime.now(timezone.utc)
    day_folder = run_dt.strftime("%y%m%d")
    run_hms = run_dt.strftime("%H%M%S")
    tmp_csv = Path("/tmp") / f"azure_openai_perf_stats_{model_slug}.csv"
    tmp_jsonl = Path("/tmp") / f"azure_openai_raw_responses_{model_slug}.jsonl"

    model_perf_stats.export_summary_csv(tmp_csv)
    model_perf_stats.export_raw_responses_jsonl(tmp_jsonl)

    s3_csv_key = f"{PERF_S3_PREFIX_RAW.rstrip('/')}/{day_folder}/{OUTFILE_NAME}_{model_slug}_{run_hms}_stats.csv"
    s3_jsonl_key = f"{PERF_S3_PREFIX_RAW.rstrip('/')}/{day_folder}/{OUTFILE_NAME}_{model_slug}_{run_hms}_raw_responses.jsonl"

    _upload_file_to_s3(tmp_csv, PERF_S3_BUCKET, s3_csv_key)
    _upload_file_to_s3(tmp_jsonl, PERF_S3_BUCKET, s3_jsonl_key)

    return {
        "output_target": "s3",
        "model_name": model_name,
        "s3_bucket": PERF_S3_BUCKET,
        "s3_csv_key": s3_csv_key,
        "s3_jsonl_key": s3_jsonl_key,
    }


# ==========================================================================
# Check functions
# ==========================================================================

def check_model_readiness(
    model_name: str,
    model_details_prompt: str = MODEL_DETAILS_PROMPT,
    azure_endpoint: str = AZURE_OPENAI_ENDPOINT,
    azure_api_key: str = AZURE_OPENAI_API_KEY,
    api_version: str = AZURE_OPENAI_API_VERSION,
    timeout_seconds: int = AZURE_OPENAI_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PERF-AZURE-OPENAI-001",
) -> bool:
    """Verify that the model deployment is accessible via Azure OpenAI Chat Completions API.

    Returns:
        True if the model responded successfully, False otherwise.
    """
    completions_url: str = _build_chat_completions_url(azure_endpoint, model_name, api_version)
    function_name: str = f"{component_name_friendly} [Model Ready '{model_name}']"
    request_started_at: float = perf_counter()

    if not azure_api_key:
        run_logger.info("===> Skipping readiness check (AZURE_OPENAI_API_KEY not set) <===")
        run_results.add_skipped(function_name, f"endpoint={completions_url}; AZURE_OPENAI_API_KEY not set", None, test_case=test_case)
        return False

    if not azure_endpoint:
        run_logger.info("===> Skipping readiness check (AZURE_OPENAI_ENDPOINT not set) <===")
        run_results.add_skipped(function_name, "AZURE_OPENAI_ENDPOINT not set", None, test_case=test_case)
        return False

    run_logger.info(
        "===> [%s] Verifying readiness of model '%s' at %s <===",
        test_case, model_name, completions_url,
    )

    request_payload = {
        **_max_tokens_payload(model_name, 200),
        "messages": [{"role": "user", "content": model_details_prompt}],
    }
    payload: bytes = json.dumps(request_payload).encode("utf-8")

    try:
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "api-key": azure_api_key,
        }
        req = Request(completions_url, data=payload, headers=headers, method="POST")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            run_logger.error("--> %s readiness check returned non-200 status: %d", model_name, status_code)
            run_results.add_failed(function_name, f"endpoint={completions_url}; HTTP {status_code}", latency_ms, test_case=test_case)
            return False

        data: dict = json.loads(body)
        response_model: str = str(data.get("model", "")).strip()
        if not response_model:
            run_results.add_failed(function_name, f"endpoint={completions_url}; response missing 'model'", latency_ms, test_case=test_case)
            return False

        response_model_safe: str = _to_console_safe_text(response_model)

        run_logger.info(
            "--->>> %s requested_model='%s' readiness verified in %d ms | response_model='%s'",
            component_name_friendly, model_name, latency_ms, response_model_safe,
        )

        run_results.add_passed(function_name, f"endpoint={completions_url}; requested_model={model_name}; response_model={response_model_safe}", latency_ms, test_case=test_case)
        return True

    except HTTPError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s readiness check failed for model '%s' with HTTPError: %s", component_name_friendly, model_name, e)
        response_body = e.read().decode("utf-8") if e.fp else "No response body"
        masked_body = mask_sensitive_data(response_body)
        run_logger.debug("Response details: %s", masked_body)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={completions_url}; HTTPError: {e}", latency_ms, test_case=test_case)

    except URLError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s readiness check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={completions_url}; URLError: {e.reason}", latency_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s readiness check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={completions_url}; {type(e).__name__}: {e}", latency_ms, test_case=test_case)

    return False


def check_model_latency(
    model_name: str,
    azure_endpoint: str = AZURE_OPENAI_ENDPOINT,
    azure_api_key: str = AZURE_OPENAI_API_KEY,
    api_version: str = AZURE_OPENAI_API_VERSION,
    timeout_seconds: int = AZURE_OPENAI_CONNECTION_TIMEOUT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    run_perf_stats: LlmPerfStats | None = None,
    test_case: str = "TC-PERF-AZURE-OPENAI-002",
    prompt_name: str | None = None,
    prompt_config: dict[str, Any] | None = None,
) -> None:
    """Measure response latency and token usage for a single GPT model via Azure OpenAI.

    Sends the configured prompt via the Azure OpenAI Chat Completions endpoint
    and records:
      - Total response time (ms)
      - Input tokens
      - Output tokens
    """
    function_name: str = f"{component_name_friendly} [Latency '{model_name}']"
    completions_url: str = _build_chat_completions_url(azure_endpoint, model_name, api_version)
    request_started_at: float = perf_counter()
    if prompt_config is None:
        prompt_config = DEFAULT_PERF_TEST_PROMPT

    if prompt_name is None:
        prompt_name = "Unknown prompt"
    if run_perf_stats is None:
        raise ValueError("run_perf_stats must be provided for model-specific stats collection")

    test_prompt: str = str(prompt_config.get("prompt", ""))
    max_tokens: int = int(prompt_config.get("max_tokens", 200))

    run_logger.info(
        "===> [%s] Measuring %s latency at %s (model=%s) <===",
        test_case, component_name_friendly, completions_url, model_name,
    )

    request_payload = {
        **_max_tokens_payload(model_name, max_tokens),
        "messages": [{"role": "user", "content": test_prompt}],
    }
    payload: bytes = json.dumps(request_payload).encode("utf-8")

    try:
        headers: dict[str, str] = {
            "Content-Type": "application/json",
            "api-key": azure_api_key,
        }
        req = Request(completions_url, data=payload, headers=headers, method="POST")
        with urlopen(req, timeout=timeout_seconds) as response:
            status_code: int = response.status
            body: str = response.read().decode("utf-8")

        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        if status_code != 200:
            run_logger.error("--> %s latency check returned non-200 status: %d", model_name, status_code)
            run_results.add_failed(function_name, f"endpoint={completions_url}; HTTP {status_code}", latency_ms, test_case=test_case)
            return

        data: dict = json.loads(body)
        usage: dict = data.get("usage", {})
        prompt_tokens: int = usage.get("prompt_tokens", 0)
        completion_tokens: int = usage.get("completion_tokens", 0)
        total_tokens: int = usage.get("total_tokens", prompt_tokens + completion_tokens)
        choices: list = data.get("choices", [])

        if not choices:
            run_results.add_failed(function_name, f"endpoint={completions_url}; response contained no choices", latency_ms, test_case=test_case)
            return

        response_content: str = str(choices[0].get("message", {}).get("content", ""))
        response_chars: int = len(response_content)
        response_preview_safe: str = _to_console_safe_text(response_content[:RESPONSE_CONTENT_LENGTH_FOR_LOGGING])

        # Validate response against JSON schema if one is defined for this prompt
        validation_result: str = "-"
        response_schema = prompt_config.get("response_schema") if prompt_config else None
        custom_validator = prompt_config.get("custom_validator") if prompt_config else None
        if isinstance(response_schema, dict):
            validator_cb = cast(RuntimeValidator, custom_validator) if callable(custom_validator) else None
            validation_result = validate_json_response(response_content, response_schema, run_logger, validator_cb)

        # Azure OpenAI response is already in OpenAI-compatible format
        openai_compat_data: dict[str, Any] = {
            "usage": {
                "prompt_tokens": prompt_tokens,
                "completion_tokens": completion_tokens,
                "total_tokens": total_tokens,
                "completion_tokens_details": {
                    "reasoning_tokens": usage.get("completion_tokens_details", {}).get("reasoning_tokens", 0) if isinstance(usage.get("completion_tokens_details"), dict) else 0,
                    "text_tokens": completion_tokens,
                },
                "prompt_tokens_details": {
                    "cached_tokens": usage.get("prompt_tokens_details", {}).get("cached_tokens", 0) if isinstance(usage.get("prompt_tokens_details"), dict) else 0,
                    "cache_creation_tokens": 0,
                },
            },
        }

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
            "--> %s model='%s', prompt='%s', max_tokens=%d, responded in %d ms | prompt_tokens=%d, completion_tokens=%d, total_tokens=%d",
            component_name_friendly, model_name, prompt_name, max_tokens,
            latency_ms, prompt_tokens, completion_tokens, total_tokens,
        )

        run_logger.info(
            "--> Model response content (truncated to %d chars): >>%s ...<<",
            RESPONSE_CONTENT_LENGTH_FOR_LOGGING,
            response_preview_safe,
        )

        run_results.add_passed(
            function_name,
            f"endpoint={completions_url}; prompt_name={prompt_name}; response_chars={response_chars}",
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
        run_results.add_failed(function_name, f"endpoint={completions_url}; HTTPError: {e}", latency_ms, test_case=test_case)

    except URLError as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s latency check failed for model '%s': %s", component_name_friendly, model_name, e.reason)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={completions_url}; URLError: {e.reason}", latency_ms, test_case=test_case)

    except (OSError, ValueError, json.JSONDecodeError) as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        run_logger.error("--> %s latency check failed for model '%s' with %s: %s", component_name_friendly, model_name, type(e).__name__, e)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"endpoint={completions_url}; {type(e).__name__}: {e}", latency_ms, test_case=test_case)


# ==========================================================================
# Main entry point
# ==========================================================================

def azure_openai_perf_main(
    output_target: str = "local",
    chat_models: list[str] | None = None,
    prompt_names: list[str] | None = None,
    measure_count: int | None = None,
) -> dict[str, Any]:
    """Main function for the Azure OpenAI direct performance/latency measurement script.

    Steps:
        1. Verify AZURE_OPENAI_ENDPOINT and AZURE_OPENAI_API_KEY are available
        2. Verify model readiness for each target model
        3. Measure latency for each ready model
        4. Print and export perf stats summary

    Args:
        output_target: 'local' to write files to filesystem, 's3' to upload artifacts to S3.
        chat_models: List of model deployment names to benchmark. Defaults to DEFAULT_CHAT_MODELS.
        prompt_names: List of prompt names from PERF_TEST_PROMPTS to use. Defaults to DEFAULT_PROMPT_NAMES.
        measure_count: Number of iterations per model/prompt. Defaults to DEFAULT_LLM_MEASURE_COUNT.

    Returns:
        Dict describing export destination and artifact paths/keys.
    """
    _base.context_info()

    # Resolve configurable parameters
    effective_models: list[str] = chat_models if chat_models is not None else list(DEFAULT_CHAT_MODELS)
    effective_prompts: list[str] = prompt_names if prompt_names is not None else list(DEFAULT_PROMPT_NAMES)
    effective_measure_count: int = measure_count if measure_count is not None else DEFAULT_LLM_MEASURE_COUNT

    logger.info(
        "Config: models=%s, prompts=%s, measure_count=%d, output_target=%s",
        effective_models, effective_prompts, effective_measure_count, output_target,
    )

    if not AZURE_OPENAI_ENDPOINT:
        logger.error("AZURE_OPENAI_ENDPOINT is not set — cannot run Azure OpenAI perf tests.")
        return {"status": "failed", "reason": "azure-openai-endpoint-missing"}

    if not AZURE_OPENAI_API_KEY:
        logger.error("AZURE_OPENAI_API_KEY is not set — cannot run Azure OpenAI perf tests.")
        return {"status": "failed", "reason": "azure-openai-api-key-missing"}

    # Step 1: Verify model readiness
    ready_models: list[str] = []
    for model_name in effective_models:
        if check_model_readiness(model_name=model_name):
            ready_models.append(model_name)

    if not ready_models:
        logger.info("No models passed readiness check — skipping latency measurements.")
        results.print_results()
        return {"status": "no-ready-models", "ready_models": []}

    logger.info(
        "===>>> Running latency checks for %d Azure OpenAI model(s): %s, iterations: %d",
        len(ready_models), ready_models, effective_measure_count,
    )

    # Step 2: Select prompts for benchmarking
    selected_prompt_entries: list[tuple[str, dict[str, Any]]] = [
        (name, PERF_TEST_PROMPTS[name])
        for name in effective_prompts
        if name in PERF_TEST_PROMPTS
    ]

    if not selected_prompt_entries:
        logger.warning("No matching prompts found in PERF_TEST_PROMPTS; using default prompt config!")
        selected_prompt_entries = [("Short 100 chars", DEFAULT_PERF_TEST_PROMPT)]

    # Step 3: Measure latency for each ready model with model-specific stats/counters
    per_model_stats: dict[str, LlmPerfStats] = {
        model_name: LlmPerfStats(logger, series_size=effective_measure_count)
        for model_name in ready_models
    }

    for model_name in ready_models:
        for selected_prompt_name, selected_prompt_config in selected_prompt_entries:
            logger.info(
                " ===> Measuring latency for model '%s' using prompt '%s'",
                model_name, selected_prompt_name,
            )
            for _ in range(effective_measure_count):
                check_model_latency(
                    model_name=model_name,
                    prompt_name=selected_prompt_name,
                    prompt_config=selected_prompt_config,
                    run_perf_stats=per_model_stats[model_name],
                )

    # Step 4: Print and export per-model perf stats summaries
    exports_by_model: dict[str, dict[str, Any]] = {}
    for model_name in ready_models:
        model_stats = per_model_stats[model_name]
        model_stats.print_summary()
        exports_by_model[model_name] = _export_perf_outputs(
            output_target=output_target,
            model_name=model_name,
            model_perf_stats=model_stats,
        )

    # Print all results
    results.print_results()

    return {
        "status": "ok",
        "ready_models": ready_models,
        "exports_by_model": exports_by_model,
    }


def lambda_handler(event: dict[str, Any] | None, context: Any) -> dict[str, Any]:
    """AWS Lambda entry point for Azure OpenAI performance measurement.

    Configurable via event payload:
        - output_target: "s3" (default) or "local"
        - only_readiness_check: bool — skip latency, just verify model access
        - chat_models: list[str] — model deployment names to benchmark
        - prompt_names: list[str] — prompt names from PERF_TEST_PROMPTS
        - measure_count: int — iterations per model/prompt combination
    """
    _base.context_info()

    # Log Lambda's outbound IPv4 for network debugging
    import socket  # pylint: disable=import-outside-toplevel
    try:
        hostname = socket.gethostname()
        ipv4 = socket.gethostbyname(hostname)
        logger.info("Lambda IPv4: %s (hostname=%s)", ipv4, hostname)
    except OSError as _ip_err:
        logger.warning("Could not resolve Lambda IPv4: %s", _ip_err)

    request_event = event or {}
    only_readiness_check = bool(request_event.get("only_readiness_check", False))
    output_target = str(request_event.get("output_target", "s3")).lower()

    # Extract configurable parameters from event
    chat_models: list[str] | None = request_event.get("chat_models", None)
    prompt_names: list[str] | None = request_event.get("prompt_names", None)
    measure_count: int | None = request_event.get("measure_count", None)
    if measure_count is not None:
        measure_count = int(measure_count)

    if only_readiness_check:
        target_model: str = "gpt-4o-mini"
        ready: bool = check_model_readiness(model_name=target_model)

        return {
            "target_model": target_model,
            "ready": ready,
        }

    perf_result = azure_openai_perf_main(
        output_target=output_target,
        chat_models=chat_models,
        prompt_names=prompt_names,
        measure_count=measure_count,
    )

    merge_info: dict[str, Any] = {
        "attempted": False,
    }

    if output_target == "s3":
        now_utc = datetime.now(timezone.utc)
        seconds_to_midnight = _seconds_to_next_utc_midnight(now_utc)
        merge_info["seconds_to_midnight_utc"] = seconds_to_midnight
        merge_info["day_folder"] = now_utc.strftime("%y%m%d")

        if seconds_to_midnight < 1800:
            try:
                merge_info = {
                    "attempted": True,
                    "seconds_to_midnight_utc": seconds_to_midnight,
                    "day_folder": now_utc.strftime("%y%m%d"),
                    **_merge_raw_day_artifacts_to_daily(day_folder=now_utc.strftime("%y%m%d")),
                }
            except Exception as e:
                merge_info = {
                    "attempted": True,
                    "merged": False,
                    "day_folder": now_utc.strftime("%y%m%d"),
                    "seconds_to_midnight_utc": seconds_to_midnight,
                    "error_type": type(e).__name__,
                    "error": str(e),
                }
                logger.error("Daily merge failed: %s: %s", type(e).__name__, e)
                logger.debug("Daily merge traceback:", exc_info=True)
        else:
            merge_info["reason"] = "not-near-utc-midnight"

    return {
        "mode": "full_perf",
        "daily_merge": merge_info,
        **perf_result,
    }


def _azure_openai_perf_main_local() -> None:
    """Local entry wrapper expected by SanityBase.execute (returns None).

    Supports CLI overrides via environment variables or JSON on stdin:
        AZURE_OPENAI_CHAT_MODELS: comma-separated model names
        AZURE_OPENAI_PROMPT_NAMES: comma-separated prompt names
        AZURE_OPENAI_LLM_MEASURE_COUNT: integer iteration count (already supported)

    Alternatively, pass a JSON config as the first CLI argument:
        python azure_openai_perf.py '{"chat_models": ["gpt-4o"], "prompt_names": ["short"], "measure_count": 5}'
    """
    chat_models: list[str] | None = None
    prompt_names: list[str] | None = None
    measure_count: int | None = None

    # CLI JSON argument takes precedence
    if len(sys.argv) > 1 and sys.argv[1].strip().startswith("{"):
        try:
            cli_config = json.loads(sys.argv[1])
            chat_models = cli_config.get("chat_models", None)
            prompt_names = cli_config.get("prompt_names", None)
            if "measure_count" in cli_config:
                measure_count = int(cli_config["measure_count"])
        except (json.JSONDecodeError, ValueError) as e:
            logger.warning("Failed to parse CLI JSON config: %s — using defaults", e)
    else:
        # Fallback: environment variable overrides
        env_models = os.getenv("AZURE_OPENAI_CHAT_MODELS")
        if env_models:
            chat_models = [m.strip() for m in env_models.split(",") if m.strip()]

        env_prompts = os.getenv("AZURE_OPENAI_PROMPT_NAMES")
        if env_prompts:
            prompt_names = [p.strip() for p in env_prompts.split(",") if p.strip()]

        env_count = os.getenv("AZURE_OPENAI_LLM_MEASURE_COUNT")
        if env_count:
            measure_count = int(env_count)

    azure_openai_perf_main(
        output_target="local",
        chat_models=chat_models,
        prompt_names=prompt_names,
        measure_count=measure_count,
    )


if __name__ == "__main__":
    sys.exit(_base.execute(_azure_openai_perf_main_local))
