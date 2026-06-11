"""AWS Lambda entrypoint for periodic public API sanity monitoring.

Behavior:
- Executes the monitoring_lambda.sanity_monitor checks.
- Returns structured metadata for observability.
- Always returns a successful Lambda invocation response, even when sanity checks fail.

Optional event fields:
- environment_name: override ENVIRONMENT_NAME for logs.
- domain_name: explicit DOMAIN_NAME override for URL construction (highest precedence).
- subdomain_name: explicit SUBDOMAIN_NAME override for URL construction (highest precedence).
- region_name: override REGION_NAME for logs.
- simulated_failure: optional simulated failure switch for testing.
- source: optional sender email override for downstream email action.
- recipient: optional recipient email override for downstream email action.
- reply_to: optional reply-to email override for downstream email action.
- sns_topic_arn: override SNS topic ARN for this invocation.
- s3_results_enabled: optional override for DEFAULT_S3_RESULTS_ENABLED.
- ses_email_enabled: optional override for DEFAULT_SES_EMAIL_ENABLED.

Optional environment variables:
- DEFAULT_SNS_TOPIC_ARN: default SNS topic ARN for summary emails.
- DEFAULT_SES_EMAIL_ENABLED: default switch for agent-driven SES email delivery.
"""

from __future__ import annotations

import importlib
import re
import json
import logging
import os
import sys
import time
import uuid
from collections import deque
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Optional, Final
from botocore.config import Config
from botocore.exceptions import ClientError, ConnectTimeoutError, EndpointConnectionError, ReadTimeoutError


SCRIPTS_ROOT = Path(__file__).resolve().parent.parent
if str(SCRIPTS_ROOT) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_ROOT))

from utilities.utility import parse_bool_env # noqa: E402  # pylint: disable=import-error
from utilities.log_formatters import JsonLogFormatter # noqa: E402  # pylint: disable=import-error


MODULE_NAME: Final[str] = "monitoring_lambda"

logger = logging.getLogger(MODULE_NAME)
logger.setLevel(logging.DEBUG)
logger.propagate = False


def _ensure_monitoring_logger_stream_handler(run_id: str | None = None) -> None:
    """Ensure monitoring logger emits to stdout/stderr even with propagate=False."""
    has_stream_handler = any(isinstance(handler, logging.StreamHandler) for handler in logger.handlers)
    if has_stream_handler:
        return

    stream_handler = logging.StreamHandler()
    stream_handler.setLevel(logging.DEBUG)
    stream_handler.setFormatter(JsonLogFormatter(datefmt=None, run_id=run_id))
    logger.addHandler(stream_handler)


# Configure AWS Bedrock Agent Runtime client with optional region and endpoint overrides from environment variables.
DEFAULT_AGENT_ENABLED: Final[bool] = parse_bool_env("DEFAULT_AGENT_ENABLED", default=False)
DEFAULT_AGENT_ID: Final[str] = os.getenv("DEFAULT_AGENT_ID", "")
DEFAULT_AGENT_ALIAS_ID: Final[str] = os.getenv("DEFAULT_AGENT_ALIAS_ID", "")
DEFAULT_AGENT_REGION: Final[str] = os.getenv("DEFAULT_AGENT_REGION", os.getenv("REGION_NAME", ""))
DEFAULT_AGENT_RUNTIME_ENDPOINT_URL: Final[str] = os.getenv("AGENT_RUNTIME_ENDPOINT_URL", "")

# Configure timeouts and retry behavior for Bedrock Agent invocations, with environment variable overrides.
DEFAULT_AGENT_CONNECT_TIMEOUT_SECONDS: Final[int] = int(os.getenv("DEFAULT_AGENT_CONNECT_TIMEOUT_SECONDS", "10"))
DEFAULT_AGENT_READ_TIMEOUT_SECONDS: Final[int] = int(os.getenv("DEFAULT_AGENT_READ_TIMEOUT_SECONDS", "300"))
DEFAULT_AGENT_MAX_ATTEMPTS: Final[int] = int(os.getenv("DEFAULT_AGENT_MAX_ATTEMPTS", "2"))
DEFAULT_AGENT_ENABLE_TRACE: Final[bool] = parse_bool_env("DEFAULT_AGENT_ENABLE_TRACE", default=True)

# Configure input size guardrails for Bedrock Agent invocations to avoid excessively large payloads that could cause invocation failures; these can be tuned via environment variables.
DEFAULT_AGENT_MAX_INPUT_CHARS: Final[int] = int(os.getenv("DEFAULT_AGENT_MAX_INPUT_CHARS", "45000"))
DEFAULT_AGENT_MAX_FAILURE_LOG_LINES: Final[int] = int(os.getenv("DEFAULT_AGENT_MAX_FAILURE_LOG_LINES", "120"))
DEFAULT_AGENT_MAX_FAILURE_LOG_LINE_CHARS: Final[int] = int(os.getenv("DEFAULT_AGENT_MAX_FAILURE_LOG_LINE_CHARS", "500"))

# Configure SNS email notification defaults from environment variables (SNS for directly sending mail notifications w/o Bedrock Agent).
DEFAULT_SNS_ENABLED: Final[bool] = parse_bool_env("DEFAULT_SNS_ENABLED", default=False)
DEFAULT_SNS_TOPIC_ARN: Final[str] = os.getenv("DEFAULT_SNS_TOPIC_ARN", "")

# Configure S3 result persistence (writing structured JSON results to S3 after Bedrock analysis).
DEFAULT_S3_RESULTS_ENABLED: Final[bool] = parse_bool_env("DEFAULT_S3_RESULTS_ENABLED", default=True)

# Configure agent-driven SES email delivery switch.
DEFAULT_SES_EMAIL_ENABLED: Final[bool] = parse_bool_env("DEFAULT_SES_EMAIL_ENABLED", default=True)

# General defaults.
DEFAULT_SEND_REPORT_ONLY_ON_FAILURE: Final[bool] = parse_bool_env("DEFAULT_SEND_REPORT_ONLY_ON_FAILURE", default=False)

# Domain defaults for URL construction in sanity scripts.
DEFAULT_DOMAIN_NAME: Final[str] = "riai-le.accenture.com"
ENV_DOMAIN_NAME_SSM_PATH_TEMPLATE: Final[str] = "/<env>/riai/environment/domain_name"
ENV_SUBDOMAIN_NAME_SSM_PATH_TEMPLATE: Final[str] = "/<env>/riai/environment/subdomain_name"


def _get_sns_client() -> Any:
    """Helper function: Lazily import boto3 and return an SNS client."""
    boto3_module = __import__("boto3")
    return boto3_module.client("sns")


def _get_bedrock_agent_client() -> Any:
    """Helper function: Lazily import boto3 and return a Bedrock Agent Runtime client."""
    boto3_module = __import__("boto3")
    kwargs: dict[str, Any] = {}
    if DEFAULT_AGENT_REGION:
        kwargs["region_name"] = DEFAULT_AGENT_REGION
    if DEFAULT_AGENT_RUNTIME_ENDPOINT_URL:
        kwargs["endpoint_url"] = DEFAULT_AGENT_RUNTIME_ENDPOINT_URL
    kwargs["config"] = Config(
        connect_timeout=DEFAULT_AGENT_CONNECT_TIMEOUT_SECONDS,
        read_timeout=DEFAULT_AGENT_READ_TIMEOUT_SECONDS,
        retries={"max_attempts": DEFAULT_AGENT_MAX_ATTEMPTS, "mode": "standard"},
    )
    return boto3_module.client("bedrock-agent-runtime", **kwargs)


class _RunIdFilter(logging.Filter):
    """Inject run_id into log records for end-to-end traceability."""

    def __init__(self, run_id: str) -> None:
        super().__init__()
        self._run_id = run_id

    def filter(self, record: logging.LogRecord) -> bool:
        record.run_id = self._run_id
        return True


class _InMemoryLogHandler(logging.Handler):
    """Capture logs in-memory so failures can be handed over to Bedrock."""

    def __init__(self, max_lines: int = 1200) -> None:
        super().__init__(level=logging.DEBUG)
        self._lines: deque[str] = deque(maxlen=max_lines)

    def emit(self, record: logging.LogRecord) -> None:
        try:
            self._lines.append(self.format(record))
        except Exception:  # pylint: disable=broad-exception-caught
            self._lines.append("log-format-error")

    def get_lines(self) -> list[str]:
        return list(self._lines)


def _attach_runtime_logging(run_id: str) -> tuple[_InMemoryLogHandler, _RunIdFilter, list[logging.Logger]]:
    """Attach in-memory handler and correlation filter to active loggers."""
    run_id_filter = _RunIdFilter(run_id)
    mem_handler = _InMemoryLogHandler(max_lines=1200)
    mem_handler.setFormatter(
        logging.Formatter("%(asctime)s %(levelname)s [run_id=%(run_id)s] %(name)s: %(message)s")
    )
    mem_handler.addFilter(run_id_filter)

    attached_loggers = _refresh_runtime_logging_targets(mem_handler)

    return mem_handler, run_id_filter, attached_loggers


def _refresh_runtime_logging_targets(
    mem_handler: _InMemoryLogHandler,
) -> list[logging.Logger]:
    """Attach the in-memory handler to all known loggers, including propagate=False component loggers."""
    logger_manager: Any = logging.getLogger().manager
    logger_dict = getattr(logger_manager, "loggerDict", {})

    active_loggers: list[logging.Logger] = [logging.getLogger(), logger]
    for candidate in logger_dict.values():
        if isinstance(candidate, logging.Logger):
            active_loggers.append(candidate)

    deduped: list[logging.Logger] = []
    seen_ids: set[int] = set()
    for active_logger in active_loggers:
        logger_id = id(active_logger)
        if logger_id in seen_ids:
            continue
        seen_ids.add(logger_id)
        deduped.append(active_logger)

    for active_logger in deduped:
        if mem_handler not in active_logger.handlers:
            active_logger.addHandler(mem_handler)

    return deduped


def _detach_runtime_logging(
    mem_handler: _InMemoryLogHandler,
    run_id_filter: _RunIdFilter,
    attached_loggers: list[logging.Logger],
) -> None:
    """Detach runtime log handler/filter to avoid leaking handlers across invocations."""
    mem_handler.removeFilter(run_id_filter)
    for active_logger in attached_loggers:
        active_logger.removeHandler(mem_handler)


def _redact_text(text: str) -> str:
    """Redact sensitive values before handing logs to Bedrock."""
    redacted = text
    rules = [
        (r"(?i)(authorization\\s*[:=]\\s*)([^\\s,;]+)", r"\\1[REDACTED]"),
        (r"(?i)(x-api-key\\s*[:=]\\s*)([^\\s,;]+)", r"\\1[REDACTED]"),
        (r"(?i)(token\\s*[:=]\\s*)([^\\s,;]+)", r"\\1[REDACTED]"),
        (r"(?i)(password\\s*[:=]\\s*)([^\\s,;]+)", r"\\1[REDACTED]"),
    ]
    for pattern, replacement in rules:
        redacted = re.sub(pattern, replacement, redacted)
    return redacted


def _extract_failure_logs(lines: list[str], max_lines: int, max_line_chars: int) -> list[str]:
    """Extract relevant failure logs and redact secrets."""
    candidate_lines: list[str] = []
    for line in lines:
        lower_line = line.lower()
        if "error" in lower_line or "exception" in lower_line or "failed" in lower_line or "traceback" in lower_line:
            candidate_lines.append(_redact_text(line[:max_line_chars]))

    if not candidate_lines:
        candidate_lines = [_redact_text(line[:max_line_chars]) for line in lines]

    return candidate_lines[-max_lines:]


def _collect_failed_checks(results: dict[str, Any]) -> list[dict[str, Any]]:
    """Collect failed checks from structured sanity results."""
    checks = results.get("checks", []) if isinstance(results, dict) else []
    return [
        check
        for check in checks
        if isinstance(check, dict) and str(check.get("status", "")).upper() == "FAILED"
    ]


def _build_agent_input_with_guard(payload: dict[str, Any], max_chars: int) -> tuple[str, int, bool]:
    """Serialize agent payload while keeping within a safe input size."""
    working_payload = dict(payload)
    initial_log_lines = len(working_payload.get("failure_logs", []))
    truncated = False

    rendered = json.dumps(working_payload, ensure_ascii=True, separators=(",", ":"))
    while len(rendered) > max_chars and working_payload.get("failure_logs"):
        logs = working_payload["failure_logs"]
        trim_count = max(1, len(logs) // 4)
        working_payload["failure_logs"] = logs[trim_count:]
        truncated = True
        rendered = json.dumps(working_payload, ensure_ascii=True, separators=(",", ":"))

    if len(rendered) > max_chars:
        working_payload.pop("failure_logs", None)
        working_payload["truncated"] = True
        truncated = True
        rendered = json.dumps(working_payload, ensure_ascii=True, separators=(",", ":"))

    dropped_lines = initial_log_lines - len(working_payload.get("failure_logs", []))
    return rendered, dropped_lines, truncated


def _to_bedrock_session_id(run_id: str) -> str:
    """Build a deterministic session ID using run_id and Bedrock-safe characters."""
    sanitized = re.sub(r"[^a-zA-Z0-9_.:-]", "-", run_id).strip("-")
    if not sanitized:
        sanitized = str(uuid.uuid4())
    return f"{MODULE_NAME.replace('_', '-')}-{sanitized}"[:100]


def _make_json_safe(value: Any) -> Any:
    """Recursively convert values into JSON-serializable primitives."""
    if value is None or isinstance(value, (str, int, float, bool)):
        return value

    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")

    if isinstance(value, dict):
        return {str(key): _make_json_safe(val) for key, val in value.items()}

    if isinstance(value, (list, tuple, set)):
        return [_make_json_safe(item) for item in value]

    return str(value)


def _classify_stream_exception(exc: Exception) -> str:
    """Classify stream failures for easier CloudWatch diagnostics."""
    if isinstance(exc, ReadTimeoutError) or "Read timed out" in str(exc):
        return "read-timeout"
    if isinstance(exc, ConnectTimeoutError):
        return "connect-timeout"
    if isinstance(exc, EndpointConnectionError):
        return "endpoint-connection-error"
    return "unknown"


def _get_ssm_parameter_value(environment_name: str, parameter_name: str) -> str | None:
    """Resolve <env> in SSM parameter path and return decrypted value, or None on lookup failure."""
    resolved_parameter_name = parameter_name.replace("<env>", environment_name)

    try:
        boto3_module = __import__("boto3")
        client_kwargs: dict[str, Any] = {}
        region_name = os.getenv("REGION_NAME", "")
        if region_name:
            client_kwargs["region_name"] = region_name

        ssm_client = boto3_module.client("ssm", **client_kwargs)
        response = ssm_client.get_parameter(Name=resolved_parameter_name, WithDecryption=True)
        return str(response["Parameter"]["Value"])
    except Exception as exc:  # pylint: disable=broad-exception-caught
        logger.warning(
            "AWS SSM lookup failed for parameter '%s': %s: %s",
            resolved_parameter_name,
            type(exc).__name__,
            exc,
        )
        logger.debug("Traceback details:", exc_info=True)
        return None


def _consume_agent_completion_stream(completion_stream: Any, stream_started_at: float) -> dict[str, Any]:
    """Convert Bedrock invoke_agent completion stream to JSON-safe summary."""
    collected_text: list[str] = []
    chunk_count = 0
    event_count = 0
    trace_count = 0
    trace_preview: list[str] = []
    first_event_at: float | None = None

    try:
        for event in completion_stream:
            if first_event_at is None:
                first_event_at = time.time()
            event_count += 1

            if not isinstance(event, dict):
                continue

            if "chunk" in event and isinstance(event["chunk"], dict):
                chunk_count += 1
                chunk_bytes = event["chunk"].get("bytes")
                if isinstance(chunk_bytes, bytes):
                    collected_text.append(chunk_bytes.decode("utf-8", errors="replace"))
                elif chunk_bytes is not None:
                    collected_text.append(str(chunk_bytes))

            if "trace" in event:
                trace_count += 1
                if len(trace_preview) < 5:
                    trace_payload = event.get("trace")
                    if isinstance(trace_payload, dict):
                        trace_preview.append(
                            ",".join(sorted(str(key) for key in trace_payload.keys()))
                        )
                    else:
                        trace_preview.append(type(trace_payload).__name__)

    except Exception as exc:  # pylint: disable=broad-exception-caught
        now = time.time()
        return {
            "stream_status": "failed",
            "stream_failure_class": _classify_stream_exception(exc),
            "stream_error": str(exc),
            "event_count": event_count,
            "chunk_count": chunk_count,
            "trace_count": trace_count,
            "trace_preview": trace_preview,
            "stream_elapsed_seconds": round(now - stream_started_at, 3),
            "time_to_first_event_seconds": round(first_event_at - stream_started_at, 3) if first_event_at else None,
            "timed_out_before_first_event": first_event_at is None and _classify_stream_exception(exc) == "read-timeout",
        }

    now = time.time()
    return {
        "stream_status": "consumed",
        "event_count": event_count,
        "chunk_count": chunk_count,
        "trace_count": trace_count,
        "trace_preview": trace_preview,
        "stream_elapsed_seconds": round(now - stream_started_at, 3),
        "time_to_first_event_seconds": round(first_event_at - stream_started_at, 3) if first_event_at else None,
        "completion_text": "".join(collected_text),
    }


def _apply_event_overrides(event: dict[str, Any]) -> None:
    """Apply runtime overrides from the Lambda event payload.

    Resolution rules for domain context (highest to lowest precedence):
    1. Explicit event overrides:
        - event["domain_name"] -> DOMAIN_NAME
        - event["subdomain_name"] -> SUBDOMAIN_NAME
    2. AWS SSM lookups (only when ENVIRONMENT_NAME is known):
        - /<env>/riai/environment/domain_name
        - /<env>/riai/environment/subdomain_name
    3. Legacy fallback values:
        - DOMAIN_NAME defaults to DEFAULT_DOMAIN_NAME
        - SUBDOMAIN_NAME defaults to ENVIRONMENT_NAME

    This ordering supports cross-account runs where SSM may not be readable:
    callers can pass explicit domain/subdomain values and bypass SSM safely.
    """
    def _normalize_optional(value: Any) -> str | None:
        """Return normalized string value or None for empty/None-like inputs."""
        normalized = str(value).strip() if value is not None else ""
        if not normalized or normalized == "None":
            return None
        return normalized

    environment_name = _normalize_optional(event.get("environment_name")) or ""
    if environment_name:
        os.environ["ENVIRONMENT_NAME"] = environment_name
    else:
        environment_name = str(os.getenv("ENVIRONMENT_NAME", "")).strip()

    # Step 1: explicit per-invocation overrides (highest precedence).
    resolved_domain_name = _normalize_optional(event.get("domain_name"))
    resolved_subdomain_name = _normalize_optional(event.get("subdomain_name"))

    # Step 2: SSM lookup when environment context exists and no explicit override was provided.
    if environment_name and not resolved_domain_name:
        resolved_domain_name = _normalize_optional(
            _get_ssm_parameter_value(
                environment_name,
                ENV_DOMAIN_NAME_SSM_PATH_TEMPLATE,
            )
        )

    if environment_name and not resolved_subdomain_name:
        resolved_subdomain_name = _normalize_optional(
            _get_ssm_parameter_value(
                environment_name,
                ENV_SUBDOMAIN_NAME_SSM_PATH_TEMPLATE,
            )
        )

    # Step 3: legacy fallback for backward compatibility.
    if not resolved_domain_name:
        resolved_domain_name = DEFAULT_DOMAIN_NAME

    if not resolved_subdomain_name:
        resolved_subdomain_name = environment_name

    os.environ["DOMAIN_NAME"] = resolved_domain_name
    os.environ["SUBDOMAIN_NAME"] = resolved_subdomain_name

    logger.info(
        "Applied environment domain settings: ENVIRONMENT_NAME=%s DOMAIN_NAME=%s SUBDOMAIN_NAME=%s",
        environment_name,
        resolved_domain_name,
        resolved_subdomain_name,
    )

    if "region_name" in event and event["region_name"]:
        os.environ["REGION_NAME"] = str(event["region_name"])

    if "simulated_failure" in event and event["simulated_failure"]:
        os.environ["SIMULATED_FAILURE"] = str(event["simulated_failure"])


def _collect_optional_email_overrides(event: dict[str, Any]) -> dict[str, Any]:
    """Collect optional email routing fields only when explicitly provided in event."""
    email_fields = ("source", "recipient", "reply_to")
    return {
        field: event[field]
        for field in email_fields
        if field in event and event[field] not in (None, "")
    }


def _resolve_bool_override(event: dict[str, Any], key: str, default_value: bool) -> bool:
    """Resolve an optional event bool override while preserving safe defaults."""
    if key not in event or event[key] in (None, ""):
        return default_value

    raw_value = event[key]
    if isinstance(raw_value, bool):
        return raw_value

    if isinstance(raw_value, (int, float)):
        return bool(raw_value)

    normalized_value = str(raw_value).strip().lower()
    truthy_values = {"1", "true", "yes", "y", "on"}
    falsy_values = {"0", "false", "no", "n", "off"}

    if normalized_value in truthy_values:
        return True
    if normalized_value in falsy_values:
        return False

    logger.warning(
        "Invalid boolean override for event key '%s': '%s'. Falling back to default '%s'.",
        key,
        raw_value,
        default_value,
    )
    return default_value


def _build_sns_message(response: dict[str, Any]) -> str:
    """Helper function: Build a human-readable summary body for SNS email delivery."""
    results = response.get("results", {})
    checks = results.get("checks", []) if isinstance(results, dict) else []

    def format_status_label(status: str) -> str:
        normalized = status.upper()
        if normalized == "PASSED":
            return "PASSED"
        if normalized == "FAILED":
            return "FAILED"
        if normalized == "SKIPPED":
            return "SKIPPED"
        return normalized

    def normalize_detail(check_detail: object) -> str:
        if check_detail is None:
            return ""
        # Avoid accidental embedded newlines/tabs from env vars or upstream payloads.
        detail: str = " ".join(str(check_detail).replace("\u200b", "").replace("\ufeff", "").split())
        return f"   [ {detail.strip()} ]" if detail else ""

    component_name = str(results.get("component_name_friendly") or response.get("component") or "UNKNOWN")
    environment = str(response.get("environment") or "unknown-environment")
    region = str(response.get("region") or "unknown-region")
    overall_status = str(results.get("overall_status") or response.get("status") or "UNKNOWN").upper()
    return_code = response.get("return_code")
    duration_seconds = response.get("duration_seconds")
    delivery_controls = response.get("delivery_controls", {})
    email_enabled_label = "Yes" if delivery_controls.get("ses_email_enabled") else "No"
    s3_enabled_label = "Yes" if delivery_controls.get("s3_results_enabled") else "No"

    lines: list[str] = [
        "*** RI.AI - Public API Sanity Monitoring Result ***",
        "",
        "=" * 80,
        f"Environment: {environment} | Cloud: AWS | Region: {region}",
        f"Component: {component_name} | Test Return code: {return_code}",
        f"Status: {format_status_label(overall_status)} | Duration (sec): {duration_seconds}",
        f"eMail enabled: {email_enabled_label} | S3 enabled: {s3_enabled_label}",
        "=" * 80,
        "",
        f"{'=' * 20} {component_name:^40} {'=' * 20}",
    ]

    valid_checks: list[dict[str, Any]] = [check for check in checks if isinstance(check, dict)]
    if valid_checks:
        check_column_width = max(len(str(check.get("check_name", "unknown"))) for check in valid_checks)
        for check in valid_checks:
            check_name = str(check.get("check_name", "unknown"))
            check_status = format_status_label(str(check.get("status", "UNKNOWN")))
            check_details = normalize_detail(check.get("details"))

            lines.append(f"| {check_name:<{check_column_width}} -> {check_status}{check_details}")
    else:
        lines.append("| No individual checks were reported.")

    lines.append("|")
    lines.append(f"| Overall sanity check for component '{component_name}': {format_status_label(overall_status)}")
    lines.append("=" * 80)

    return "\n".join(lines)


def _publish_summary_email(event: dict[str, Any], response: dict[str, Any]) -> None:
    """ Helper function: Publish formatted sanity summary to SNS if configured."""
    topic_arn = str(event.get("sns_topic_arn") or DEFAULT_SNS_TOPIC_ARN).strip()

    if not topic_arn:
        raise RuntimeError("SNS email notification enabled but DEFAULT_SNS_TOPIC_ARN is not configured.")

    subject_status = str(response.get("status", "unknown")).upper()
    environment_name = os.getenv("ENVIRONMENT_NAME", "unknown-environment")
    subject = f"[{subject_status}] Public API monitor - {environment_name}"
    message = _build_sns_message(response)

    try:
        sns_client = _get_sns_client()
        publish_response = sns_client.publish(
            TopicArn=topic_arn,
            Message=message,
            Subject=subject,
        )
        response["email_notification"] = "sent"
        response["email_topic_arn"] = topic_arn
        response["email_message_id"] = publish_response.get("MessageId")
    except Exception as exc:  # pylint: disable=broad-exception-caught
        response["email_notification"] = "failed"
        response["email_topic_arn"] = topic_arn
        response["email_error"] = str(exc)


def lambda_handler(event: Optional[dict[str, Any]], context: Any) -> dict[str, Any]:
    """Run public API sanity checks from Lambda.

    Args:
        event: Optional event payload containing runtime overrides.
        context: AWS Lambda runtime context.

    Returns:
        Structured response with status and execution metadata.

    """
    event = event or {}
    run_id = str(event.get("run_id") or getattr(context, "aws_request_id", "") or str(uuid.uuid4()))
    event["run_id"] = run_id

    _ensure_monitoring_logger_stream_handler(run_id=run_id)

    mem_handler, run_id_filter, attached_loggers = _attach_runtime_logging(run_id)
    logger.info("Starting env monitor run with run_id=%s (event items: %d)", run_id, len(event))

    for key in sorted(event.keys()):
        value = event.get(key)
        logger.debug("Lambda event payload: '%s'='%s'", key, _make_json_safe(value))

    try:
        _apply_event_overrides(event)
        optional_email_overrides = _collect_optional_email_overrides(event)
        s3_results_enabled = _resolve_bool_override(
            event=event,
            key="s3_results_enabled",
            default_value=DEFAULT_S3_RESULTS_ENABLED,
        )

        ses_email_enabled = _resolve_bool_override(
            event=event,
            key="ses_email_enabled",
            default_value=DEFAULT_SES_EMAIL_ENABLED,
        )

        # Load once on cold start, reload on warm starts so env overrides still apply.
        module_name = "monitoring_lambda.sanity_monitor"
        if module_name in sys.modules:
            sanity_monitor = importlib.reload(sys.modules[module_name])
        else:
            sanity_monitor = importlib.import_module(module_name)

        # sanity_monitor imports can create component loggers with propagate=False; attach buffer handler there as well.
        attached_loggers = _refresh_runtime_logging_targets(mem_handler)

        response: dict[str, Any] = {}
        return_code = 0

        try:
            start_time = time.time()

            ##########################################################################################################
            # Run the sanity monitor and collect results.                                                            #
            # The monitor should return structured results including a return code and details of individual checks. #
            ##########################################################################################################
            env, region, sanity_results = sanity_monitor.run_sanity_monitor(run_id=run_id)
            return_code = int(sanity_results.get_return_code())
            sanity_results_dict = sanity_results.to_dict()
        
            duration_seconds: float = round(time.time() - start_time, 2)

            overall_status: str = sanity_results.get_overall_status()
            response = {
                "component": MODULE_NAME,
                "environment": env,
                "region": region,
                "status": overall_status,
                "return_code": return_code,
                "duration_seconds": duration_seconds,
                "results": sanity_results_dict,
                "run_id": run_id
            }

            if optional_email_overrides:
                response.update(optional_email_overrides)

            response["delivery_controls"] = {
                "ses_email_enabled": ses_email_enabled,
                "s3_results_enabled": s3_results_enabled,
            }


            notification_activated = not DEFAULT_SEND_REPORT_ONLY_ON_FAILURE or return_code != 0
            if not notification_activated:
                response["notification"] = "skipped"
                response["notification_reason"] = "send_report_only_on_failure is true and sanity checks passed"
                logger.info("Sanity checks passed and send_report_only_on_failure is true; skipping notifications.")
            else:
                response["notification"] = "activated"
                logger.info("Notifications are activated for this run based on configuration and sanity check results.")


            # 1. Publish summary email to SNS if enabled and configured.
            if DEFAULT_SNS_ENABLED and notification_activated:

                _publish_summary_email(event, response)

            # 2. Optionally invoke a Bedrock Agent with the results for further analysis or actions.
            bedrock_delivery_enabled = ses_email_enabled or s3_results_enabled
            if DEFAULT_AGENT_ENABLED and notification_activated and bedrock_delivery_enabled:

                if not DEFAULT_AGENT_ID or not DEFAULT_AGENT_ALIAS_ID:
                    raise RuntimeError("Bedrock Agent invocation enabled but DEFAULT_AGENT_ID or DEFAULT_AGENT_ALIAS_ID is not configured.")
            
                if not DEFAULT_AGENT_REGION:
                    raise RuntimeError("Bedrock Agent invocation enabled but DEFAULT_AGENT_REGION is not configured to determine the endpoint.")
            
                if not DEFAULT_AGENT_RUNTIME_ENDPOINT_URL:
                    logger.warning("Bedrock Agent invocation enabled but DEFAULT_AGENT_RUNTIME_ENDPOINT_URL is not configured. Ensure that the endpoint URL is correctly set for the region and environment.")

                failed_checks = _collect_failed_checks(sanity_results_dict)
                failure_logs: list[str] = []
                if return_code != 0:
                    failure_logs = _extract_failure_logs(
                        mem_handler.get_lines(),
                        max_lines=DEFAULT_AGENT_MAX_FAILURE_LOG_LINES,
                        max_line_chars=DEFAULT_AGENT_MAX_FAILURE_LOG_LINE_CHARS,
                    )

                bedrock_input_payload = {
                    "task": "Analyze sanity monitor test results and summarize key findings.",
                    "run_id": run_id,
                    "test_date_time": datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC"),
                    "bedrock_agent_id": DEFAULT_AGENT_ID,
                    "bedrock_agent_alias_id": DEFAULT_AGENT_ALIAS_ID,
                    "environment": env,
                    "region": region,
                    "overall_result": overall_status,
                    "duration_seconds": duration_seconds,
                    "failed_checks": failed_checks,
                    "failure_logs": failure_logs,
                    "total_number_of_results": len(sanity_results_dict.get("checks", [])),
                    "results": sanity_results_dict,
                    "delivery_controls": {
                        "ses_email_enabled": ses_email_enabled,
                        "s3_results_enabled": s3_results_enabled,
                    },
                }
                if ses_email_enabled and optional_email_overrides:
                    bedrock_input_payload.update(optional_email_overrides)

                input_text, dropped_log_lines, was_truncated = _build_agent_input_with_guard(
                    bedrock_input_payload,
                    max_chars=DEFAULT_AGENT_MAX_INPUT_CHARS,
                )

                response["bedrock_context"] = {
                    "run_id": run_id,
                    "failed_checks_count": len(failed_checks),
                    "failure_log_lines_collected": len(failure_logs),
                    "failure_log_lines_dropped": dropped_log_lines,
                    "input_chars": len(input_text),
                    "input_truncated": was_truncated,
                }

                bedrock_agent = _get_bedrock_agent_client()
                agent_session_id = _to_bedrock_session_id(run_id)

                response["bedrock_context"].update(
                    {
                        "agent_connect_timeout_seconds": DEFAULT_AGENT_CONNECT_TIMEOUT_SECONDS,
                        "agent_read_timeout_seconds": DEFAULT_AGENT_READ_TIMEOUT_SECONDS,
                        "agent_max_attempts": DEFAULT_AGENT_MAX_ATTEMPTS,
                        "agent_enable_trace": DEFAULT_AGENT_ENABLE_TRACE,
                    }
                )

                logger.info(
                    "Invoking Bedrock Agent Runtime: service=%s endpoint=%s region=%s agent_id=%s alias_id=%s agent_session_id=%s",
                    bedrock_agent.meta.service_model.service_name,
                    bedrock_agent.meta.endpoint_url,
                    bedrock_agent.meta.region_name,
                    DEFAULT_AGENT_ID,
                    DEFAULT_AGENT_ALIAS_ID,
                    agent_session_id,
                )
                logger.info(
                    "Bedrock client timeouts: connect_timeout=%ss read_timeout=%ss max_attempts=%s",
                    DEFAULT_AGENT_CONNECT_TIMEOUT_SECONDS,
                    DEFAULT_AGENT_READ_TIMEOUT_SECONDS,
                    DEFAULT_AGENT_MAX_ATTEMPTS,
                )
                logger.info("Bedrock tracing: enableTrace=%s", DEFAULT_AGENT_ENABLE_TRACE)

                # Log exactly what failure log rows are included in the final payload sent to Bedrock.
                forwarded_failure_logs: list[str] = []
                try:
                    payload_for_logging = json.loads(input_text)
                    raw_forwarded_logs = payload_for_logging.get("failure_logs", [])
                    if isinstance(raw_forwarded_logs, list):
                        forwarded_failure_logs = [str(line) for line in raw_forwarded_logs]
                except Exception as exc:  # pylint: disable=broad-exception-caught
                    logger.warning("Unable to parse Bedrock input payload for failure log preview: %s", str(exc))

                logger.info(
                    "Forwarding %s failure log row(s) to Bedrock (run_id=%s)",
                    len(forwarded_failure_logs),
                    run_id,
                )
                for idx, failure_row in enumerate(forwarded_failure_logs, start=1):
                    logger.info("Forwarded failure_log[%s]: %s", idx, failure_row)

                try:
                    invoke_started_at = time.time()
                    invoke_response = bedrock_agent.invoke_agent(
                        agentId=DEFAULT_AGENT_ID,
                        agentAliasId=DEFAULT_AGENT_ALIAS_ID,
                        sessionId=agent_session_id,
                        inputText=input_text,
                        enableTrace=DEFAULT_AGENT_ENABLE_TRACE,
                    )
                    headers_received_at = time.time()

                    logger.debug(
                        "Bedrock invoke_agent top-level fields: %s",
                        {key: type(value).__name__ for key, value in invoke_response.items()},
                    )

                    agent_summary: dict[str, Any] = {
                        "invoked": True,
                        "agent_id": DEFAULT_AGENT_ID,
                        "agent_alias_id": DEFAULT_AGENT_ALIAS_ID,
                        "session_id": str(invoke_response.get("sessionId", "")),
                        "invoke_timing": {
                            "headers_latency_seconds": round(headers_received_at - invoke_started_at, 3),
                        },
                        "response_metadata": _make_json_safe(invoke_response.get("ResponseMetadata", {})),
                    }

                    completion_stream = invoke_response.get("completion")
                    if completion_stream is not None:
                        completion_summary = _consume_agent_completion_stream(
                            completion_stream,
                            stream_started_at=headers_received_at,
                        )
                        logger.info(
                            "Bedrock completion stream summary: status=%s event_count=%s trace_count=%s trace_preview=%s",
                            completion_summary.get("stream_status"),
                            completion_summary.get("event_count"),
                            completion_summary.get("trace_count"),
                            completion_summary.get("trace_preview"),
                        )
                        if completion_summary.get("stream_status") == "failed":
                            logger.warning(
                                "Bedrock completion stream failed: class=%s event_count=%s chunk_count=%s time_to_first_event_seconds=%s stream_elapsed_seconds=%s",
                                completion_summary.get("stream_failure_class"),
                                completion_summary.get("event_count"),
                                completion_summary.get("chunk_count"),
                                completion_summary.get("time_to_first_event_seconds"),
                                completion_summary.get("stream_elapsed_seconds"),
                            )
                        agent_summary["completion"] = completion_summary
                    else:
                        logger.warning("Bedrock invoke response did not include a completion stream.")

                    response["bedrock_agent"] = agent_summary

                except ClientError as exc:
                    error_code = exc.response.get("Error", {}).get("Code", "Unknown")
                    error_message = exc.response.get("Error", {}).get("Message", str(exc))
                    logger.error(
                        "Bedrock invoke_agent failed: code=%s message=%s endpoint=%s region=%s service=%s",
                        error_code,
                        error_message,
                        bedrock_agent.meta.endpoint_url,
                        bedrock_agent.meta.region_name,
                        bedrock_agent.meta.service_model.service_name,
                    )
                    logger.error(
                        "Debug hint: UnknownOperationException often indicates wrong endpoint/service (e.g., bedrock-runtime vs bedrock-agent-runtime) or unsupported region/private endpoint mismatch."
                    )
                    raise
            elif DEFAULT_AGENT_ENABLED and notification_activated and not bedrock_delivery_enabled:
                response["bedrock_agent"] = {
                    "invoked": False,
                    "reason": "Skipped because both ses_email_enabled and s3_results_enabled are false.",
                }
                logger.info(
                    "Skipping Bedrock Agent invocation because ses_email_enabled=%s and s3_results_enabled=%s.",
                    ses_email_enabled,
                    s3_results_enabled,
                )

        except Exception as exc:
            logger.exception("Sanity monitor execution failed with an exception -> %s.", str(exc))
            raise

        # Defensive conversion to avoid Lambda Runtime.MarshalError for non-JSON objects.
        json_safe_response = _make_json_safe(response)

        try:
            json.dumps(json_safe_response)
        except Exception as exc:  # pylint: disable=broad-exception-caught
            logger.error("Final response still not JSON serializable: %s", str(exc))
            logger.debug("Final response payload type map: %s", {k: type(v).__name__ for k, v in json_safe_response.items()})
            raise

        return json_safe_response

    finally:
        _detach_runtime_logging(mem_handler, run_id_filter, attached_loggers)