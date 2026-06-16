"""
Admin chat endpoint — natural language interface to the platform admin actions.

The user types a message in plain English. The backend sends it to Claude
(Haiku for the POC, Sonnet available as an upgrade) with a structured system
prompt defining 5 intents. Claude returns a JSON action. The backend validates
it and executes the corresponding admin service call.

The LLM never directly writes anything — it only produces a structured intent
that the backend validates and executes. This is the key safety property.

Supported intents:
  create_incident      — open a new incident
  update_incident      — update status / add a timeline update to existing incident
  create_maintenance   — schedule a maintenance window
  update_maintenance   — update or complete a maintenance window
  general_question     — question about current status (read-only, no side effects)
"""

from __future__ import annotations

import json
import logging
import re
import uuid
from datetime import datetime, timezone
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel

from ..auth import require_admin_session
from ..config import settings
from ..models.auth import AuthPrincipal
from ..services import json_store, llm_service
from ..services.event_dispatcher import dispatch_event_async

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/admin/chat", tags=["chat"])

_read = json_store.read_json_async
_write = json_store.write_json_async


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _new_id(prefix: str) -> str:
    return f"{prefix}-{uuid.uuid4().hex[:12]}"


# ---------------------------------------------------------------------------
# System prompt — defines intents, field constraints, and output format
# ---------------------------------------------------------------------------

_SYSTEM_PROMPT = """You are an assistant for SRE admins managing the reinvention.ai Platform Status dashboard.

Your job is to understand admin requests in natural language and convert them into structured JSON actions.

You MUST respond with ONLY a valid JSON object — no explanation text before or after it.

## Supported intents

### create_incident
Create a new platform incident.
Required fields: title (string), severity (one of: informational, minor, major, critical)
Optional fields: summary (string), environmentIds (list of env IDs), componentIds (list of component IDs), status (one of: investigating, identified, monitoring — default: investigating)

### update_incident
Update an existing incident or add a timeline update.
Required fields: incidentId OR incidentTitle (use title to search if ID not given), updateMessage (string describing what changed)
Optional fields: newStatus (one of: investigating, identified, monitoring, resolved, cancelled), severity

### create_maintenance
Schedule a planned maintenance window.
Required fields: title (string), startTime (ISO datetime), endTime (ISO datetime)
Optional fields: description (string), environmentIds (list), componentIds (list), impact (one of: informational, minor, major, critical — default: minor)

### update_maintenance
Update or complete a maintenance window.
Required fields: maintenanceId OR maintenanceTitle (use title to search), newStatus (one of: scheduled, in_progress, completed, cancelled, rescheduled)
Optional fields: description, startTime, endTime

### general_question
The user is asking a question about current status, not requesting an action.
Required fields: answer (string — answer based on context provided)

## Output format

Always respond with EXACTLY this JSON structure:
{
  "intent": "<one of the 5 intents above>",
  "params": { ... intent-specific fields ... },
  "confidence": "high" | "medium" | "low",
  "clarification_needed": null | "string explaining what info is missing"
}

## Rules

- If the user's request is unclear or missing required information, use clarification_needed to ask for it and set confidence to "low"
- Environment IDs use lowercase with numbers, e.g.: dev01, demo01, demo02, uat01, perf01, sec01, test01, devops18
- For time expressions like "tonight at 10pm UTC" or "next Monday 2am", convert to ISO format YYYY-MM-DDTHH:MM:SSZ based on today being {today}
- Do not invent incident IDs — use incidentTitle to search if you don't know the ID
- Keep all field names in camelCase
- NEVER output anything except the JSON object"""


# ---------------------------------------------------------------------------
# Context builder — gives the LLM awareness of current state
# ---------------------------------------------------------------------------

async def _build_context_summary() -> str:
    """Build a brief text summary of current platform state for the LLM."""
    try:
        environments = await _read("environments.json")
        incidents = await _read("incidents.json")
        maintenance = await _read("maintenance.json")

        env_ids = [e["id"] for e in environments if e.get("lifecycleStatus") not in ("planned", "decommissioned")]
        active_incidents = [
            i for i in incidents
            if i.get("status") not in ("resolved", "cancelled")
        ]
        upcoming_maintenance = [
            m for m in maintenance
            if m.get("status") in ("scheduled", "in_progress")
        ]

        lines = [
            f"Active environments ({len(env_ids)}): {', '.join(env_ids[:15])}{'...' if len(env_ids) > 15 else ''}",
        ]

        if active_incidents:
            lines.append(f"Active incidents ({len(active_incidents)}):")
            for inc in active_incidents[:5]:
                lines.append(f"  - [{inc['id']}] {inc['title']} ({inc['severity']}, {inc['status']})")

        if upcoming_maintenance:
            lines.append(f"Upcoming/active maintenance ({len(upcoming_maintenance)}):")
            for m in upcoming_maintenance[:3]:
                lines.append(f"  - [{m['id']}] {m['title']} ({m['status']})")

        return "\n".join(lines)
    except Exception:
        return "Context unavailable"


# ---------------------------------------------------------------------------
# Intent executors
# ---------------------------------------------------------------------------

async def _execute_create_incident(params: dict, principal: AuthPrincipal) -> dict:
    incidents = await _read("incidents.json")
    now = _now_iso()
    inc_id = _new_id("inc")

    incident = {
        "id": inc_id,
        "title": params.get("title", "Untitled incident"),
        "summary": params.get("summary", ""),
        "severity": params.get("severity", "minor"),
        "status": params.get("status", "investigating"),
        "scopeType": "environment_component" if params.get("componentIds") else "environment",
        "environmentIds": params.get("environmentIds", []),
        "tierIds": [],
        "componentIds": params.get("componentIds", []),
        "affectedDescription": None,
        "startedAt": now,
        "resolvedAt": None,
        "createdAt": now,
        "updatedAt": now,
        "visibility": "internal",
        "source": "admin_chat",
        "customerImpact": None,
        "rootCause": None,
        "internalNotes": f"Created via admin chat by {principal.display_name or principal.subject}",
        "updates": [],
    }
    incidents.append(incident)
    await _write("incidents.json", incidents)

    await _append_audit("incident_created", "incident", inc_id, principal)
    await dispatch_event_async(
        topic="incidents",
        event_type="incident_created",
        title=f"New incident: {incident['title']}",
        summary=f"{incident['severity'].upper()} — {incident['title']}",
        severity=incident["severity"],
        environment_ids=incident["environmentIds"],
        context={"incidentId": inc_id},
    )

    return {
        "action": "create_incident",
        "incidentId": inc_id,
        "message": f"Incident created: **{incident['title']}** (ID: `{inc_id}`, severity: {incident['severity']})",
    }


async def _execute_update_incident(params: dict, principal: AuthPrincipal) -> dict:
    incidents = await _read("incidents.json")

    # Find by ID or title
    incident_id = params.get("incidentId")
    incident_title = params.get("incidentTitle", "")

    incident = None
    if incident_id:
        incident = next((i for i in incidents if i["id"] == incident_id), None)
    if not incident and incident_title:
        # Fuzzy search by title (case-insensitive substring)
        title_lower = incident_title.lower()
        candidates = [
            i for i in incidents
            if title_lower in i["title"].lower()
            and i.get("status") not in ("resolved", "cancelled")
        ]
        if len(candidates) == 1:
            incident = candidates[0]
        elif len(candidates) > 1:
            titles = [f"[{c['id']}] {c['title']}" for c in candidates[:3]]
            return {
                "action": "clarification_needed",
                "message": f"Found {len(candidates)} matching incidents. Please specify which one:\n" + "\n".join(titles),
            }

    if not incident:
        return {
            "action": "not_found",
            "message": f"No active incident found matching '{incident_title or incident_id}'. Check the Incidents tab for the exact ID.",
        }

    now = _now_iso()
    update_message = params.get("updateMessage", "")
    new_status = params.get("newStatus")

    # Add timeline update if message provided
    if update_message:
        update = {
            "id": _new_id("upd"),
            "status": new_status or incident["status"],
            "message": update_message,
            "createdAt": now,
        }
        incident["updates"].append(update)

    if new_status:
        incident["status"] = new_status
        if new_status == "resolved" and not incident.get("resolvedAt"):
            incident["resolvedAt"] = now
    if params.get("severity"):
        incident["severity"] = params["severity"]

    incident["updatedAt"] = now
    await _write("incidents.json", incidents)
    await _append_audit("incident_updated", "incident", incident["id"], principal)

    event_type = "incident_resolved" if new_status == "resolved" else "incident_updated"
    await dispatch_event_async(
        topic="incidents",
        event_type=event_type,
        title=f"Incident {new_status or 'updated'}: {incident['title']}",
        summary=update_message or f"Status updated to {new_status}",
        severity=incident["severity"],
        environment_ids=incident.get("environmentIds", []),
        context={"incidentId": incident["id"]},
    )

    status_part = f", status → **{new_status}**" if new_status else ""
    return {
        "action": "update_incident",
        "incidentId": incident["id"],
        "message": f"Updated incident **{incident['title']}**{status_part}",
    }


async def _execute_create_maintenance(params: dict, principal: AuthPrincipal) -> dict:
    maintenance = await _read("maintenance.json")
    now = _now_iso()
    mnt_id = _new_id("mnt")

    record = {
        "id": mnt_id,
        "title": params.get("title", "Maintenance Window"),
        "description": params.get("description", ""),
        "status": "scheduled",
        "transitionMode": "manual",
        "impact": params.get("impact", "minor"),
        "scopeType": "environment_component" if params.get("componentIds") else "environment",
        "environmentIds": params.get("environmentIds", []),
        "tierIds": [],
        "componentIds": params.get("componentIds", []),
        "startTime": params.get("startTime", now),
        "endTime": params.get("endTime", now),
        "timezone": "UTC",
        "userActionRequired": False,
        "visibility": "internal",
        "internalNotes": f"Created via admin chat by {principal.display_name or principal.subject}",
        "updates": [],
    }
    maintenance.append(record)
    await _write("maintenance.json", maintenance)
    await _append_audit("maintenance_created", "maintenance", mnt_id, principal)

    await dispatch_event_async(
        topic="maintenance",
        event_type="maintenance_scheduled",
        title=f"Maintenance scheduled: {record['title']}",
        summary=f"{record['startTime']} — {record['endTime']}",
        severity="minor",
        environment_ids=record["environmentIds"],
        context={"maintenanceId": mnt_id},
    )

    return {
        "action": "create_maintenance",
        "maintenanceId": mnt_id,
        "message": f"Maintenance window scheduled: **{record['title']}** (ID: `{mnt_id}`, {record['startTime']} → {record['endTime']})",
    }


async def _execute_update_maintenance(params: dict, principal: AuthPrincipal) -> dict:
    maintenance = await _read("maintenance.json")

    mnt_id = params.get("maintenanceId")
    mnt_title = params.get("maintenanceTitle", "")

    record = None
    if mnt_id:
        record = next((m for m in maintenance if m["id"] == mnt_id), None)
    if not record and mnt_title:
        title_lower = mnt_title.lower()
        candidates = [
            m for m in maintenance
            if title_lower in m["title"].lower()
            and m.get("status") not in ("completed", "cancelled")
        ]
        if len(candidates) == 1:
            record = candidates[0]
        elif len(candidates) > 1:
            titles = [f"[{m['id']}] {m['title']}" for m in candidates[:3]]
            return {
                "action": "clarification_needed",
                "message": f"Found multiple matching maintenance windows:\n" + "\n".join(titles),
            }

    if not record:
        return {
            "action": "not_found",
            "message": f"No active maintenance window found matching '{mnt_title or mnt_id}'.",
        }

    new_status = params.get("newStatus")
    if new_status:
        record["status"] = new_status
    for field in ("description", "startTime", "endTime"):
        if params.get(field):
            record[field] = params[field]
    record["updatedAt"] = _now_iso()

    await _write("maintenance.json", maintenance)
    await _append_audit("maintenance_updated", "maintenance", record["id"], principal)

    return {
        "action": "update_maintenance",
        "maintenanceId": record["id"],
        "message": f"Maintenance window **{record['title']}** updated" + (f" → **{new_status}**" if new_status else ""),
    }


async def _execute_general_question(params: dict) -> dict:
    return {
        "action": "general_question",
        "message": params.get("answer", "I don't have enough information to answer that."),
    }


async def _append_audit(action: str, target_type: str, target_id: str, principal: AuthPrincipal):
    audit_log = await _read("audit_log.json")
    audit_log.append({
        "id": _new_id("audit"),
        "actor": principal.subject,
        "actorRole": principal.role,
        "action": action,
        "targetType": target_type,
        "targetId": target_id,
        "createdAt": _now_iso(),
        "details": {"source": "admin_chat"},
    })
    await _write("audit_log.json", audit_log)


# ---------------------------------------------------------------------------
# Chat endpoint
# ---------------------------------------------------------------------------

class ChatMessage(BaseModel):
    role: str  # "user" or "assistant"
    content: str


class ChatRequest(BaseModel):
    message: str
    history: list[ChatMessage] = []   # conversation turns for context
    model: str = "haiku"              # "haiku" or "sonnet"
    dry_run: bool = False             # if True, return parsed intent without executing


class ChatResponse(BaseModel):
    reply: str                        # human-readable response to show the user
    intent: Optional[str] = None      # what the LLM classified the request as
    action_taken: Optional[str] = None  # what was actually executed
    result: Optional[dict] = None     # action result (e.g., incidentId)
    confidence: Optional[str] = None
    clarification_needed: Optional[str] = None
    model_used: str = "haiku"
    dry_run: bool = False


@router.post("", response_model=ChatResponse)
async def chat(
    body: ChatRequest,
    principal: AuthPrincipal = Depends(require_admin_session),
):
    """Natural language admin interface.

    Send a message like "Canvas is down in dev01, create a major incident"
    and the assistant will parse the intent, confirm what it's about to do,
    and execute the corresponding admin action.

    Set dry_run=True to see what the LLM would do without actually executing.
    Set model="sonnet" for more complex or ambiguous requests.
    """
    if not settings.chat_enabled:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Chat feature is disabled (CHAT_ENABLED=false)",
        )

    # Build context for the LLM
    context_summary = await _build_context_summary()
    today = datetime.now(timezone.utc).strftime("%Y-%m-%d")

    system_prompt = _SYSTEM_PROMPT.replace("{today}", today)
    system_prompt += f"\n\n## Current platform state\n{context_summary}"

    # Build message history (last 6 turns for context, to stay within token budget)
    # Only "user" and "assistant" roles are valid for Anthropic Messages API
    messages = []
    for turn in body.history[-6:]:
        if turn.role in ("user", "assistant"):
            messages.append({"role": turn.role, "content": turn.content})
    messages.append({"role": "user", "content": body.message})

    # Call the LLM
    try:
        raw_response = await llm_service.invoke_async(
            system_prompt=system_prompt,
            messages=messages,
            model_key=body.model,
        )
    except ValueError as e:
        raise HTTPException(status_code=status.HTTP_502_BAD_GATEWAY, detail=str(e))

    # Parse the LLM's JSON response
    try:
        # Strip any accidental markdown code fences
        clean = re.sub(r"```(?:json)?|```", "", raw_response).strip()
        parsed = json.loads(clean)
    except (json.JSONDecodeError, ValueError) as e:
        logger.warning("LLM returned non-JSON: %s", raw_response[:200])
        return ChatResponse(
            reply="I had trouble understanding that. Could you rephrase your request?",
            intent="parse_error",
            model_used=body.model,
        )

    intent = parsed.get("intent", "general_question")
    params = parsed.get("params", {})
    confidence = parsed.get("confidence", "medium")
    clarification = parsed.get("clarification_needed")

    # If clarification needed, return without executing
    if clarification:
        return ChatResponse(
            reply=clarification,
            intent=intent,
            confidence=confidence,
            clarification_needed=clarification,
            model_used=body.model,
            dry_run=body.dry_run,
        )

    # Dry run: show what would happen without executing
    if body.dry_run:
        return ChatResponse(
            reply=f"**Dry run** — would execute intent `{intent}` with params: `{json.dumps(params, indent=2)}`",
            intent=intent,
            confidence=confidence,
            model_used=body.model,
            dry_run=True,
        )

    # Execute the intent
    try:
        if intent == "create_incident":
            result = await _execute_create_incident(params, principal)
        elif intent == "update_incident":
            result = await _execute_update_incident(params, principal)
        elif intent == "create_maintenance":
            result = await _execute_create_maintenance(params, principal)
        elif intent == "update_maintenance":
            result = await _execute_update_maintenance(params, principal)
        elif intent == "general_question":
            result = await _execute_general_question(params)
        else:
            result = {
                "action": "unknown_intent",
                "message": f"I recognised intent `{intent}` but don't know how to execute it yet.",
            }
    except Exception as e:
        logger.exception("Intent execution error: %s", e)
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail=str(e))

    return ChatResponse(
        reply=result.get("message", "Done."),
        intent=intent,
        action_taken=result.get("action"),
        result={k: v for k, v in result.items() if k != "message"},
        confidence=confidence,
        model_used=body.model,
        dry_run=False,
    )


@router.get("/models")
async def list_models(
    _principal: AuthPrincipal = Depends(require_admin_session),
):
    """List available LLM models and which is currently configured."""
    return {
        "current": settings.chat_model_key,
        "available": {
            key: {
                "display": cfg["display"],
                "id": cfg["id"],
            }
            for key, cfg in llm_service.MODELS.items()
        },
    }
