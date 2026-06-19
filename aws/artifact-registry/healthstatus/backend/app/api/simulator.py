"""
Alert simulation endpoints — admin-only utility for testing the alert pipeline.

Generates synthetic monitoring results that flow through the full processing
pipeline: health check updates → derived status → alert rule evaluation →
auto-incident creation → notification dispatch → email outbox.

All simulated incidents are tagged with source="simulation" so they are
visually distinguishable in the dashboard.
"""

from __future__ import annotations

import asyncio
import uuid
from datetime import datetime, timezone
from typing import Optional

from fastapi import APIRouter, Depends
from pydantic import BaseModel

from ..auth import require_admin_session
from ..models.auth import AuthPrincipal
from ..services.monitoring_service import process_batch

router = APIRouter(prefix="/api/admin/simulator", tags=["simulator"])


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


class SimulateAlertRequest(BaseModel):
    """Input for simulating a monitoring alert."""
    environmentId: str
    componentId: str
    status: str = "FAILED"  # PASSED or FAILED
    checkName: Optional[str] = None
    subject: Optional[str] = None
    details: Optional[str] = None


class SimulateAlertResponse(BaseModel):
    """Result of the simulation."""
    processed: int
    environmentsUpdated: list[str] = []
    incidentsCreated: list[str] = []
    incidentsResolved: list[str] = []
    actions: list[str] = []
    simulationNote: str = ""


@router.post("/alert", response_model=SimulateAlertResponse)
async def simulate_alert(
    body: SimulateAlertRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Simulate a monitoring alert for testing purposes.

    Generates a synthetic monitoring run with one test case for the specified
    environment and component, then processes it through the full pipeline.

    The resulting incident (if alert rules trigger one) will have
    source="monitoring_automation" like real alerts. Check the Incidents tab
    to see the result.
    """
    now = _now_iso()
    run_id = f"sim-{uuid.uuid4().hex[:8]}"
    check_name = body.checkName or f"SIM-{body.componentId.upper()}-001"
    subject = body.subject or f"Simulated {body.status} for {body.componentId}"
    details = body.details or f"Simulation by {principal.display_name or principal.subject}"

    batch = {
        "runs": [{
            "runId": run_id,
            "environmentId": body.environmentId,
            "region": "us-east-1",
            "testDateTime": now,
            "overallResult": body.status,
            "durationSeconds": 0.1,
            "suite": "SIMULATION",
            "testName": "Admin Alert Simulation",
            "agentId": None,
            "agentAliasId": None,
            "results": [{
                "testCaseId": check_name,
                "testSubject": subject,
                "componentId": body.componentId,
                "rawStatus": body.status,
                "mappedStatus": "operational" if body.status == "PASSED" else "major_outage",
                "responseTimeMs": 1.0,
                "endpoint": None,
                "details": details,
            }],
            "technicalRootCauseAnalysis": [] if body.status == "PASSED" else [{
                "testCaseId": check_name,
                "rootCause": f"Simulated failure: {details}",
                "technicalDetails": None,
                "impact": None,
            }],
        }]
    }

    result = await asyncio.to_thread(process_batch, batch)

    note = ""
    if body.status == "FAILED" and not result.get("incidentsCreated"):
        note = (
            "No incident was created. This may mean no alert rule exists for "
            f"environment '{body.environmentId}' / component '{body.componentId}', "
            "or the rule is disabled, or an active incident already exists."
        )
    elif body.status == "PASSED" and not result.get("incidentsResolved"):
        note = (
            "No incident was resolved. This may mean there was no active "
            "auto-incident to resolve for this environment/component."
        )

    return SimulateAlertResponse(
        processed=result.get("processed", 0),
        environmentsUpdated=result.get("environmentsUpdated", []),
        incidentsCreated=result.get("incidentsCreated", []),
        incidentsResolved=result.get("incidentsResolved", []),
        actions=result.get("actions", []),
        simulationNote=note,
    )


class SimulateComponentStatus(BaseModel):
    componentId: str
    status: str = "FAILED"  # PASSED or FAILED


class SimulateBatchRequest(BaseModel):
    """Simulate multiple alerts at once (e.g., all components failing)."""
    environmentId: str
    components: list[SimulateComponentStatus]


@router.post("/batch", response_model=SimulateAlertResponse)
async def simulate_batch(
    body: SimulateBatchRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Simulate multiple component status changes in one batch.

    Useful for testing scenarios like "all Canvas checks fail" or
    "everything recovers to PASSED".
    """
    now = _now_iso()
    run_id = f"sim-batch-{uuid.uuid4().hex[:8]}"
    details = f"Batch simulation by {principal.display_name or principal.subject}"

    results = []
    rca = []
    for comp in body.components:
        check_name = f"SIM-{comp.componentId.upper()}-001"
        results.append({
            "testCaseId": check_name,
            "testSubject": f"Simulated {comp.status} for {comp.componentId}",
            "componentId": comp.componentId,
            "rawStatus": comp.status,
            "mappedStatus": "operational" if comp.status == "PASSED" else "major_outage",
            "responseTimeMs": 1.0,
            "endpoint": None,
            "details": details,
        })
        if comp.status != "PASSED":
            rca.append({
                "testCaseId": check_name,
                "rootCause": f"Simulated failure for {comp.componentId}",
                "technicalDetails": None,
                "impact": None,
            })

    overall = "PASSED" if all(c.status == "PASSED" for c in body.components) else "FAILED"

    batch = {
        "runs": [{
            "runId": run_id,
            "environmentId": body.environmentId,
            "region": "us-east-1",
            "testDateTime": now,
            "overallResult": overall,
            "durationSeconds": 0.1,
            "suite": "SIMULATION",
            "testName": "Admin Batch Simulation",
            "agentId": None,
            "agentAliasId": None,
            "results": results,
            "technicalRootCauseAnalysis": rca,
        }]
    }

    result = await asyncio.to_thread(process_batch, batch)

    return SimulateAlertResponse(
        processed=result.get("processed", 0),
        environmentsUpdated=result.get("environmentsUpdated", []),
        incidentsCreated=result.get("incidentsCreated", []),
        incidentsResolved=result.get("incidentsResolved", []),
        actions=result.get("actions", []),
        simulationNote=f"Batch: {len(body.components)} components, overall={overall}",
    )
