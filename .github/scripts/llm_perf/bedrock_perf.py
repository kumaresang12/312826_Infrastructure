"""AWS Bedrock direct performance / latency measurement script.

Measures response time and token usage for Claude models accessed directly
via the AWS Bedrock Converse API (no LiteLLM proxy).
Uses the same reference prompts as litellm_perf.py for comparable results.

AWS Bedrock exposes Claude models through the Converse API, authenticated
via the standard AWS credential chain (env vars, IAM role, CLI profile).

Requires:
  - boto3 installed (pip install boto3)
  - AWS credentials configured (env vars, IAM role, or AWS CLI profile)
  - BEDROCK_REGION environment variable (defaults to us-east-1)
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

# Local imports (resolved via sys.path above)
from utilities.utility import mask_sensitive_data    # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.sanity_base import SanityBase         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
from utilities.test_result import TestResult         # noqa: E402  # pylint: disable=wrong-import-position disable=import-error
try:
    # Package-import mode (e.g., Lambda handler "llm_perf.bedrock_anthropic_perf.lambda_handler")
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

OUTFILE_NAME: Final[str] = "bedrock_perf"

BEDROCK_REGION: Final[str] = os.getenv("BEDROCK_REGION", os.getenv("AWS_REGION", "us-east-1"))
BEDROCK_CONNECTION_TIMEOUT: Final[int] = int(os.getenv("BEDROCK_CONNECTION_TIMEOUT", "600"))
BEDROCK_PERF_STATS_CSV: Final[str] = os.getenv("BEDROCK_PERF_STATS_CSV", f".github/scripts/__perf_results__/{OUTFILE_NAME}_stats.csv")
BEDROCK_RAW_RESPONSES_JSONL: Final[str] = os.getenv("BEDROCK_RAW_RESPONSES_JSONL", f".github/scripts/__perf_results__/{OUTFILE_NAME}_raw_responses.jsonl")

# Number of times to repeat each prompt/model combination for performance measurement (for more stable averages)
DEFAULT_LLM_MEASURE_COUNT: Final[int] = int(os.getenv("BEDROCK_LLM_MEASURE_COUNT", "1"))

# Default chat models used when no override is provided
DEFAULT_CHAT_MODELS: Final[list[str]] = [
    #"claude-sonnet-4-5-global",
    #"claude-sonnet-4-5-us",    
    "claude-sonnet-4-6-global",
    "claude-sonnet-4-6-us",
    "qwen3-next-80b-a3b",
]

# Default prompt names used when no override is provided
DEFAULT_PROMPT_NAMES: Final[list[str]] = ["short"]  # Options: "short", "medium", "long", "very long"

RESPONSE_CONTENT_LENGTH_FOR_LOGGING: Final[int] = int(os.getenv("RESPONSE_CONTENT_LENGTH_FOR_LOGGING", "50"))


_S3_EXPORT_CONFIG: dict[str, str] = require_provider_values(
    "s3_bucket",
    ["bucket", "prefix_raw", "prefix_daily"],
)

# S3 bucket and prefixes for exporting results (must have write permissions in the target bucket)
PERF_S3_BUCKET: Final[str] = os.getenv("PERF_S3_BUCKET", _S3_EXPORT_CONFIG["bucket"])
PERF_S3_PREFIX_RAW: Final[str] = os.getenv("PERF_S3_PREFIX_RAW", _S3_EXPORT_CONFIG["prefix_raw"])
PERF_S3_PREFIX_DAILY: Final[str] = os.getenv("PERF_S3_PREFIX_DAILY", _S3_EXPORT_CONFIG["prefix_daily"])

# Component name for logging and results
COMPONENT_NAME: Final[str] = "bedrock_perf"

# Initialise shared base (logging, results, env context)
_base: SanityBase = SanityBase(COMPONENT_NAME, f"bedrock-runtime.{BEDROCK_REGION}.amazonaws.com")
COMPONENT_NAME_FRIENDLY: Final[str] = _base.component_name_friendly
logger = _base.logger
results = _base.results

# ---------------------------------------------------------------------------
# boto3 client — lazy init to give a clear error if boto3 is missing
# ---------------------------------------------------------------------------
_bedrock_client: Any = None
_s3_client: Any = None


def _get_bedrock_client() -> Any:
    """Return a cached boto3 bedrock-runtime client, creating it on first call."""
    global _bedrock_client  # noqa: PLW0603
    if _bedrock_client is None:
        try:
            import boto3  # noqa: E402  # pylint: disable=import-outside-toplevel
            _bedrock_client = boto3.client(
                "bedrock-runtime",
                region_name=BEDROCK_REGION,
                config=__import__("botocore.config", fromlist=["Config"]).Config(
                    connect_timeout=BEDROCK_CONNECTION_TIMEOUT,
                    read_timeout=BEDROCK_CONNECTION_TIMEOUT,
                    retries={"max_attempts": 0},  # no retries — we measure raw latency
                ),
            )
        except ImportError:
            logger.error("boto3 is not installed. Install it with: pip install boto3")
            raise
    return _bedrock_client


def _get_s3_client() -> Any:
    """Return a cached boto3 S3 client, creating it on first call."""
    global _s3_client  # noqa: PLW0603
    if _s3_client is None:
        try:
            import boto3  # noqa: E402  # pylint: disable=import-outside-toplevel
            _s3_client = boto3.client("s3", region_name=BEDROCK_REGION)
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
    remainder = filename[len(prefix):]  # e.g. "claude-sonnet-4-6-us_143022_stats.csv"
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

        series_size = 3  # default; updated from CSV data if available
        model_csv_rows = 0
        if model_csv_keys:
            # Collect all rows first, then sort and recalculate run_counter
            all_rows: list[dict[str, str]] = []
            for key in model_csv_keys:
                csv_text = _get_s3_text(PERF_S3_BUCKET, key)
                reader = csv.DictReader(StringIO(csv_text))
                for row in reader:
                    all_rows.append({field: row.get(field, "") for field in LlmPerfStats.ENTRY_KEYS})

            # Sort by captured_at_utc to ensure chronological order
            all_rows.sort(key=lambda r: r.get("captured_at_utc", ""))

            # Detect series_size from the original data (max iteration number in any series)
            for row in all_rows:
                rc = row.get("run_counter", "")
                parts = rc.split("-")
                if len(parts) == 3:
                    try:
                        iteration = int(parts[2])
                        if iteration > series_size:
                            series_size = iteration
                    except ValueError:
                        pass

            # Recalculate run_counter with proper series numbering per hour
            current_hour: str = ""
            series_in_hour: int = 0
            iteration_in_series: int = 0
            for row in all_rows:
                # Extract hour from captured_at_utc (ISO 8601: "2026-05-14T00:17:30.101Z")
                captured_at = row.get("captured_at_utc", "")
                row_hour = captured_at[11:13] if len(captured_at) >= 13 else "00"

                if row_hour != current_hour:
                    current_hour = row_hour
                    series_in_hour = 1
                    iteration_in_series = 1
                else:
                    iteration_in_series += 1
                    if iteration_in_series > series_size:
                        series_in_hour += 1
                        iteration_in_series = 1

                row["run_counter"] = f"{current_hour}-{series_in_hour:02d}-{iteration_in_series:02d}"

            csv_buffer = StringIO()
            writer = csv.DictWriter(csv_buffer, fieldnames=list(LlmPerfStats.ENTRY_KEYS))
            writer.writeheader()
            for row in all_rows:
                writer.writerow(row)
                model_csv_rows += 1

            _upload_text_to_s3(
                text=csv_buffer.getvalue(),
                bucket=PERF_S3_BUCKET,
                key=merged_csv_key,
                content_type="text/csv",
            )

        model_jsonl_lines = 0
        if model_jsonl_keys:
            # Collect all JSONL entries, sort by timestamp, and recalculate run_counter
            all_jsonl_entries: list[dict[str, Any]] = []
            for key in model_jsonl_keys:
                jsonl_text = _get_s3_text(PERF_S3_BUCKET, key)
                for line in jsonl_text.splitlines():
                    if line.strip():
                        try:
                            all_jsonl_entries.append(json.loads(line))
                        except json.JSONDecodeError:
                            all_jsonl_entries.append({"_raw_line": line})

            # Sort by captured_at_utc
            all_jsonl_entries.sort(key=lambda r: r.get("captured_at_utc", ""))

            # Recalculate run_counter with proper series numbering per hour
            current_hour_j: str = ""
            series_in_hour_j: int = 0
            iteration_in_series_j: int = 0
            for entry in all_jsonl_entries:
                if "_raw_line" in entry:
                    continue  # skip unparseable lines
                captured_at = entry.get("captured_at_utc", "")
                row_hour = captured_at[11:13] if len(captured_at) >= 13 else "00"

                if row_hour != current_hour_j:
                    current_hour_j = row_hour
                    series_in_hour_j = 1
                    iteration_in_series_j = 1
                else:
                    iteration_in_series_j += 1
                    if iteration_in_series_j > series_size:
                        series_in_hour_j += 1
                        iteration_in_series_j = 1

                entry["run_counter"] = f"{current_hour_j}-{series_in_hour_j:02d}-{iteration_in_series_j:02d}"

            model_jsonl_lines = len(all_jsonl_entries)
            merged_jsonl_lines_out: list[str] = []
            for entry in all_jsonl_entries:
                if "_raw_line" in entry:
                    merged_jsonl_lines_out.append(entry["_raw_line"])
                else:
                    merged_jsonl_lines_out.append(json.dumps(entry, ensure_ascii=False))

            merged_jsonl_text = "\n".join(merged_jsonl_lines_out)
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
        base_csv_path = Path(BEDROCK_PERF_STATS_CSV)
        base_jsonl_path = Path(BEDROCK_RAW_RESPONSES_JSONL)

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
    tmp_csv = Path("/tmp") / f"bedrock_anthropic_perf_stats_{model_slug}.csv"
    tmp_jsonl = Path("/tmp") / f"bedrock_anthropic_raw_responses_{model_slug}.jsonl"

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


def _to_console_safe_text(text: str) -> str:
    """Convert arbitrary Unicode text to an ASCII-safe representation for logging sinks."""
    return text.encode("ascii", errors="backslashreplace").decode("ascii")


def _bedrock_model_id(friendly_name: str) -> str:
    """Map a short friendly model name to a full Bedrock model ID.

    The friendly name encodes both the model and the region suffix, e.g.:
            "claude-sonnet-4-5-us"     -> "us.anthropic.claude-sonnet-4-5-20250929-v1:0"
            "claude-sonnet-4-6-global" -> "global.anthropic.claude-sonnet-4-6"
    """
    model_map: dict[str, str] = {
        # Claude Sonnet 4.5
        "claude-sonnet-4-5-global": "global.anthropic.claude-sonnet-4-5-20250929-v1:0",
        "claude-sonnet-4-5-us":     "us.anthropic.claude-sonnet-4-5-20250929-v1:0",
        "claude-sonnet-4-5-eu":     "eu.anthropic.claude-sonnet-4-5-20250929-v1:0",
        "claude-sonnet-4-5-au":     "au.anthropic.claude-sonnet-4-5-20250929-v1:0",
        "claude-sonnet-4-5-jp":     "jp.anthropic.claude-sonnet-4-5-20250929-v1:0",
        "claude-sonnet-4-5":        "anthropic.claude-sonnet-4-5-20250929-v1:0",
        # Claude Sonnet 4.6
        "claude-sonnet-4-6-global": "global.anthropic.claude-sonnet-4-6",
        "claude-sonnet-4-6-us":     "us.anthropic.claude-sonnet-4-6",
        "claude-sonnet-4-6-eu":     "eu.anthropic.claude-sonnet-4-6",
        "claude-sonnet-4-6-au":     "au.anthropic.claude-sonnet-4-6",
        "claude-sonnet-4-6-jp":     "jp.anthropic.claude-sonnet-4-6",
        "claude-sonnet-4-6":        "anthropic.claude-sonnet-4-6",
        # Cloude Haiku 4.5
        "claude-haiku-4-5-global": "global.anthropic.claude-haiku-4-5-20250929-v1:0",
        "claude-haiku-4-5-us":     "us.anthropic.claude-haiku-4-5-20250929-v1:0",
        "claude-haiku-4-5":        "anthropic.claude-haiku-4-5-20250929-v1:0",
        # Qwen3
        "qwen3-next-80b-a3b": "qwen.qwen3-next-80b-a3b",
    }

    if friendly_name in model_map:
        return model_map[friendly_name]
    logger.warning("No Bedrock model ID mapping for '%s' — using as-is", friendly_name)
    return friendly_name


def _converse_usage_to_openai_format(usage: dict[str, Any]) -> dict[str, Any]:
    """Translate Bedrock Converse usage into the OpenAI-compatible usage shape
    expected by LlmPerfStats.add_entry().

    Bedrock Converse usage keys:
      inputTokens, outputTokens, totalTokens
    """
    input_tokens: int = usage.get("inputTokens", 0)
    output_tokens: int = usage.get("outputTokens", 0)
    total_tokens: int = usage.get("totalTokens", input_tokens + output_tokens)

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
                "cached_tokens": 0,
                "cache_creation_tokens": 0,
            },
        },
    }


# ==========================================================================
# Check functions
# ==========================================================================

def check_model_readiness(
    model_name: str,
    model_details_prompt: str = MODEL_DETAILS_PROMPT,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    test_case: str = "TC-PERF-BEDROCK-001",
) -> bool:
    """Verify that the model is accessible via AWS Bedrock Converse API.

    Returns:
        True if the model responded successfully, False otherwise.
    """
    bedrock_model_id: str = _bedrock_model_id(model_name)
    function_name: str = f"{component_name_friendly} [Model Ready '{model_name}']"
    request_started_at: float = perf_counter()

    run_logger.info(
        "===> [%s] Verifying readiness of model '%s' (bedrock_id=%s, region=%s) <===",
        test_case, model_name, bedrock_model_id, BEDROCK_REGION,
    )

    try:
        client = _get_bedrock_client()
        response = client.converse(
            modelId=bedrock_model_id,
            messages=[
                {"role": "user", "content": [{"text": model_details_prompt}]},
            ],
            inferenceConfig={"maxTokens": 200},
        )

        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        response_model: str = str(response.get("modelId", bedrock_model_id)).strip()
        if not response_model:
            run_results.add_failed(function_name, f"model={bedrock_model_id}; response context missing model identifier", latency_ms, test_case=test_case)
            return False

        response_model_safe: str = _to_console_safe_text(response_model)

        run_logger.info(
            "--->>> %s requested_model='%s' readiness verified in %d ms | response_model='%s'",
            component_name_friendly, model_name, latency_ms, response_model_safe,
        )

        run_results.add_passed(function_name, f"requested_model={model_name}; model={bedrock_model_id}; response_model={response_model_safe}; region={BEDROCK_REGION}", latency_ms, test_case=test_case)
        return True

    except Exception as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        error_type: str = type(e).__name__
        error_msg: str = str(e)
        run_logger.error("--> %s readiness check failed for model '%s' with %s: %s", component_name_friendly, model_name, error_type, error_msg)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"model={bedrock_model_id}; {error_type}: {error_msg}", latency_ms, test_case=test_case)

    return False


def check_model_latency(
    model_name: str,
    component_name_friendly: str = COMPONENT_NAME_FRIENDLY,
    run_logger: logging.Logger = logger,
    run_results: TestResult = results,
    run_perf_stats: LlmPerfStats | None = None,
    test_case: str = "TC-PERF-BEDROCK-002",
    prompt_name: str | None = None,
    prompt_config: dict[str, Any] | None = None,
) -> None:
    """Measure response latency and token usage for a single Bedrock model.

    Sends the configured prompt via the Bedrock Converse API and records:
      - Total response time (ms)
      - Input tokens
      - Output tokens
    """
    if run_perf_stats is None:
        raise ValueError("run_perf_stats must be provided for model-specific stats collection")

    bedrock_model_id: str = _bedrock_model_id(model_name)
    function_name: str = f"{component_name_friendly} [Latency '{model_name}']"
    request_started_at: float = perf_counter()
    if prompt_config is None:
        prompt_config = DEFAULT_PERF_TEST_PROMPT

    if prompt_name is None:
        prompt_name = "Unknown prompt"
    test_prompt: str = str(prompt_config.get("prompt", ""))
    max_tokens: int = int(prompt_config.get("max_tokens", 200))

    run_logger.info(
        "===> [%s] Measuring %s latency (model=%s, bedrock_id=%s, region=%s) <===",
        test_case, component_name_friendly, model_name, bedrock_model_id, BEDROCK_REGION,
    )

    try:
        client = _get_bedrock_client()
        response = client.converse(
            modelId=bedrock_model_id,
            messages=[
                {"role": "user", "content": [{"text": test_prompt}]},
            ],
            inferenceConfig={"maxTokens": max_tokens},
        )

        latency_ms: int = int((perf_counter() - request_started_at) * 1000)

        usage: dict = response.get("usage", {})
        input_tokens: int = usage.get("inputTokens", 0)
        output_tokens: int = usage.get("outputTokens", 0)
        total_tokens: int = usage.get("totalTokens", input_tokens + output_tokens)

        output_message = response.get("output", {}).get("message", {})
        content_blocks: list = output_message.get("content", [])

        if not content_blocks:
            run_results.add_failed(function_name, f"model={bedrock_model_id}; response contained no content blocks", latency_ms, test_case=test_case)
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

        # Translate Bedrock usage to OpenAI-compatible format for LlmPerfStats
        openai_compat_data: dict[str, Any] = _converse_usage_to_openai_format(usage)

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
            f"model={bedrock_model_id}; region={BEDROCK_REGION}; prompt_name={prompt_name}; response_chars={response_chars}",
            latency_ms,
            test_case=test_case,
        )

    except Exception as e:
        latency_ms: int = int((perf_counter() - request_started_at) * 1000)
        error_type: str = type(e).__name__
        error_msg: str = str(e)
        run_logger.error("--> %s latency check failed for model '%s' with %s: %s", component_name_friendly, model_name, error_type, error_msg)
        run_logger.debug("Traceback details:", exc_info=True)
        run_results.add_failed(function_name, f"model={bedrock_model_id}; {error_type}: {error_msg}", latency_ms, test_case=test_case)


# ==========================================================================
# Main entry point
# ==========================================================================


def bedrock_perf_main(
    output_target: str = "local",
    chat_models: list[str] | None = None, # Example: ["claude-sonnet-4-6-us", "claude-sonnet-4-6-global", "qwen3-next-80b-a3b"]
    prompt_names: list[str] | None = None,
    measure_count: int | None = None,
) -> dict[str, Any]:
    """Main function for the AWS Bedrock direct performance/latency measurement script.

    Steps:
        1. Verify boto3 and AWS credentials are available
        2. Verify model readiness for each target model
        3. Measure latency for each ready model
        4. Print and export perf stats summary
    Args:
        output_target: 'local' to write files to filesystem, 's3' to upload artifacts to S3.
        chat_models: List of model friendly names to benchmark. Defaults to DEFAULT_CHAT_MODELS.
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

    # Verify boto3 is available early
    try:
        _get_bedrock_client()
    except ImportError:
        return {"status": "failed", "reason": "boto3-missing"}
    except Exception as e:
        logger.error("Failed to create Bedrock client: %s: %s", type(e).__name__, e)
        return {"status": "failed", "reason": f"bedrock-client-error: {type(e).__name__}"}

    logger.info("Bedrock client ready (region=%s)", BEDROCK_REGION)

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
        "===>>> Running latency checks for %d Bedrock model(s): %s, iterations: %d",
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
    """AWS Lambda entry point for Bedrock performance measurement.

    Configurable via event payload:
        - output_target: "s3" (default) or "local"
        - only_readiness_check: bool — skip latency, just verify model access
        - chat_models: list[str] — model friendly names to benchmark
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
        target_model: str = "claude-sonnet-4-5-global"
        ready: bool = check_model_readiness(model_name=target_model)

        return {
            "target_model": target_model,
            "ready": ready,
        }

    perf_result = bedrock_perf_main(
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


def _bedrock_perf_main_local() -> None:
    """Local entry wrapper expected by SanityBase.execute (returns None).

    Supports CLI overrides via environment variables or JSON on stdin:
        BEDROCK_CHAT_MODELS: comma-separated model names
        BEDROCK_PROMPT_NAMES: comma-separated prompt names
        BEDROCK_LLM_MEASURE_COUNT: integer iteration count (already supported)

    Alternatively, pass a JSON config as the first CLI argument:
        python bedrock_perf.py '{"chat_models": ["claude-sonnet-4-6-us"], "prompt_names": ["long"], "measure_count": 5}'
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
        env_models = os.getenv("BEDROCK_CHAT_MODELS")
        if env_models:
            chat_models = [m.strip() for m in env_models.split(",") if m.strip()]

        env_prompts = os.getenv("BEDROCK_PROMPT_NAMES")
        if env_prompts:
            prompt_names = [p.strip() for p in env_prompts.split(",") if p.strip()]

        env_count = os.getenv("BEDROCK_LLM_MEASURE_COUNT")
        if env_count:
            measure_count = int(env_count)

    bedrock_perf_main(
        output_target="local",
        chat_models=chat_models,
        prompt_names=prompt_names,
        measure_count=measure_count,
    )


if __name__ == "__main__":
    sys.exit(_base.execute(_bedrock_perf_main_local))

