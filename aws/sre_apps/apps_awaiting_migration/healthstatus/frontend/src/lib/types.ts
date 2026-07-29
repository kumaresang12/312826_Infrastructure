/**
 * Frontend type definitions aligned to backend data contracts.
 */

export type HealthStatus =
  | "operational"
  | "degraded"
  | "partial_outage"
  | "major_outage"
  | "maintenance"
  | "unknown";

export type LifecycleStatus =
  | "in_use"
  | "available"
  | "in_setup"
  | "planned"
  | "decommissioned"
  | "needs_review";

export type IncidentStatus =
  | "investigating"
  | "identified"
  | "monitoring"
  | "resolved"
  | "cancelled";

export type MaintenanceStatus =
  | "scheduled"
  | "in_progress"
  | "completed"
  | "cancelled"
  | "rescheduled";

export type Severity = "informational" | "minor" | "major" | "critical";

export interface Environment {
  id: string;
  displayName: string;
  tier: string;
  purpose: string;
  usageDescription?: string;
  baseUrl: string | null;
  lifecycleStatus: LifecycleStatus;
  region: string;
  visibility: string;
  identityStatus: string;
  collapsedByDefault: boolean;
  displayOrder: number;
}

export interface EnvironmentHealth {
  environmentId: string;
  effectiveStatus: HealthStatus;
  derivedStatus: HealthStatus;
  manualStatus: HealthStatus | null;
  manualOverrideActive: boolean;
  statusMode: string;
  message: string | null;
  rationale: string | null;
  updatedAt: string;
}

export interface Component {
  id: string;
  displayName: string;
  description: string;
  category: string;
  defaultEnabled: boolean;
  displayOrder: number;
}

export interface ComponentHealth {
  environmentId: string;
  componentId: string;
  status: HealthStatus;
}

export interface Tier {
  name: string;
  environmentIds: string[];
  collapsedByDefault: boolean;
}

export interface IncidentUpdate {
  id: string;
  status: string;
  message: string;
  createdAt: string;
}

export interface Incident {
  id: string;
  title: string;
  summary: string;
  severity: Severity;
  status: IncidentStatus;
  scopeType: string;
  environmentIds: string[];
  componentIds: string[];
  startedAt: string;
  resolvedAt: string | null;
  updatedAt: string;
  source: string;
  updates?: IncidentUpdate[];
  rootCause?: string | null;
  internalNotes?: string | null;
  customerImpact?: string | null;
}

export interface MaintenanceWindow {
  id: string;
  title: string;
  description: string;
  status: MaintenanceStatus;
  environmentIds: string[];
  componentIds: string[];
  startTime: string;
  endTime: string;
}

export interface AuditEntry {
  id: string;
  actor: string;
  actorRole: string;
  action: string;
  targetType: string | null;
  targetId: string | null;
  createdAt: string;
}

export interface SummaryResponse {
  overallStatus: HealthStatus;
  generatedAt: string;
  tiers: Tier[];
  environments: Environment[];
  environmentHealth: EnvironmentHealth[];
  components: Component[];
  componentHealth: ComponentHealth[];
  activeIncidents: Incident[];
  globalIncidents: Incident[];
  recentIncidents: Incident[];
  upcomingMaintenance: MaintenanceWindow[];
}

export interface MeResponse {
  subject: string;
  role: string;
  auth_source: string;
  email?: string;
  display_name?: string;
  oidc_roles?: string[];
}

export interface ViewerSubscription {
  id: string;
  subscriber: string;
  topics: string[];
  environmentIds: string[];
  severityThreshold: string;
  createdAt: string;
  updatedAt: string;
}

export interface InboxMessage {
  id: string;
  recipient: string;
  topic: string;
  title: string;
  body: string;
  severity?: string;
  environmentIds?: string[];
  relatedId?: string;
  read: boolean;
  readAt?: string;
  createdAt: string;
}
