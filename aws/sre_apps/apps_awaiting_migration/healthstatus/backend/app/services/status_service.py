"""
Status derivation service.

Derives component, environment, and platform health from stored data.
"""

from __future__ import annotations

import time

from ..models.enums import HealthStatus
from .json_store import read_json, read_json_async

# --- Summary cache ---
_summary_cache: dict | None = None
_summary_cache_time: float = 0.0
_SUMMARY_CACHE_TTL: float = 5.0  # seconds


def invalidate_summary_cache() -> None:
    """Call after any write that affects summary data."""
    global _summary_cache, _summary_cache_time
    _summary_cache = None
    _summary_cache_time = 0.0

# Severity order: higher index = more severe
_SEVERITY_ORDER = [
    HealthStatus.operational,
    HealthStatus.unknown,
    HealthStatus.maintenance,
    HealthStatus.degraded,
    HealthStatus.partial_outage,
    HealthStatus.major_outage,
]


def _worst_status(statuses: list[HealthStatus]) -> HealthStatus:
    """Return the most severe status from a list."""
    if not statuses:
        return HealthStatus.unknown
    worst_idx = -1
    for s in statuses:
        try:
            idx = _SEVERITY_ORDER.index(s)
        except ValueError:
            idx = 1  # treat unknown values as unknown
        if idx > worst_idx:
            worst_idx = idx
    return _SEVERITY_ORDER[worst_idx] if worst_idx >= 0 else HealthStatus.unknown


def derive_component_status(
    environment_id: str, component_id: str, health_checks: list[dict]
) -> HealthStatus:
    """Derive a component's status from its latest checks for an environment."""
    checks = [
        c for c in health_checks
        if c.get("environmentId") == environment_id
        and c.get("componentId") == component_id
    ]
    if not checks:
        return HealthStatus.unknown

    statuses: list[HealthStatus] = []
    for c in checks:
        raw = c.get("status")
        if not raw:
            continue
        try:
            statuses.append(HealthStatus(raw))
        except ValueError:
            statuses.append(HealthStatus.unknown)

    return _worst_status(statuses)


def derive_environment_status(
    environment_id: str,
    env_components: list[dict],
    health_checks: list[dict],
) -> HealthStatus:
    """Derive an environment's status from its enabled components that have checks."""
    enabled = [
        ec for ec in env_components
        if ec.get("environmentId") == environment_id and ec.get("enabled", True)
    ]
    if not enabled:
        return HealthStatus.unknown

    # Only consider components that actually have check data
    component_statuses = []
    for ec in enabled:
        comp_checks = [
            c for c in health_checks
            if c.get("environmentId") == environment_id
            and c.get("componentId") == ec["componentId"]
        ]
        if comp_checks:
            statuses: list[HealthStatus] = []
            for c in comp_checks:
                raw = c.get("status")
                if not raw:
                    continue
                try:
                    statuses.append(HealthStatus(raw))
                except ValueError:
                    statuses.append(HealthStatus.unknown)

            comp_status = _worst_status(statuses)
            component_statuses.append(comp_status)

    if not component_statuses:
        return HealthStatus.unknown

    return _worst_status(component_statuses)


def get_effective_status(env_health: dict) -> HealthStatus:
    """Get effective environment status respecting manual override."""
    raw = env_health.get("manualStatus") if env_health.get("manualOverrideActive") else None
    raw = raw or env_health.get("derivedStatus", "unknown")
    try:
        return HealthStatus(raw)
    except ValueError:
        return HealthStatus.unknown


def derive_platform_status(env_health_records: list[dict]) -> HealthStatus:
    """Derive overall platform status from all environment effective statuses."""
    statuses = [
        get_effective_status(eh) for eh in env_health_records
    ]
    return _worst_status(statuses)


async def get_summary_data() -> dict:
    """Build the full summary dashboard payload (cached for performance)."""
    global _summary_cache, _summary_cache_time

    now = time.monotonic()
    if _summary_cache is not None and (now - _summary_cache_time) < _SUMMARY_CACHE_TTL:
        return _summary_cache

    from datetime import datetime, timezone

    environments = await read_json_async("environments.json")
    env_health = await read_json_async("environment_health.json")
    components = await read_json_async("components.json")
    env_components = await read_json_async("environment_components.json")
    health_checks = await read_json_async("health_checks.json")
    incidents = await read_json_async("incidents.json")
    maintenance = await read_json_async("maintenance.json")

    # Update derived statuses in env_health based on current checks
    for eh in env_health:
        derived = derive_environment_status(
            eh["environmentId"], env_components, health_checks
        )
        # Only update derived status if there is actual check data;
        # otherwise preserve the stored status (e.g., manually set to operational)
        if derived != HealthStatus.unknown:
            eh["derivedStatus"] = derived.value
        # Effective status: manual override wins, then derived, then stored
        if eh.get("manualOverrideActive") and eh.get("manualStatus"):
            eh["effectiveStatus"] = eh["manualStatus"]
        elif derived != HealthStatus.unknown:
            eh["effectiveStatus"] = derived.value
        # else: keep whatever effectiveStatus was stored

    # Platform overall status
    overall = derive_platform_status(env_health)

    # Active incidents (not resolved/cancelled)
    active_incidents = [
        i for i in incidents
        if i.get("status") not in ("resolved", "cancelled")
    ]

    # Global incidents
    global_incidents = [
        i for i in active_incidents
        if i.get("scopeType") == "global"
    ]

    # Recent resolved incidents (last 10)
    recent_incidents = sorted(
        [i for i in incidents if i.get("status") in ("resolved", "cancelled")],
        key=lambda x: x.get("resolvedAt") or x.get("updatedAt", ""),
        reverse=True,
    )[:10]

    # Upcoming/active maintenance
    upcoming_maintenance = [
        m for m in maintenance
        if m.get("status") in ("scheduled", "in_progress")
    ]

    # Tiers
    tiers = []
    tier_names = ["Production", "Staging", "Development", "Sandbox"]
    for t in tier_names:
        tier_envs = [e["id"] for e in environments if e.get("tier") == t]
        tiers.append({
            "name": t,
            "environmentIds": tier_envs,
            "collapsedByDefault": t == "Sandbox",
        })

    # Strip identity registration from environments
    safe_environments = []
    for e in environments:
        env_copy = {k: v for k, v in e.items() if k != "identityRegistration"}
        safe_environments.append(env_copy)

    # Component health rollup per env/component
    component_health = []
    for ec in env_components:
        if not ec.get("enabled", True):
            continue
        status = derive_component_status(
            ec["environmentId"], ec["componentId"], health_checks
        )
        component_health.append({
            "environmentId": ec["environmentId"],
            "componentId": ec["componentId"],
            "status": status.value,
        })

    result = {
        "overallStatus": overall.value,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "tiers": tiers,
        "environments": safe_environments,
        "environmentHealth": env_health,
        "components": components,
        "componentHealth": component_health,
        "activeIncidents": active_incidents,
        "globalIncidents": global_incidents,
        "recentIncidents": recent_incidents,
        "upcomingMaintenance": upcoming_maintenance,
    }

    _summary_cache = result
    _summary_cache_time = time.monotonic()

    return result
