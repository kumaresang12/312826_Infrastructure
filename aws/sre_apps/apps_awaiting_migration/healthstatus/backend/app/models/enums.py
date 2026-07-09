"""Shared enum definitions for the status platform."""

from enum import Enum


class HealthStatus(str, Enum):
    operational = "operational"
    degraded = "degraded"
    partial_outage = "partial_outage"
    major_outage = "major_outage"
    maintenance = "maintenance"
    unknown = "unknown"


class LifecycleStatus(str, Enum):
    in_use = "in_use"
    available = "available"
    in_setup = "in_setup"
    planned = "planned"
    decommissioned = "decommissioned"
    needs_review = "needs_review"


class IncidentStatus(str, Enum):
    investigating = "investigating"
    identified = "identified"
    monitoring = "monitoring"
    resolved = "resolved"
    cancelled = "cancelled"


class MaintenanceStatus(str, Enum):
    scheduled = "scheduled"
    in_progress = "in_progress"
    completed = "completed"
    cancelled = "cancelled"
    rescheduled = "rescheduled"


class Severity(str, Enum):
    informational = "informational"
    minor = "minor"
    major = "major"
    critical = "critical"


class Visibility(str, Enum):
    internal = "internal"
    external_candidate = "external_candidate"
    external = "external"
    admin_only = "admin_only"


class ScopeType(str, Enum):
    environment = "environment"
    environment_component = "environment_component"
    tier = "tier"
    global_scope = "global"
