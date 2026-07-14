"""
Admin write endpoints — require admin session.
"""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from ..auth import require_admin_session
from ..models.auth import AuthPrincipal
from ..models.enums import IncidentStatus, MaintenanceStatus, ScopeType, Severity, Visibility
from ..services import json_store
from ..services.event_dispatcher import dispatch_event_async

# Async helpers
_read = json_store.read_json_async
_write = json_store.write_json_async

router = APIRouter(prefix="/api/admin", tags=["admin"])


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _new_id(prefix: str) -> str:
    return f"{prefix}-{uuid.uuid4().hex[:12]}"


# --- Environment Health ---

class UpdateEnvironmentHealthRequest(BaseModel):
    manualStatus: Optional[str] = None
    manualOverrideActive: bool = False
    message: Optional[str] = None
    rationale: Optional[str] = None


@router.put("/environments/{environment_id}/health")
async def update_environment_health(
    environment_id: str,
    body: UpdateEnvironmentHealthRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Update manual environment health override."""
    env_health = await _read("environment_health.json")
    record = next((h for h in env_health if h["environmentId"] == environment_id), None)
    if not record:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Environment not found")

    record["manualOverrideActive"] = body.manualOverrideActive
    record["manualStatus"] = body.manualStatus if body.manualOverrideActive else None
    record["message"] = body.message
    record["rationale"] = body.rationale
    record["statusMode"] = "manual" if body.manualOverrideActive else "derived"
    record["updatedBy"] = "admin"
    record["updatedAt"] = _now_iso()

    if body.manualOverrideActive and body.manualStatus:
        record["effectiveStatus"] = body.manualStatus
    else:
        record["effectiveStatus"] = record.get("derivedStatus", "unknown")

    await _write("environment_health.json", env_health)

    # Audit
    await _append_audit("environment_health_updated", "environment", environment_id, principal)

    await dispatch_event_async(
        topic="health_changes",
        event_type="health_status_changed",
        title=f"Health updated: {environment_id}",
        summary=f"Status set to {record.get('effectiveStatus', 'unknown')}",
        severity="major" if record.get("effectiveStatus") in ("major_outage", "partial_outage") else "minor",
        environment_ids=[environment_id],
        context={"effectiveStatus": record.get("effectiveStatus")},
    )

    return record


# --- Component Configuration ---

class UpdateComponentConfigRequest(BaseModel):
    enabled: bool = True
    customDisplayName: Optional[str] = None
    notes: Optional[str] = None


@router.put("/environments/{environment_id}/components/{component_id}")
async def update_component_config(
    environment_id: str,
    component_id: str,
    body: UpdateComponentConfigRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Enable/disable a component for an environment."""
    env_components = await _read("environment_components.json")
    record = next(
        (ec for ec in env_components
         if ec["environmentId"] == environment_id and ec["componentId"] == component_id),
        None,
    )
    if not record:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Component config not found")

    record["enabled"] = body.enabled
    record["customDisplayName"] = body.customDisplayName
    record["notes"] = body.notes

    await _write("environment_components.json", env_components)
    await _append_audit("component_config_updated", "component", f"{environment_id}/{component_id}", principal)

    return record


# --- Incidents ---

class CreateIncidentRequest(BaseModel):
    title: str = Field(..., min_length=1, max_length=200)
    summary: str = ""
    severity: Severity = Severity.minor
    status: IncidentStatus = IncidentStatus.investigating
    scopeType: ScopeType = ScopeType.environment_component
    environmentIds: list[str] = []
    tierIds: list[str] = []
    componentIds: list[str] = []
    affectedDescription: Optional[str] = None
    visibility: Visibility = Visibility.internal
    customerImpact: Optional[str] = None
    internalNotes: Optional[str] = None


@router.post("/incidents", status_code=201)
async def create_incident(
    body: CreateIncidentRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Create a new incident."""
    incidents = await _read("incidents.json")
    now = _now_iso()
    inc_id = _new_id("inc")

    incident = {
        "id": inc_id,
        "title": body.title,
        "summary": body.summary,
        "severity": body.severity,
        "status": body.status,
        "scopeType": body.scopeType,
        "environmentIds": body.environmentIds,
        "tierIds": body.tierIds,
        "componentIds": body.componentIds,
        "affectedDescription": body.affectedDescription,
        "startedAt": now,
        "resolvedAt": None,
        "createdAt": now,
        "updatedAt": now,
        "visibility": body.visibility,
        "source": "manual",
        "customerImpact": body.customerImpact,
        "rootCause": None,
        "internalNotes": body.internalNotes,
        "updates": [],
    }
    incidents.append(incident)
    await _write("incidents.json", incidents)
    await _append_audit("incident_created", "incident", inc_id, principal)

    await dispatch_event_async(
        topic="incidents",
        event_type="incident_created",
        title=f"New incident: {body.title}",
        summary=f"{body.severity.upper()} — {body.title}",
        severity=body.severity,
        environment_ids=body.environmentIds,
        context={"incidentId": inc_id},
    )

    return incident


class UpdateIncidentRequest(BaseModel):
    title: Optional[str] = None
    summary: Optional[str] = None
    severity: Optional[Severity] = None
    status: Optional[IncidentStatus] = None
    environmentIds: Optional[list[str]] = None
    componentIds: Optional[list[str]] = None
    affectedDescription: Optional[str] = None
    customerImpact: Optional[str] = None
    rootCause: Optional[str] = None
    internalNotes: Optional[str] = None


@router.put("/incidents/{incident_id}")
async def update_incident(
    incident_id: str,
    body: UpdateIncidentRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Update an existing incident."""
    incidents = await _read("incidents.json")
    incident = next((i for i in incidents if i["id"] == incident_id), None)
    if not incident:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Incident not found")

    now = _now_iso()
    for field in ["title", "summary", "severity", "status", "environmentIds",
                  "componentIds", "affectedDescription", "customerImpact",
                  "rootCause", "internalNotes"]:
        val = getattr(body, field, None)
        if val is not None:
            incident[field] = val

    if body.status == "resolved" and not incident.get("resolvedAt"):
        incident["resolvedAt"] = now
    incident["updatedAt"] = now

    await _write("incidents.json", incidents)
    await _append_audit("incident_updated", "incident", incident_id, principal)

    event_type = "incident_resolved" if body.status == "resolved" else "incident_updated"
    await dispatch_event_async(
        topic="incidents",
        event_type=event_type,
        title=f"Incident {body.status or 'updated'}: {incident['title']}",
        summary=incident.get("summary", ""),
        severity=incident.get("severity", "minor"),
        environment_ids=incident.get("environmentIds", []),
        context={"incidentId": incident_id},
    )

    return incident


class AddIncidentUpdateRequest(BaseModel):
    status: IncidentStatus
    message: str = ""


@router.post("/incidents/{incident_id}/updates", status_code=201)
async def add_incident_update(
    incident_id: str,
    body: AddIncidentUpdateRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Add a timeline update to an incident."""
    incidents = await _read("incidents.json")
    incident = next((i for i in incidents if i["id"] == incident_id), None)
    if not incident:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Incident not found")

    now = _now_iso()
    update = {
        "id": _new_id("upd"),
        "status": body.status,
        "message": body.message,
        "createdAt": now,
    }
    incident["updates"].append(update)
    incident["status"] = body.status
    incident["updatedAt"] = now

    if body.status == "resolved" and not incident.get("resolvedAt"):
        incident["resolvedAt"] = now

    await _write("incidents.json", incidents)
    await _append_audit("incident_update_added", "incident", incident_id, principal)

    return update


# --- Maintenance ---

class CreateMaintenanceRequest(BaseModel):
    title: str = Field(..., min_length=1, max_length=200)
    description: str = ""
    status: MaintenanceStatus = MaintenanceStatus.scheduled
    transitionMode: str = "manual"
    impact: Severity = Severity.minor
    scopeType: ScopeType = ScopeType.environment
    environmentIds: list[str] = []
    tierIds: list[str] = []
    componentIds: list[str] = []
    startTime: str
    endTime: str
    userActionRequired: bool = False
    visibility: Visibility = Visibility.internal
    internalNotes: Optional[str] = None


@router.post("/maintenance", status_code=201)
async def create_maintenance(
    body: CreateMaintenanceRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Create a maintenance window."""
    maintenance = await _read("maintenance.json")
    now = _now_iso()
    mnt_id = _new_id("mnt")

    record = {
        "id": mnt_id,
        "title": body.title,
        "description": body.description,
        "status": body.status,
        "transitionMode": body.transitionMode,
        "impact": body.impact,
        "scopeType": body.scopeType,
        "environmentIds": body.environmentIds,
        "tierIds": body.tierIds,
        "componentIds": body.componentIds,
        "startTime": body.startTime,
        "endTime": body.endTime,
        "timezone": "UTC",
        "userActionRequired": body.userActionRequired,
        "visibility": body.visibility,
        "internalNotes": body.internalNotes,
        "updates": [],
    }
    maintenance.append(record)
    await _write("maintenance.json", maintenance)
    await _append_audit("maintenance_created", "maintenance", mnt_id, principal)

    await dispatch_event_async(
        topic="maintenance",
        event_type="maintenance_scheduled",
        title=f"Maintenance scheduled: {body.title}",
        summary=f"{body.startTime} — {body.endTime}",
        severity="minor",
        environment_ids=body.environmentIds,
        context={"maintenanceId": mnt_id},
    )

    return record


class UpdateMaintenanceRequest(BaseModel):
    title: Optional[str] = None
    description: Optional[str] = None
    status: Optional[MaintenanceStatus] = None
    startTime: Optional[str] = None
    endTime: Optional[str] = None
    internalNotes: Optional[str] = None


@router.put("/maintenance/{maintenance_id}")
async def update_maintenance(
    maintenance_id: str,
    body: UpdateMaintenanceRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Update a maintenance window."""
    maintenance = await _read("maintenance.json")
    record = next((m for m in maintenance if m["id"] == maintenance_id), None)
    if not record:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Maintenance not found")

    for field in ["title", "description", "status", "startTime", "endTime", "internalNotes"]:
        val = getattr(body, field, None)
        if val is not None:
            record[field] = val
    record["updatedAt"] = _now_iso()

    await _write("maintenance.json", maintenance)
    await _append_audit("maintenance_updated", "maintenance", maintenance_id, principal)

    maint_event = "maintenance_started" if body.status == "in_progress" else (
        "maintenance_completed" if body.status == "completed" else "maintenance_updated"
    )
    await dispatch_event_async(
        topic="maintenance",
        event_type=maint_event,
        title=f"Maintenance {body.status or 'updated'}: {record['title']}",
        summary=record.get("description", ""),
        severity="minor",
        environment_ids=record.get("environmentIds", []),
        context={"maintenanceId": maintenance_id},
    )

    return record


# --- Helpers ---

async def _append_audit(action: str, target_type: str, target_id: str, principal: AuthPrincipal):
    """Append an audit log entry."""
    audit_log = await _read("audit_log.json")
    audit_log.append({
        "id": _new_id("audit"),
        "actor": principal.subject,
        "actorRole": principal.role,
        "action": action,
        "targetType": target_type,
        "targetId": target_id,
        "createdAt": _now_iso(),
        "details": {},
    })
    await _write("audit_log.json", audit_log)


# --- Alert Rules ---

class CreateAlertRuleRequest(BaseModel):
    environmentId: str
    componentId: Optional[str] = None
    enabled: bool = True
    failureThreshold: int = 3
    recoveryThreshold: int = 2
    defaultSeverity: Severity = Severity.major
    cooldownMinutes: int = 30
    autoCreateIncident: bool = True
    autoResolveIncident: bool = True


@router.get("/alert-rules")
async def list_alert_rules(
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """List all alert rules."""
    return await _read("alert_rules.json")


@router.post("/alert-rules", status_code=201)
async def create_alert_rule(
    body: CreateAlertRuleRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Create a new alert rule."""
    rules = await _read("alert_rules.json")
    rule_id = _new_id("rule")
    rule = {
        "id": rule_id,
        "environmentId": body.environmentId,
        "componentId": body.componentId,
        "enabled": body.enabled,
        "failureThreshold": body.failureThreshold,
        "recoveryThreshold": body.recoveryThreshold,
        "defaultSeverity": body.defaultSeverity,
        "severityMapping": [],
        "cooldownMinutes": body.cooldownMinutes,
        "autoCreateIncident": body.autoCreateIncident,
        "autoResolveIncident": body.autoResolveIncident,
    }
    rules.append(rule)
    await _write("alert_rules.json", rules)
    await _append_audit("alert_rule_created", "alert_rule", rule_id, principal)
    return rule


@router.put("/alert-rules/{rule_id}")
async def update_alert_rule(
    rule_id: str,
    body: CreateAlertRuleRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Update an alert rule."""
    rules = await _read("alert_rules.json")
    rule = next((r for r in rules if r["id"] == rule_id), None)
    if not rule:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Rule not found")

    rule["environmentId"] = body.environmentId
    rule["componentId"] = body.componentId
    rule["enabled"] = body.enabled
    rule["failureThreshold"] = body.failureThreshold
    rule["recoveryThreshold"] = body.recoveryThreshold
    rule["defaultSeverity"] = body.defaultSeverity
    rule["cooldownMinutes"] = body.cooldownMinutes
    rule["autoCreateIncident"] = body.autoCreateIncident
    rule["autoResolveIncident"] = body.autoResolveIncident

    await _write("alert_rules.json", rules)
    await _append_audit("alert_rule_updated", "alert_rule", rule_id, principal)
    return rule


@router.delete("/alert-rules/{rule_id}", status_code=204)
async def delete_alert_rule(
    rule_id: str,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Delete an alert rule."""
    rules = await _read("alert_rules.json")
    rules = [r for r in rules if r["id"] != rule_id]
    await _write("alert_rules.json", rules)
    await _append_audit("alert_rule_deleted", "alert_rule", rule_id, principal)


# --- Subscriptions ---

@router.get("/subscriptions")
async def list_subscriptions(
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """List all subscriptions."""
    return await _read("subscriptions.json")


# --- Notification Outbox ---

@router.get("/notification-outbox")
async def list_notification_outbox(
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """List notification outbox drafts."""
    return await _read("notification_outbox.json")


@router.get("/notification-outbox/{notification_id}/html")
async def get_notification_html(
    notification_id: str,
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """Get the HTML content of a notification draft."""
    from fastapi.responses import HTMLResponse
    from ..config import settings

    outbox = await _read("notification_outbox.json")
    notif = next((n for n in outbox if n["id"] == notification_id), None)
    if not notif:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Notification not found")

    html_path = settings.data_dir / notif.get("htmlFilePath", "")
    # Path traversal protection: ensure resolved path is within data_dir
    try:
        html_path = html_path.resolve()
        if not html_path.is_relative_to(settings.data_dir.resolve()):
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Invalid file path")
    except (ValueError, OSError):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Invalid file path")
    if not html_path.exists():
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="HTML file not found")

    html_content = html_path.read_text(encoding="utf-8")
    return HTMLResponse(content=html_content)


# --- Audit Log ---

@router.get("/audit-log")
async def list_audit_log(
    _principal: AuthPrincipal = Depends(require_admin_session),
    limit: int = 100,
):
    """List audit log entries (newest first)."""
    audit_log = await _read("audit_log.json")
    sorted_log = sorted(audit_log, key=lambda x: x.get("createdAt", ""), reverse=True)
    return sorted_log[:limit]
