"""AWS Lambda handler for persisting monitoring results to S3, triggered by Bedrock agents."""
import importlib
import json
import logging
import os
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict

import boto3

SCRIPTS_ROOT = Path(__file__).resolve().parent.parent
if str(SCRIPTS_ROOT) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_ROOT))

JsonLogFormatter = importlib.import_module("utilities.log_formatters").JsonLogFormatter

s3 = boto3.client("s3")

# S3 destination configuration via environment variables.
DEFAULT_S3_RESULTS_BUCKET: str = os.getenv("DEFAULT_S3_RESULTS_BUCKET", "")
DEFAULT_S3_RESULTS_BASE_PREFIX: str = os.getenv("DEFAULT_S3_RESULTS_BASE_PREFIX", "monitoring-results/")

logger = logging.getLogger("s3_results_lambda")
logger.setLevel(logging.DEBUG)
logger.propagate = False

cloudwatch_formatter = JsonLogFormatter(datefmt=None)
console_handler = logging.StreamHandler()
console_handler.setLevel(logging.DEBUG)
console_handler.setFormatter(cloudwatch_formatter)
logger.addHandler(console_handler)


def _build_s3_key(base_prefix: str, environment: str, timestamp_utc: datetime) -> str:
    """Build the S3 object key: <base_prefix>/<environment>/<environment>-<ISO_timestamp>.json"""
    # Normalize prefix to always end with /
    prefix = base_prefix.rstrip("/") + "/" if base_prefix else ""
    # ISO timestamp without colons (S3-safe): 2026-06-02T143022Z
    ts_str = timestamp_utc.strftime("%Y-%m-%dT%H%M%SZ")
    return f"{prefix}{environment}/{environment}-{ts_str}.json"


def _validate_results_payload(results_json: Any) -> dict:
    """Parse and validate the results JSON payload."""
    if isinstance(results_json, str):
        parsed = json.loads(results_json)
    elif isinstance(results_json, dict):
        parsed = results_json
    else:
        raise ValueError(f"results_json must be a JSON string or dict, got {type(results_json).__name__}")

    if not isinstance(parsed, dict):
        raise ValueError("results_json must deserialize to a JSON object (dict)")

    return parsed


def lambda_handler(event: Dict[str, Any], context: Any) -> Dict[str, Any]:
    """
    AWS Lambda handler for persisting monitoring results to S3.

    Designed to be invoked as a Bedrock Agent action-group function.
    The agent passes the structured monitoring results JSON which gets
    written to S3 with environment-based folder organization.

    Args:
        event: The Lambda event containing action-group parameters.
        context: The Lambda context object.

    Returns:
        Bedrock action-group response dict.
    """
    run_id: str = (getattr(context, "aws_request_id", None) if context is not None else None) or str(uuid.uuid4())
    cloudwatch_formatter.set_default_run_id(run_id)

    try:
        action_group = event.get("actionGroup", "s3_results")
        function = event.get("function", "save_results_to_s3")
        message_version = event.get("messageVersion", 1)
        event_parameters = event.get("parameters", [])
        parameters = {p["name"]: p["value"] for p in event_parameters}

        logger.info("===> Received event for actionGroup: %s, function: %s <===", action_group, function)
        logger.debug("Event parameters keys: %s, run_id: %s", list(parameters.keys()), run_id)

        # Extract required parameters.
        environment = parameters.get("environment", "").strip()
        if not environment:
            raise ValueError("Parameter 'environment' is required and must not be empty.")

        # Validate 'environment' to prevent path traversal or invalid S3 keys.
        if any(sep in environment for sep in ("/", "\\", "\x00")) or environment.startswith(".") or ".." in environment:
            raise ValueError("Parameter 'environment' must not contain path separators or traversal sequences.")

        results_json_raw = parameters.get("results_json", "")
        if not results_json_raw:
            raise ValueError("Parameter 'results_json' is required and must not be empty.")

        results_payload = _validate_results_payload(results_json_raw)

        # Resolve bucket — parameter override > env var.
        bucket = parameters.get("bucket", "").strip() or DEFAULT_S3_RESULTS_BUCKET
        if not bucket:
            raise RuntimeError(
                "S3 bucket not configured. Set DEFAULT_S3_RESULTS_BUCKET env var or pass 'bucket' parameter."
            )

        # Resolve base prefix — parameter override > env var.
        base_prefix = parameters.get("base_prefix", "").strip() or DEFAULT_S3_RESULTS_BASE_PREFIX

        # Validate base prefix to prevent absolute paths or path traversal.
        if base_prefix.startswith("/") or ".." in base_prefix:
            raise ValueError("Parameter 'base_prefix' must be a relative S3 key prefix and must not contain '..'.")

        # Build the S3 key.
        now_utc = datetime.now(timezone.utc)
        s3_key = _build_s3_key(base_prefix, environment, now_utc)

        # Serialize with indentation for readability.
        body = json.dumps(results_payload, indent=2, ensure_ascii=False, default=str)

        logger.info(
            "Writing results to s3://%s/%s (size: %d bytes, environment: %s)",
            bucket,
            s3_key,
            len(body.encode("utf-8")),
            environment,
        )

        s3.put_object(
            Bucket=bucket,
            Key=s3_key,
            Body=body.encode("utf-8"),
            ContentType="application/json",
            ServerSideEncryption="AES256",
        )

        logger.info("===> Results persisted successfully to s3://%s/%s <===", bucket, s3_key)

        # Construct Bedrock Agent action-group response.
        response_body = {
            "TEXT": {
                "body": (
                    f"Results saved successfully to s3://{bucket}/{s3_key} "
                    f"({len(body.encode('utf-8'))} bytes)."
                )
            }
        }
        action_response = {
            "actionGroup": action_group,
            "function": function,
            "functionResponse": {
                "responseBody": response_body
            },
        }
        response = {
            "runId": run_id,
            "response": action_response,
            "messageVersion": message_version,
        }

        logger.info("Response: %s", response)
        return response

    except (ValueError, json.JSONDecodeError) as e:
        logger.error("Validation error: %s", str(e))
        error_body = {
            "TEXT": {
                "body": f"Validation error: {str(e)}"
            }
        }
        return {
            "response": {
                "actionGroup": event.get("actionGroup", "unknown"),
                "function": event.get("function", "unknown"),
                "functionResponse": {
                    "responseBody": error_body
                }
            },
            "messageVersion": event.get("messageVersion", 1),
        }
    except KeyError as e:
        logger.error("Missing required field: %s", str(e))
        error_body = {
            "TEXT": {
                "body": f"Error: missing field {str(e)}"
            }
        }
        return {
            "response": {
                "actionGroup": event.get("actionGroup", "unknown"),
                "function": event.get("function", "unknown"),
                "functionResponse": {
                    "responseBody": error_body
                }
            },
            "messageVersion": event.get("messageVersion", 1),
        }
    except Exception as e:
        logger.error("Unexpected error: %s", str(e), exc_info=True)
        error_body = {
            "TEXT": {
                "body": f"Internal server error: {str(e)}"
            }
        }
        return {
            "response": {
                "actionGroup": event.get("actionGroup", "unknown"),
                "function": event.get("function", "unknown"),
                "functionResponse": {
                    "responseBody": error_body
                }
            },
            "messageVersion": event.get("messageVersion", 1),
        }
