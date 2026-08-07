"""
S3 monitoring poller — background task that ingests Carsten's alert results.

Runs every N seconds (default 300 = 5 minutes). For each enabled environment
in the poller config, lists new JSON files in the S3 monitoring bucket,
downloads and processes them through the existing monitoring_service.process_batch().

Watermark (last-processed timestamp per environment) is persisted to S3 at
config/healthstatus-poller-state.json so it survives container restarts.

This module provides:
  - start_poller(): called from FastAPI lifespan to launch the background loop
  - stop_poller(): called on shutdown to cancel the loop
  - get_poller_status(): returns current poller state for admin visibility
  - get_poller_config() / save_poller_config(): read/write the S3 config file
"""

from __future__ import annotations

import asyncio
import json
import logging
from datetime import datetime, timezone
from typing import Any

import boto3
from botocore.exceptions import ClientError

from ..config import settings
from .monitoring_service import process_batch

logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# Module state
# ---------------------------------------------------------------------------

_poller_task: asyncio.Task | None = None
_poller_status: dict[str, Any] = {
    "running": False,
    "last_poll_at": None,
    "last_poll_result": None,
    "polls_completed": 0,
    "errors": [],
}


def get_poller_status() -> dict[str, Any]:
    """Return current poller status for admin visibility."""
    return {**_poller_status}


# ---------------------------------------------------------------------------
# S3 helpers
# ---------------------------------------------------------------------------

def _s3_client():
    return boto3.client("s3", region_name=settings.aws_region)


def _read_s3_json(bucket: str, key: str) -> dict | list | None:
    """Read and parse a JSON object from S3. Returns None if not found."""
    try:
        obj = _s3_client().get_object(Bucket=bucket, Key=key)
        return json.loads(obj["Body"].read().decode("utf-8"))
    except ClientError as e:
        if e.response.get("Error", {}).get("Code") in ("NoSuchKey", "404"):
            return None
        raise


def _write_s3_json(bucket: str, key: str, data: Any) -> None:
    """Write a JSON object to S3."""
    _s3_client().put_object(
        Bucket=bucket,
        Key=key,
        Body=json.dumps(data, indent=2).encode("utf-8"),
        ContentType="application/json",
    )


# ---------------------------------------------------------------------------
# Config management (admin API uses these)
# ---------------------------------------------------------------------------

def get_poller_config() -> dict:
    """Read the poller config from S3. Returns empty config if not found."""
    config = _read_s3_json(settings.alerts_s3_bucket, settings.alerts_s3_config_key)
    if config is None:
        return {"version": "1.0", "polled_environments": []}
    return config


def save_poller_config(config: dict) -> None:
    """Write the poller config back to S3."""
    _write_s3_json(settings.alerts_s3_bucket, settings.alerts_s3_config_key, config)


def _read_poller_state() -> dict:
    """Read the watermark state from S3. Returns empty dict if not found."""
    state = _read_s3_json(settings.alerts_s3_bucket, settings.alerts_s3_state_key)
    return state if state else {}


def _write_poller_state(state: dict) -> None:
    """Persist the watermark state to S3."""
    _write_s3_json(settings.alerts_s3_bucket, settings.alerts_s3_state_key, state)


# ---------------------------------------------------------------------------
# Polling logic
# ---------------------------------------------------------------------------

def _list_new_files(s3_folder: str, last_key: str | None) -> list[str]:
    """List JSON files in a monitoring folder that are newer than last_key.

    Files are named {env}-{timestamp}.json and sort lexicographically by time.
    We only process files whose key is strictly greater than last_key.
    """
    client = _s3_client()
    prefix = f"{settings.alerts_s3_prefix}{s3_folder}/"
    paginator = client.get_paginator("list_objects_v2")

    new_keys: list[str] = []
    for page in paginator.paginate(Bucket=settings.alerts_s3_bucket, Prefix=prefix):
        for obj in page.get("Contents", []):
            key = obj["Key"]
            if not key.endswith(".json"):
                continue
            if last_key is None or key > last_key:
                new_keys.append(key)

    new_keys.sort()
    return new_keys


def _map_check_to_component(check_name: str) -> str:
    """Map a check_name (e.g., TC-PUB-CANVAS-BACKEND-001) to a component ID.

    Extracts the component from the check name prefix pattern:
    TC-PUB-{COMPONENT}-NNN → component ID in lowercase with hyphens.
    """
    # Pattern: TC-PUB-CANVAS-BACKEND-001 → canvas-backend
    # Pattern: TC-PUB-SEC-API-001 → sec-api
    # Pattern: TC-ENT-MEM-API-001 → enterprise-memory
    parts = check_name.split("-")
    if len(parts) < 4:
        return check_name.lower()

    # Skip the prefix (TC) and category (PUB/ENT) — take everything between
    # those and the last numeric segment
    prefix_parts = parts[2:]  # e.g., ['CANVAS', '001'] or ['SEC', 'API', '001']
    # Remove trailing numeric parts
    component_parts = []
    for p in prefix_parts:
        if p.isdigit():
            break
        component_parts.append(p)

    return "-".join(component_parts).lower() if component_parts else check_name.lower()


def _convert_s3_file_to_batch(data: dict, environment_id: str) -> dict:
    """Convert Carsten's monitoring JSON schema to our MonitoringBatchInput format."""
    summary = data.get("summary", {})
    checks = data.get("checks", [])
    rca = data.get("root_cause_analysis", [])

    # Map root cause analysis by check_name for lookup
    rca_by_check: dict[str, str] = {}
    for r in rca:
        rca_by_check[r.get("check_name", "")] = r.get("analysis", "")

    # Build test case results
    results = []
    for check in checks:
        check_name = check.get("check_name", "")
        component_id = _map_check_to_component(check_name)
        raw_status = check.get("status", "UNKNOWN")

        results.append({
            "testCaseId": check_name,
            "testSubject": check.get("subject", ""),
            "componentId": component_id,
            "rawStatus": raw_status,
            "mappedStatus": "operational" if raw_status == "PASSED" else "major_outage",
            "responseTimeMs": check.get("response_time_ms"),
            "endpoint": None,
            "details": check.get("details"),
        })

    # Build root cause analysis entries
    rca_entries = []
    for check_name, analysis in rca_by_check.items():
        rca_entries.append({
            "testCaseId": check_name,
            "rootCause": analysis,
            "technicalDetails": None,
            "impact": None,
        })

    run = {
        "runId": summary.get("run_id"),
        "environmentId": environment_id,
        "region": summary.get("region", "us-east-1"),
        "testDateTime": summary.get("test_date_time_utc", ""),
        "overallResult": summary.get("overall_status", "UNKNOWN"),
        "durationSeconds": summary.get("duration_seconds"),
        "suite": summary.get("component", ""),
        "testName": summary.get("component", ""),
        "agentId": summary.get("agent_id"),
        "agentAliasId": summary.get("agent_alias_id"),
        "results": results,
        "technicalRootCauseAnalysis": rca_entries,
    }

    return {"runs": [run]}


def _poll_once() -> dict[str, Any]:
    """Execute one polling cycle. Returns a summary of what was processed."""
    config = get_poller_config()
    state = _read_poller_state()
    watermarks = state.get("watermarks", {})

    envs_processed = 0
    files_processed = 0
    errors: list[str] = []
    environments_updated: list[str] = []

    enabled_envs = [
        e for e in config.get("polled_environments", [])
        if e.get("enabled", True) and e.get("environment_id")
    ]

    client = _s3_client()

    for env_config in enabled_envs:
        s3_folder = env_config["s3_folder"]
        environment_id = env_config["environment_id"]
        last_key = watermarks.get(s3_folder)

        try:
            new_keys = _list_new_files(s3_folder, last_key)
            if not new_keys:
                continue

            envs_processed += 1
            for key in new_keys:
                try:
                    obj = client.get_object(
                        Bucket=settings.alerts_s3_bucket, Key=key
                    )
                    raw = json.loads(obj["Body"].read().decode("utf-8"))
                    batch = _convert_s3_file_to_batch(raw, environment_id)
                    process_batch(batch)
                    files_processed += 1
                    # Update watermark to this key
                    watermarks[s3_folder] = key
                except Exception as e:
                    err_msg = f"Error processing {key}: {e}"
                    logger.error(err_msg)
                    errors.append(err_msg)
                    # Still advance watermark past the bad file to avoid stuck loops
                    watermarks[s3_folder] = key

            environments_updated.append(environment_id)

        except Exception as e:
            err_msg = f"Error listing {s3_folder}: {e}"
            logger.error(err_msg)
            errors.append(err_msg)

    # Persist updated watermarks
    if files_processed > 0 or errors:
        state["watermarks"] = watermarks
        state["last_poll_at"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        try:
            _write_poller_state(state)
        except Exception as e:
            logger.error("Failed to persist poller state: %s", e)
            errors.append(f"State persistence failed: {e}")

    return {
        "environments_polled": len(enabled_envs),
        "environments_with_new_data": envs_processed,
        "files_processed": files_processed,
        "environments_updated": environments_updated,
        "errors": errors,
    }


# ---------------------------------------------------------------------------
# Background loop (asyncio)
# ---------------------------------------------------------------------------

async def _poll_loop():
    """Background polling loop. Runs _poll_once() every N seconds."""
    global _poller_status
    _poller_status["running"] = True
    interval = settings.alerts_poll_interval_seconds

    logger.info(
        "S3 poller started: bucket=%s, prefix=%s, interval=%ds",
        settings.alerts_s3_bucket,
        settings.alerts_s3_prefix,
        interval,
    )

    while True:
        try:
            # Run the synchronous poll in a thread to avoid blocking the event loop
            result = await asyncio.to_thread(_poll_once)
            _poller_status["last_poll_at"] = datetime.now(timezone.utc).strftime(
                "%Y-%m-%dT%H:%M:%SZ"
            )
            _poller_status["last_poll_result"] = result
            _poller_status["polls_completed"] += 1

            if result["errors"]:
                _poller_status["errors"] = result["errors"][-5:]  # Keep last 5
            else:
                _poller_status["errors"] = []

            if result["files_processed"] > 0:
                logger.info(
                    "Poll complete: %d files from %d envs",
                    result["files_processed"],
                    result["environments_with_new_data"],
                )
        except asyncio.CancelledError:
            logger.info("S3 poller cancelled")
            break
        except Exception as e:
            logger.exception("Poller cycle error: %s", e)
            _poller_status["errors"] = [str(e)]

        await asyncio.sleep(interval)

    _poller_status["running"] = False


def start_poller() -> None:
    """Start the background poller task. Call from FastAPI lifespan."""
    global _poller_task
    if not settings.alerts_poller_enabled:
        logger.info("S3 poller disabled (ALERTS_POLLER_ENABLED != true)")
        return
    if _poller_task is not None and not _poller_task.done():
        logger.warning("Poller already running")
        return
    _poller_task = asyncio.create_task(_poll_loop())


def stop_poller() -> None:
    """Stop the background poller task. Call from FastAPI shutdown."""
    global _poller_task
    if _poller_task and not _poller_task.done():
        _poller_task.cancel()
        _poller_task = None
    _poller_status["running"] = False
