import { useEffect, useState, useCallback, useMemo } from "react";
import api from "../lib/api";
import type { SummaryResponse, Environment, Incident, MaintenanceWindow, EnvironmentHealth, HealthStatus } from "../lib/types";
import { useFilterStore, getVisibleEnvironmentIds } from "../lib/filters";
import TierStatusBar from "../components/status/TierStatusBar";
import FilterBar from "../components/status/FilterBar";
import GlobalIncidentBanner from "../components/status/GlobalIncidentBanner";
import CollapsibleSection from "../components/status/CollapsibleSection";
import TierSection from "../components/status/TierSection";
import PlatformIncidents from "../components/status/PlatformIncidents";
import MaintenanceSection from "../components/status/MaintenanceSection";
import EnvironmentDrawer from "../components/status/EnvironmentDrawer";

// --- Summary helpers ---

function incidentSummaryText(incidents: Incident[]): string {
  if (incidents.length === 0) return "None";

  // Group by severity with affected environments
  const groups: Record<string, { count: number; envs: Set<string> }> = {};
  for (const inc of incidents) {
    if (!groups[inc.severity]) groups[inc.severity] = { count: 0, envs: new Set() };
    groups[inc.severity].count++;
    for (const env of inc.environmentIds) groups[inc.severity].envs.add(env);
  }

  const severityOrder = ["critical", "major", "minor", "informational"];
  const parts: string[] = [];
  for (const sev of severityOrder) {
    const g = groups[sev];
    if (!g) continue;
    const envList = Array.from(g.envs).slice(0, 3).join(", ");
    const suffix = g.envs.size > 3 ? ` +${g.envs.size - 3} more` : "";
    parts.push(`${g.count} ${sev} impacting ${envList}${suffix}`);
  }
  return parts.join(", ");
}

function incidentDotColor(incidents: Incident[]): string {
  if (incidents.length === 0) return "bg-[#10b981]";
  const hasCriticalOrMajor = incidents.some((i) => i.severity === "critical" || i.severity === "major");
  if (hasCriticalOrMajor) return "bg-[#ef4444]";
  return "bg-[#f59e0b]";
}

function maintenanceSummaryText(windows: MaintenanceWindow[]): string {
  if (windows.length === 0) return "None scheduled";
  const inProgress = windows.filter((w) => w.status === "in_progress").length;
  const scheduled = windows.filter((w) => w.status === "scheduled").length;

  const parts: string[] = [];
  if (inProgress > 0) parts.push(`${inProgress} in progress`);
  if (scheduled > 0) parts.push(`${scheduled} scheduled`);

  // Find next upcoming
  const upcoming = windows
    .filter((w) => w.status === "scheduled")
    .sort((a, b) => new Date(a.startTime).getTime() - new Date(b.startTime).getTime());
  if (upcoming.length > 0) {
    const next = upcoming[0];
    const dateStr = new Date(next.startTime).toLocaleDateString("en-US", { month: "short", day: "numeric" });
    parts.push(`next: ${next.title.slice(0, 30)} ${dateStr}`);
  }

  return parts.join(" — ");
}

function maintenanceDotColor(windows: MaintenanceWindow[]): string {
  const hasInProgress = windows.some((w) => w.status === "in_progress");
  if (hasInProgress) return "bg-[#3b82f6]";
  return "bg-gray-400";
}

function envHealthDotColor(healthEntries: EnvironmentHealth[]): string {
  if (healthEntries.length === 0) return "bg-gray-400";

  const severityOrder: HealthStatus[] = [
    "major_outage",
    "partial_outage",
    "degraded",
    "maintenance",
    "unknown",
    "operational",
  ];
  const DOT_COLORS: Record<string, string> = {
    major_outage: "bg-[#ef4444]",
    partial_outage: "bg-[#f97316]",
    degraded: "bg-[#f59e0b]",
    maintenance: "bg-[#3b82f6]",
    unknown: "bg-gray-400",
    operational: "bg-[#10b981]",
  };

  let worstIndex = severityOrder.length - 1;
  for (const h of healthEntries) {
    const idx = severityOrder.indexOf(h.effectiveStatus);
    if (idx >= 0 && idx < worstIndex) worstIndex = idx;
  }
  return DOT_COLORS[severityOrder[worstIndex]] || "bg-gray-400";
}

function envHealthSummaryText(healthEntries: EnvironmentHealth[]): string {
  const issues = healthEntries.filter(
    (h) => h.effectiveStatus !== "operational" && h.effectiveStatus !== "unknown"
  );
  if (issues.length === 0) return "All operational";
  return `${issues.length} environment${issues.length > 1 ? "s" : ""} with issues`;
}

// --- Component ---

export default function SummaryPage() {
  const [data, setData] = useState<SummaryResponse | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [lastUpdated, setLastUpdated] = useState<string>("");
  const [selectedEnv, setSelectedEnv] = useState<Environment | null>(null);

  // Filter state (persisted to localStorage)
  const {
    filter, toggleTier, toggleEnvironment, clearFilter,
    saveView, loadView, deleteView, isFiltered,
  } = useFilterStore();

  const fetchSummary = useCallback(async () => {
    try {
      const res = await api.get<SummaryResponse>("/api/status/summary");
      setData(res);
      setLastUpdated(new Date().toLocaleTimeString());
      setError("");
    } catch (err: unknown) {
      setError(err instanceof Error ? err.message : "Failed to load");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    fetchSummary();
    const interval = setInterval(fetchSummary, 30000);
    return () => clearInterval(interval);
  }, [fetchSummary]);

  // Compute visible environment IDs from filter
  const visibleEnvIds = useMemo(
    () => data ? getVisibleEnvironmentIds(filter, data.tiers, data.environments) : null,
    [filter, data]
  );

  // Filtered data slices
  const filteredIncidents = useMemo(() => {
    if (!data) return [];
    if (!visibleEnvIds) return data.activeIncidents;
    return data.activeIncidents.filter((inc) =>
      inc.environmentIds.length === 0 || inc.environmentIds.some((id) => visibleEnvIds.has(id))
    );
  }, [data, visibleEnvIds]);

  const filteredMaintenance = useMemo(() => {
    if (!data) return [];
    if (!visibleEnvIds) return data.upcomingMaintenance;
    return data.upcomingMaintenance.filter((mw) =>
      mw.environmentIds.length === 0 || mw.environmentIds.some((id) => visibleEnvIds.has(id))
    );
  }, [data, visibleEnvIds]);

  const filteredHealth = useMemo(() => {
    if (!data) return [];
    if (!visibleEnvIds) return data.environmentHealth;
    return data.environmentHealth.filter((h) => visibleEnvIds.has(h.environmentId));
  }, [data, visibleEnvIds]);

  const filteredRecentIncidents = useMemo(() => {
    if (!data) return [];
    if (!visibleEnvIds) return data.recentIncidents;
    return data.recentIncidents.filter((inc) =>
      inc.environmentIds.length === 0 || inc.environmentIds.some((id) => visibleEnvIds.has(id))
    );
  }, [data, visibleEnvIds]);

  const filteredTiers = useMemo(() => {
    if (!data) return [];
    if (!visibleEnvIds) return data.tiers;
    return data.tiers.filter((tier) =>
      tier.environmentIds.some((id) => visibleEnvIds.has(id))
    );
  }, [data, visibleEnvIds]);

  // Summary computations
  const incidentDot = useMemo(() => data ? incidentDotColor(filteredIncidents) : "bg-gray-400", [filteredIncidents, data]);
  const incidentSummary = useMemo(() => data ? incidentSummaryText(filteredIncidents) : "", [filteredIncidents, data]);
  const maintDot = useMemo(() => data ? maintenanceDotColor(filteredMaintenance) : "bg-gray-400", [filteredMaintenance, data]);
  const maintSummary = useMemo(() => data ? maintenanceSummaryText(filteredMaintenance) : "", [filteredMaintenance, data]);
  const healthDot = useMemo(() => data ? envHealthDotColor(filteredHealth) : "bg-gray-400", [filteredHealth, data]);
  const healthSummary = useMemo(() => data ? envHealthSummaryText(filteredHealth) : "", [filteredHealth, data]);

  if (loading) {
    return (
      <div className="flex items-center justify-center py-20">
        <div className="text-gray-400 text-sm">Loading status...</div>
      </div>
    );
  }

  if (error || !data) {
    return (
      <div className="max-w-2xl mx-auto mt-12">
        <div className="bg-red-50 border border-red-200 rounded-lg p-4 text-red-700 text-sm">
          {error || "Unable to load status data"}
        </div>
      </div>
    );
  }

  const selectedHealth = selectedEnv
    ? data.environmentHealth.find((h) => h.environmentId === selectedEnv.id)
    : undefined;

  return (
    <div className="space-y-4">
      {/* Global incident banner */}
      {data.globalIncidents.length > 0 && (
        <GlobalIncidentBanner incidents={data.globalIncidents} />
      )}

      {/* 1. Filter bar */}
      <FilterBar
        tiers={data.tiers}
        environments={data.environments}
        filter={filter}
        isFiltered={isFiltered}
        onToggleTier={toggleTier}
        onToggleEnvironment={toggleEnvironment}
        onClear={clearFilter}
        onSaveView={saveView}
        onLoadView={loadView}
        onDeleteView={deleteView}
      />

      {/* 2. Tier status dashboard — clickable to filter */}
      <div className="flex items-start justify-between gap-4">
        <div className="flex-1">
          <TierStatusBar
            tiers={data.tiers}
            environments={data.environments}
            environmentHealth={data.environmentHealth}
            activeTiers={filter.tiers}
            onTierClick={toggleTier}
          />
        </div>
        <div className="flex items-center gap-3 pt-2 shrink-0">
          <span className="text-xs text-gray-400">
            {lastUpdated}
          </span>
          <button
            onClick={fetchSummary}
            className="text-xs px-3 py-1.5 rounded-md border border-gray-200 text-gray-600 hover:bg-gray-50 transition-colors"
          >
            Refresh
          </button>
        </div>
      </div>

      {/* 3. Platform Incidents */}
      <CollapsibleSection
        title={`Platform Incidents (${filteredIncidents.length + filteredRecentIncidents.length})`}
        summary={filteredIncidents.length > 0 ? incidentSummary : `${filteredRecentIncidents.length} recently resolved`}
        defaultCollapsed={true}
        accentColor={filteredIncidents.length > 0 ? "text-red-600" : undefined}
        dotColor={incidentDot}
      >
        <PlatformIncidents activeIncidents={filteredIncidents} recentIncidents={filteredRecentIncidents} />
      </CollapsibleSection>

      {/* 4. Environment Health */}
      <CollapsibleSection
        title="Environment Health"
        summary={healthSummary}
        defaultCollapsed={true}
        dotColor={healthDot}
      >
        <div className="space-y-3">
          {filteredTiers.map((tier) => (
            <TierSection
              key={tier.name}
              tier={tier}
              environments={data.environments}
              environmentHealth={data.environmentHealth}
              onEnvClick={(env) => setSelectedEnv(env)}
            />
          ))}
        </div>
      </CollapsibleSection>

      {/* 5. Scheduled Maintenance */}
      <CollapsibleSection
        title={`Scheduled Maintenance (${filteredMaintenance.length})`}
        summary={maintSummary}
        defaultCollapsed={true}
        accentColor={filteredMaintenance.some((w) => w.status === "in_progress") ? "text-blue-600" : undefined}
        dotColor={maintDot}
      >
        <MaintenanceSection windows={filteredMaintenance} />
      </CollapsibleSection>

      {/* Environment detail drawer */}
      {selectedEnv && (
        <EnvironmentDrawer
          environment={selectedEnv}
          health={selectedHealth}
          onClose={() => setSelectedEnv(null)}
          onRefresh={() => { setSelectedEnv(null); fetchSummary(); }}
        />
      )}
    </div>
  );
}
