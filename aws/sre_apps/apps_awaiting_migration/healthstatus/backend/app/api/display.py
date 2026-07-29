"""
Display/read endpoints — require viewer or admin session.

These endpoints never expose internal identity registration metadata.
"""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status

from ..auth import require_viewer_session
from ..models.auth import AuthPrincipal
from ..models.responses import SummaryResponse
from ..services import json_store
from ..services.status_service import (
    derive_component_status,
    derive_environment_status,
    get_summary_data,
)

# Async helpers
_read = json_store.read_json_async

router = APIRouter(prefix="/api", tags=["display"])


def _strip_identity(env: dict) -> dict:
    """Remove identityRegistration from an environment record."""
    return {k: v for k, v in env.items() if k != "identityRegistration"}


@router.get("/status/summary", response_model=SummaryResponse)
async def status_summary(
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """Full summary payload for the dashboard."""
    return await get_summary_data()


@router.get("/environments")
async def list_environments(
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """List all environments without identity metadata."""
    environments = await _read("environments.json")
    return [_strip_identity(e) for e in environments]


@router.get("/environments/{environment_id}")
async def get_environment(
    environment_id: str,
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """Get a single environment detail (no identity metadata)."""
    environments = await _read("environments.json")
    env = next((e for e in environments if e["id"] == environment_id), None)
    if not env:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Environment not found")
    return _strip_identity(env)


@router.get("/environments/{environment_id}/status")
async def get_environment_status(
    environment_id: str,
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """Get environment health record including derived and effective status."""
    env_health = await _read("environment_health.json")
    health_checks = await _read("health_checks.json")
    env_components = await _read("environment_components.json")

    record = next((h for h in env_health if h["environmentId"] == environment_id), None)
    if not record:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Environment health not found")

    # Recompute derived status
    derived = derive_environment_status(environment_id, env_components, health_checks)

    # Only overwrite stored values when we have concrete derived data
    if derived.value != "unknown":
        record["derivedStatus"] = derived.value
        record["effectiveStatus"] = derived.value

    # Manual override always wins
    if record.get("manualOverrideActive") and record.get("manualStatus"):
        record["effectiveStatus"] = record["manualStatus"]
    return record


@router.get("/environments/{environment_id}/components")
async def get_environment_components(
    environment_id: str,
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """Get component configuration and health for an environment."""
    env_components = await _read("environment_components.json")
    components = await _read("components.json")
    health_checks = await _read("health_checks.json")

    env_comps = [ec for ec in env_components if ec["environmentId"] == environment_id]
    if not env_comps:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Environment not found")

    result = []
    for ec in env_comps:
        comp_def = next((c for c in components if c["id"] == ec["componentId"]), None)
        comp_status = derive_component_status(
            environment_id, ec["componentId"], health_checks
        )
        checks = [
            c for c in health_checks
            if c.get("environmentId") == environment_id
            and c.get("componentId") == ec["componentId"]
        ]
        result.append({
            "environmentId": environment_id,
            "componentId": ec["componentId"],
            "enabled": ec.get("enabled", True),
            "customDisplayName": ec.get("customDisplayName"),
            "displayName": (
                ec.get("customDisplayName")
                or (comp_def["displayName"] if comp_def else ec["componentId"])
            ),
            "description": comp_def.get("description", "") if comp_def else "",
            "category": comp_def.get("category", "") if comp_def else "",
            "status": comp_status.value,
            "checks": checks,
        })
    return result


@router.get("/components")
async def list_components(
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """List all default component definitions."""
    return await _read("components.json")


@router.get("/incidents")
async def list_incidents(
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """List all incidents."""
    return await _read("incidents.json")


@router.get("/incidents/{incident_id}")
async def get_incident(
    incident_id: str,
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """Get a single incident."""
    incidents = await _read("incidents.json")
    incident = next((i for i in incidents if i["id"] == incident_id), None)
    if not incident:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Incident not found")
    return incident


@router.get("/maintenance")
async def list_maintenance(
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """List all maintenance windows."""
    return await _read("maintenance.json")


@router.get("/maintenance/{maintenance_id}")
async def get_maintenance(
    maintenance_id: str,
    _principal: AuthPrincipal = Depends(require_viewer_session),
):
    """Get a single maintenance window."""
    maintenance = await _read("maintenance.json")
    record = next((m for m in maintenance if m["id"] == maintenance_id), None)
    if not record:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Maintenance window not found")
    return record


@router.get("/event-log")
async def get_event_log(
    _principal: AuthPrincipal = Depends(require_viewer_session),
    limit: int = 50,
):
    """Get recent audit/event log entries."""
    audit_log = await _read("audit_log.json")
    # Return most recent entries first
    sorted_log = sorted(audit_log, key=lambda x: x.get("createdAt", ""), reverse=True)
    return sorted_log[:limit]


@router.get("/environments/{environment_id}/monitoring-runs")
async def get_environment_monitoring_runs(
    environment_id: str,
    _principal: AuthPrincipal = Depends(require_viewer_session),
    limit: int = 5,
):
    """Get recent monitoring runs for an environment."""
    runs = await _read("monitoring_runs.json")
    env_runs = [r for r in runs if r.get("environmentId") == environment_id]
    env_runs.sort(key=lambda x: x.get("testDateTime", ""), reverse=True)
    return env_runs[:limit]
