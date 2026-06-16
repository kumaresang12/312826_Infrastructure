"""Lambda utility to directly invoke a Bedrock Agent for diagnostics/testing.

Optional event fields:
- source: optional sender email override for downstream email action.
- recipient: optional recipient email override for downstream email action.
- reply_to: optional reply-to email override for downstream email action.
- ses_email_enabled: optional boolean override to enable/disable SES email delivery.
- s3_results_enabled: optional boolean override to enable/disable S3 result persistence.
"""

from __future__ import annotations

import json
import os
import uuid
from datetime import datetime, timezone
from typing import Any, Final

import boto3
from botocore.config import Config

# Default Bedrock Agent configuration; must be provided via event or environment variables.
DEFAULT_AGENT_REGION: Final[str] = os.getenv("DEFAULT_AGENT_REGION", os.getenv("REGION_NAME", "us-east-1"))
DEFAULT_AGENT_ID: Final[str] = os.getenv("DEFAULT_AGENT_ID", "")  # Agent ID must be supplied via env or event
DEFAULT_AGENT_ALIAS_ID: Final[str] = os.getenv("DEFAULT_AGENT_ALIAS_ID", "")  # Agent alias ID must be supplied via env or event

# Default flag to control whether to invoke the Bedrock Agent after sanity checks.
DEFAULT_AGENT_CONNECT_TIMEOUT_SECONDS: Final[int] = int(os.getenv("DEFAULT_AGENT_CONNECT_TIMEOUT_SECONDS", "10"))
DEFAULT_AGENT_READ_TIMEOUT_SECONDS: Final[int] = int(os.getenv("DEFAULT_AGENT_READ_TIMEOUT_SECONDS", "300"))
DEFAULT_AGENT_MAX_ATTEMPTS: Final[int] = int(os.getenv("DEFAULT_AGENT_MAX_ATTEMPTS", "2"))
DEFAULT_AGENT_ENABLE_TRACE: Final[bool] = os.getenv("DEFAULT_AGENT_ENABLE_TRACE", "true").lower() in {"1", "true", "yes", "on"}


def _collect_optional_email_overrides(event: dict[str, Any]) -> dict[str, Any]:
    """Collect optional email routing fields only when explicitly provided in event."""
    email_fields = ("source", "recipient", "reply_to")
    return {
        field: event[field]
        for field in email_fields
        if field in event and event[field] not in (None, "")
    }


def _collect_optional_delivery_overrides(event: dict[str, Any]) -> dict[str, Any]:
    """Collect optional delivery control switches when explicitly provided in event."""
    delivery_fields = ("ses_email_enabled", "s3_results_enabled")
    overrides = {
        field: event[field]
        for field in delivery_fields
        if field in event and event[field] not in (None, "")
    }
    if overrides:
        return {"delivery_controls": overrides}
    return {}


def _default_payload(run_id: str, region: str) -> dict[str, Any]:
    """Create a sample payload when none is provided in the event."""
    now_utc = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")
    return {
        "task": "Analyze sanity monitor test results and summarize key findings.",
        "run_id": run_id,
        "test_date_time": now_utc,
        "bedrock_agent_id": DEFAULT_AGENT_ID,
        "bedrock_agent_alias_id": DEFAULT_AGENT_ALIAS_ID,
        "environment": "dummy-test-environment01",
        "region": region,
        "overall_result": "failed",
        "duration_seconds": 0.96,
        "failed_checks": [
            {
                "check_name": "Simulated Failure [Only Test]",
                "status": "FAILED",
                "details": "Simulated failure for testing purposes: Simulated failure #1",
            }
        ],
        "failure_logs": [
            f"{now_utc} ERROR [cid={run_id}] monitor-public-endpoints: Simulated failure occurred: Simulated failure #1",
            f"{now_utc} ERROR [cid={run_id}] monitor-public-endpoints: Simulated failure #1: Endpoint called but it was raining cats and dogs, causing the endpoint to return an unexpected status code.",
            f"{now_utc} INFO [cid={run_id}] monitor-public-endpoints: | Simulated Failure [Only Test] -> FAILED [Simulated failure for testing purposes: Simulated failure #1]",
            f"{now_utc} INFO [cid={run_id}] monitor-public-endpoints: | Simulated Dependent Check [Only Test] -> SKIPPED [Dependent check skipped due to previous failure 'Endpoint called but it was raining cats and dogs, causing the endpoint to return an unexpected status code.']",
            f"{now_utc} INFO [cid={run_id}] monitor-public-endpoints: | Overall sanity check for component 'MONITOR-PUBLIC-ENDPOINTS': FAILED",
        ],
        "total_number_of_results": 3,
        "results": {
            "component_name": "monitor-public-endpoints",
            "component_name_friendly": "MONITOR-PUBLIC-ENDPOINTS",
            "overall_status": "FAILED",
            "return_code": 1,
            "checks": [
                {
                    "check_name": "OPA [Public Health Endpoint]",
                    "status": "PASSED",
                    "details": "endpoint=https://dummy-env.riai-dummy-domain.accenture.com/api/security-api/v1/policies/health",
                },
                {
                    "check_name": "Simulated Failure [Only Test]",
                    "status": "FAILED",
                    "details": "Simulated failure for testing purposes: Simulated failure #1",
                },
                {
                    "check_name": "Simulated Dependent Check [Only Test]",
                    "status": "SKIPPED",
                    "details": "Dependent check skipped due to previous failure 'Endpoint called but it was raining cats and dogs, causing the endpoint to return an unexpected status code.'",
                },
            ],
        },
        "delivery_controls": {
            "ses_email_enabled": True,
            "s3_results_enabled": True,
        },
    }


def lambda_handler(event: dict[str, Any] | None, context: Any) -> dict[str, Any]:
    """Invoke Bedrock Agent directly and return summary of streamed output."""
    del context
    event = event or {}

    agent_region = str(event.get("agent_region") or DEFAULT_AGENT_REGION)
    agent_id = str(event.get("agent_id") or DEFAULT_AGENT_ID)
    agent_alias_id = str(event.get("agent_alias_id") or DEFAULT_AGENT_ALIAS_ID)
    enable_trace = bool(event.get("enable_trace", DEFAULT_AGENT_ENABLE_TRACE))
    read_timeout = int(event.get("read_timeout", DEFAULT_AGENT_READ_TIMEOUT_SECONDS))
    connect_timeout = int(event.get("connect_timeout", DEFAULT_AGENT_CONNECT_TIMEOUT_SECONDS))
    max_attempts = int(event.get("max_attempts", DEFAULT_AGENT_MAX_ATTEMPTS))

    if not agent_id or not agent_alias_id:
        raise ValueError("agent_id and agent_alias_id are required (event or env DEFAULT_AGENT_ID/DEFAULT_AGENT_ALIAS_ID).")

    run_id = str(event.get("run_id") or f"manual-test-{uuid.uuid4()}")
    session_id = str(event.get("session_id") or f"direct-test-{uuid.uuid4()}")

    payload = event.get("payload")
    if not isinstance(payload, dict):
        payload = _default_payload(run_id=run_id, region=agent_region)

    # Collect optional email routing overrides from event
    optional_email_overrides = _collect_optional_email_overrides(event)
    if optional_email_overrides:
        payload.update(optional_email_overrides)

    optional_delivery_overrides = _collect_optional_delivery_overrides(event)
    if optional_delivery_overrides:
        payload.update(optional_delivery_overrides)

    input_text = json.dumps(payload, ensure_ascii=True)

    client = boto3.client(
        "bedrock-agent-runtime",
        region_name=agent_region,
        config=Config(
            connect_timeout=connect_timeout,
            read_timeout=read_timeout,
            retries={"max_attempts": max_attempts, "mode": "standard"},
        ),
    )

    response = client.invoke_agent(
        agentId=agent_id,
        agentAliasId=agent_alias_id,
        sessionId=session_id,
        inputText=input_text,
        enableTrace=enable_trace,
    )

    chunks: list[str] = []
    trace_count = 0
    for event_item in response.get("completion", []):
        if "chunk" in event_item and isinstance(event_item["chunk"], dict):
            chunk_bytes = event_item["chunk"].get("bytes")
            if isinstance(chunk_bytes, (bytes, bytearray)):
                chunks.append(chunk_bytes.decode("utf-8", errors="replace"))
        if "trace" in event_item:
            trace_count += 1

    return {
        "statusCode": 200,
        "body": {
            "http_status": response.get("ResponseMetadata", {}).get("HTTPStatusCode"),
            "session_id": response.get("sessionId"),
            "trace_events": trace_count,
            "agent_text": "".join(chunks),
            "response_metadata": response.get("ResponseMetadata", {}),
        },
    }


if __name__ == "__main__":
    local_result = lambda_handler({}, None)
    print(json.dumps(local_result, indent=2, ensure_ascii=True))