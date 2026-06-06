"""Response models for the display API — defines the contract for frontend consumers."""

from __future__ import annotations

from typing import Optional

from pydantic import BaseModel, ConfigDict

from .enums import HealthStatus, IncidentStatus, MaintenanceStatus, Severity


class IncidentUpdateResponse(BaseModel):
    id: str
    status: str
    message: str = ""
    createdAt: str = ""


class IncidentResponse(BaseModel):
    id: str
    title: str
    summary: str = ""
    severity: Severity
    status: IncidentStatus
    scopeType: str
    environmentIds: list[str] = []
    componentIds: list[str] = []
    startedAt: str
    resolvedAt: Optional[str] = None
    updatedAt: str
    source: str = "manual"
    updates: list[IncidentUpdateResponse] = []
    rootCause: Optional[str] = None
    internalNotes: Optional[str] = None
    customerImpact: Optional[str] = None

    model_config = ConfigDict(from_attributes=True)


class MaintenanceResponse(BaseModel):
    id: str
    title: str
    description: str = ""
    status: MaintenanceStatus
    environmentIds: list[str] = []
    componentIds: list[str] = []
    startTime: str
    endTime: str


class TierResponse(BaseModel):
    name: str
    environmentIds: list[str] = []
    collapsedByDefault: bool = False


class EnvironmentResponse(BaseModel):
    id: str
    displayName: str
    tier: str
    purpose: str = ""
    usageDescription: Optional[str] = None
    baseUrl: Optional[str] = None
    lifecycleStatus: str
    region: str = ""
    visibility: str = ""
    identityStatus: str = ""
    collapsedByDefault: bool = False
    displayOrder: int = 0


class EnvironmentHealthResponse(BaseModel):
    environmentId: str
    effectiveStatus: str
    derivedStatus: str = "unknown"
    manualStatus: Optional[str] = None
    manualOverrideActive: bool = False
    statusMode: str = "derived"
    message: Optional[str] = None
    rationale: Optional[str] = None
    updatedAt: Optional[str] = None
    updatedBy: Optional[str] = None


class ComponentResponse(BaseModel):
    id: str
    displayName: str
    description: str = ""
    category: str = ""
    defaultEnabled: bool = True
    displayOrder: int = 0


class ComponentHealthResponse(BaseModel):
    environmentId: str
    componentId: str
    status: HealthStatus


class SummaryResponse(BaseModel):
    """The full dashboard summary payload contract."""
    overallStatus: HealthStatus
    generatedAt: str
    tiers: list[TierResponse]
    environments: list[EnvironmentResponse]
    environmentHealth: list[EnvironmentHealthResponse]
    components: list[ComponentResponse]
    componentHealth: list[ComponentHealthResponse]
    activeIncidents: list[IncidentResponse]
    globalIncidents: list[IncidentResponse]
    recentIncidents: list[IncidentResponse]
    upcomingMaintenance: list[MaintenanceResponse]
