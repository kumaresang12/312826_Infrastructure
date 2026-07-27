"""
Monitoring ingestion service.

Handles batch status updates, persists runs, updates checks,
recomputes derived statuses, evaluates alert rules, and manages
auto-incidents and notification drafts.
"""

from __future__ import annotations

import uuid
from datetime import datetime, timezone
from typing import Any

from ..models.enums import HealthStatus, IncidentStatus, Severity
from . import json_store
from .event_dispatcher import dispatch_event
from .status_service import derive_component_status, derive_environment_status


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _new_id(prefix: str) -> str:
    return f"{prefix}-{uuid.uuid4().hex[:12]}"


def _map_raw_status(raw: str) -> str:
    """Map raw PASSED/FAILED to a health status value."""
    if raw.upper() == "PASSED":
        return "operational"
    elif raw.upper() == "FAILED":
        return "major_outage"
    return "unknown"


def process_batch(batch: dict) -> dict:
    """
    Process a monitoring batch submission.

    Steps:
    1. Persist monitoring run(s)
    2. Update latest health checks
    3. Recompute component/environment derived status
    4. Evaluate alert rules
    5. Create/resolve auto-incidents
    6. Generate notification drafts
    7. Append audit events

    Returns a summary of actions taken.
    """
    runs = batch.get("runs", [])
    if not runs:
        return {"processed": 0, "errors": ["No runs provided"]}

    # Load current data
    monitoring_runs = json_store.read_json("monitoring_runs.json")
    health_checks = json_store.read_json("health_checks.json")
    env_health = json_store.read_json("environment_health.json")
    env_components = json_store.read_json("environment_components.json")
    alert_rules = json_store.read_json("alert_rules.json")
    incidents = json_store.read_json("incidents.json")
    audit_log = json_store.read_json("audit_log.json")
    notification_outbox = json_store.read_json("notification_outbox.json")

    actions_taken: list[str] = []
    environments_updated: set[str] = set()
    incidents_created: list[str] = []
    incidents_resolved: list[str] = []

    for run in runs:
        run_id = run.get("runId") or _new_id("run")
        env_id = run.get("environmentId", "")
        now = _now_iso()

        # Build the monitoring run record
        run_record = {
            "runId": run_id,
            "environmentId": env_id,
            "region": run.get("region", "us-east-1"),
            "testDateTime": run.get("testDateTime", now),
            "overallResult": run.get("overallResult", "UNKNOWN"),
            "durationSeconds": run.get("durationSeconds"),
            "suite": run.get("suite", ""),
            "testName": run.get("testName", ""),
            "agentId": run.get("agentId"),
            "agentAliasId": run.get("agentAliasId"),
            "results": run.get("results", []),
            "technicalRootCauseAnalysis": run.get("technicalRootCauseAnalysis", []),
        }
        monitoring_runs.append(run_record)

        # Process individual test case results
        for result in run.get("results", []):
            test_case_id = result.get("testCaseId", "")
            component_id = result.get("componentId", "")
            raw_status = result.get("rawStatus", "UNKNOWN")
            mapped = result.get("mappedStatus") or _map_raw_status(raw_status)

            if not component_id or not test_case_id:
                continue

            # Update or create health check record
            existing = next(
                (c for c in health_checks
                 if c["environmentId"] == env_id
                 and c["componentId"] == component_id
                 and c["checkId"] == test_case_id),
                None,
            )
            check_record = {
                "environmentId": env_id,
                "componentId": component_id,
                "checkId": test_case_id,
                "checkName": result.get("testSubject", ""),
                "status": mapped,
                "rawStatus": raw_status,
                "responseTimeMs": result.get("responseTimeMs"),
                "details": result.get("details"),
                "endpoint": result.get("endpoint"),
                "latestRunId": run_id,
                "updatedAt": run.get("testDateTime", now),
            }
            if existing:
                idx = health_checks.index(existing)
                health_checks[idx] = check_record
            else:
                health_checks.append(check_record)

            environments_updated.add(env_id)

        actions_taken.append(f"run {run_id} for {env_id} processed")

    # Recompute derived environment statuses for affected environments
    for env_id in environments_updated:
        derived = derive_environment_status(env_id, env_components, health_checks)
        eh = next((h for h in env_health if h["environmentId"] == env_id), None)
        if eh:
            old_status = eh.get("effectiveStatus", "unknown")
            eh["derivedStatus"] = derived.value
            if not eh.get("manualOverrideActive"):
                eh["effectiveStatus"] = derived.value
            eh["updatedBy"] = "monitoring"
            eh["updatedAt"] = _now_iso()

            new_status = eh.get("effectiveStatus", "unknown")
            if old_status != new_status:
                dispatch_event(
                    topic="health_changes",
                    event_type="health_status_changed",
                    title=f"Health changed: {env_id}",
                    summary=f"Status changed from {old_status} to {new_status}",
                    severity="major" if new_status in ("major_outage", "partial_outage") else "minor",
                    environment_ids=[env_id],
                    context={"oldStatus": old_status, "newStatus": new_status},
                )

    # Evaluate alert rules for affected environments
    for env_id in environments_updated:
        env_rules = [
            r for r in alert_rules
            if r.get("enabled") and r.get("environmentId") == env_id
        ]
        for rule in env_rules:
            rule_component = rule.get("componentId")
            if rule_component:
                # Per-component rule
                _evaluate_rule(
                    rule, env_id, rule_component, health_checks,
                    incidents, audit_log, notification_outbox,
                    incidents_created, incidents_resolved,
                )
            else:
                # Environment-wide default rule: check all components
                comp_ids = set(
                    c["componentId"] for c in health_checks
                    if c["environmentId"] == env_id
                )
                for comp_id in comp_ids:
                    _evaluate_rule(
                        rule, env_id, comp_id, health_checks,
                        incidents, audit_log, notification_outbox,
                        incidents_created, incidents_resolved,
                    )

    # Persist all changes — retain only the last 100 monitoring runs
    _MAX_RUNS = 100
    if len(monitoring_runs) > _MAX_RUNS:
        monitoring_runs = monitoring_runs[-_MAX_RUNS:]
    json_store.write_json("monitoring_runs.json", monitoring_runs)
    json_store.write_json("health_checks.json", health_checks)
    json_store.write_json("environment_health.json", env_health)
    json_store.write_json("incidents.json", incidents)
    json_store.write_json("audit_log.json", audit_log)
    json_store.write_json("notification_outbox.json", notification_outbox)

    return {
        "processed": len(runs),
        "environmentsUpdated": list(environments_updated),
        "incidentsCreated": incidents_created,
        "incidentsResolved": incidents_resolved,
        "actions": actions_taken,
    }


def _evaluate_rule(
    rule: dict,
    env_id: str,
    component_id: str,
    health_checks: list[dict],
    incidents: list[dict],
    audit_log: list[dict],
    notification_outbox: list[dict],
    incidents_created: list[str],
    incidents_resolved: list[str],
) -> None:
    """Evaluate an alert rule for one environment/component pair."""
    # Get all checks for this env/component
    checks = [
        c for c in health_checks
        if c["environmentId"] == env_id and c["componentId"] == component_id
    ]
    if not checks:
        return

    # Determine current component health
    failing_checks = [
        c for c in checks if c.get("status") not in ("operational", "unknown")
    ]
    all_healthy = len(failing_checks) == 0

    # Find existing active auto-incident for this env/component
    active_incident = next(
        (i for i in incidents
         if i.get("source") == "monitoring_automation"
         and i.get("status") not in ("resolved", "cancelled")
         and env_id in i.get("environmentIds", [])
         and component_id in i.get("componentIds", [])),
        None,
    )

    failure_threshold = rule.get("failureThreshold", 3)
    recovery_threshold = rule.get("recoveryThreshold", 2)
    now = _now_iso()

    if not all_healthy and not active_incident and rule.get("autoCreateIncident", True):
        # Check if failure threshold is met (simplified: if any check is failing)
        # For MVP, we treat a single batch failure as meeting threshold=1
        # For threshold > 1, we'd need historical run counting (deferred)
        if failure_threshold <= 1 or len(failing_checks) >= failure_threshold:
            # Create auto-incident
            inc_id = _new_id("inc")
            severity = rule.get("defaultSeverity", "major")
            component_display = component_id.replace("-", " ").title()

            incident = {
                "id": inc_id,
                "title": f"{component_display} issue in {env_id}",
                "summary": f"Automated monitoring detected failures in {component_display} for {env_id}.",
                "severity": severity,
                "status": "investigating",
                "scopeType": "environment_component",
                "environmentIds": [env_id],
                "tierIds": [],
                "componentIds": [component_id],
                "affectedDescription": f"{env_id} {component_display}",
                "startedAt": now,
                "resolvedAt": None,
                "createdAt": now,
                "updatedAt": now,
                "visibility": "internal",
                "source": "monitoring_automation",
                "customerImpact": None,
                "rootCause": None,
                "internalNotes": None,
                "updates": [{
                    "id": _new_id("upd"),
                    "status": "investigating",
                    "message": f"Auto-created: monitoring detected {len(failing_checks)} failing check(s).",
                    "createdAt": now,
                }],
            }
            incidents.append(incident)
            incidents_created.append(inc_id)

            dispatch_event(
                topic="incidents",
                event_type="incident_created",
                title=f"Auto-incident: {component_display} issue in {env_id}",
                summary=f"Monitoring detected {len(failing_checks)} failing check(s)",
                severity=severity,
                environment_ids=[env_id],
                context={"incidentId": inc_id, "source": "monitoring_automation"},
            )

            # Audit
            audit_log.append({
                "id": _new_id("audit"),
                "actor": "monitoring-automation",
                "actorRole": "monitoring",
                "action": "incident_auto_created",
                "targetType": "incident",
                "targetId": inc_id,
                "createdAt": now,
                "details": {
                    "environmentId": env_id,
                    "componentId": component_id,
                    "ruleId": rule.get("id"),
                    "failingChecks": len(failing_checks),
                },
            })

            # Notification draft
            _create_notification_draft(
                notification_outbox,
                "incident_created",
                f"Incident created: {component_display} issue in {env_id}",
                incident,
            )

    elif all_healthy and active_incident and rule.get("autoResolveIncident", True):
        # Auto-resolve (simplified: treat single healthy batch as recovery)
        active_incident["status"] = "resolved"
        active_incident["resolvedAt"] = now
        active_incident["updatedAt"] = now
        active_incident["updates"].append({
            "id": _new_id("upd"),
            "status": "resolved",
            "message": "Auto-resolved: all monitoring checks passing.",
            "createdAt": now,
        })
        incidents_resolved.append(active_incident["id"])

        dispatch_event(
            topic="incidents",
            event_type="incident_resolved",
            title=f"Auto-resolved: {active_incident['title']}",
            summary="All monitoring checks passing",
            severity=active_incident.get("severity", "minor"),
            environment_ids=active_incident.get("environmentIds", []),
            context={"incidentId": active_incident["id"], "source": "monitoring_automation"},
        )

        # Audit
        audit_log.append({
            "id": _new_id("audit"),
            "actor": "monitoring-automation",
            "actorRole": "monitoring",
            "action": "incident_auto_resolved",
            "targetType": "incident",
            "targetId": active_incident["id"],
            "createdAt": now,
            "details": {
                "environmentId": env_id,
                "componentId": component_id,
                "ruleId": rule.get("id"),
            },
        })

        # Notification draft
        _create_notification_draft(
            notification_outbox,
            "incident_resolved",
            f"Incident resolved: {active_incident['title']}",
            active_incident,
        )


def _create_notification_draft(
    outbox: list[dict],
    event_type: str,
    subject: str,
    context: dict,
) -> None:
    """Create a local HTML notification draft."""
    import html as html_mod

    from ..config import settings

    notif_id = _new_id("notif")
    html_filename = f"{notif_id}.html"
    html_path = settings.outbox_dir / html_filename
    now = _now_iso()

    # Escape all user-controlled values to prevent stored XSS
    esc_subject = html_mod.escape(subject)
    esc_event_type = html_mod.escape(event_type)
    esc_title = html_mod.escape(context.get('title', 'N/A'))
    esc_severity = html_mod.escape(context.get('severity', 'N/A'))
    esc_status = html_mod.escape(context.get('status', 'N/A'))
    esc_envs = html_mod.escape(', '.join(context.get('environmentIds', [])))
    esc_comps = html_mod.escape(', '.join(context.get('componentIds', [])))
    esc_summary = html_mod.escape(context.get('summary', ''))

    # Generate simple HTML content
    html_content = f"""<!DOCTYPE html>
<html>
<head><meta charset="utf-8"><title>{esc_subject}</title></head>
<body style="font-family: system-ui, sans-serif; padding: 20px; max-width: 600px;">
<h2 style="color: #1a1f36;">{esc_subject}</h2>
<p><strong>Type:</strong> {esc_event_type}</p>
<p><strong>Time:</strong> {now}</p>
<hr>
<p><strong>Title:</strong> {esc_title}</p>
<p><strong>Severity:</strong> {esc_severity}</p>
<p><strong>Status:</strong> {esc_status}</p>
<p><strong>Environments:</strong> {esc_envs}</p>
<p><strong>Components:</strong> {esc_comps}</p>
<p>{esc_summary}</p>
<hr>
<p style="color: #666; font-size: 12px;">reinvention.ai Platform Status — Local notification draft</p>
</body>
</html>"""

    # Write HTML file
    settings.outbox_dir.mkdir(parents=True, exist_ok=True)
    html_path.write_text(html_content, encoding="utf-8")

    # Add to outbox index
    outbox.append({
        "id": notif_id,
        "type": event_type,
        "subject": subject,
        "recipientEmail": "subscribers@local",
        "htmlFilePath": f"outbox/html/{html_filename}",
        "status": "drafted",
        "createdAt": now,
    })
