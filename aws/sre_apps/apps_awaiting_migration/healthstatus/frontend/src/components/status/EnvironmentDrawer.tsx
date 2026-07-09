import { useEffect, useState } from "react";
import api from "../../lib/api";
import { isAdmin } from "../../lib/auth";
import { getStatusLabel, getStatusColors, LIFECYCLE_LABELS } from "../../lib/status";
import type { Environment, EnvironmentHealth, HealthStatus, Incident, MaintenanceWindow } from "../../lib/types";
import AdminHealthEditor from "../admin/AdminHealthEditor";

interface EnvComponent {
  environmentId: string;
  componentId: string;
  enabled: boolean;
  displayName: string;
  status: string;
  checks: { checkId: string; checkName: string; status: string; rawStatus: string; responseTimeMs: number | null; details: string | null; endpoint: string | null; updatedAt: string }[];
}

interface MonitoringRun {
  runId: string;
  testDateTime: string;
  overallResult: string;
  durationSeconds: number | null;
  suite: string;
  agentId: string | null;
  results: { testCaseId: string; testSubject: string; rawStatus: string; mappedStatus: string; responseTimeMs: number | null; details: string | null }[];
}

interface Props {
  environment: Environment;
  health?: EnvironmentHealth;
  onClose: () => void;
  onRefresh: () => void;
}

export default function EnvironmentDrawer({ environment, health, onClose, onRefresh }: Props) {
  const [components, setComponents] = useState<EnvComponent[]>([]);
  const [runs, setRuns] = useState<MonitoringRun[]>([]);
  const [incidents, setIncidents] = useState<Incident[]>([]);
  const [maintenance, setMaintenance] = useState<MaintenanceWindow[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    const load = async () => {
      try {
        const [comps, monRuns, allInc, allMnt] = await Promise.all([
          api.get<EnvComponent[]>(`/api/environments/${environment.id}/components`),
          api.get<MonitoringRun[]>(`/api/environments/${environment.id}/monitoring-runs?limit=3`),
          api.get<Incident[]>("/api/incidents"),
          api.get<MaintenanceWindow[]>("/api/maintenance"),
        ]);
        setComponents(comps);
        setRuns(monRuns);
        setIncidents(allInc.filter((i) => i.environmentIds.includes(environment.id) && i.status !== "resolved" && i.status !== "cancelled"));
        setMaintenance(allMnt.filter((m) => m.environmentIds.includes(environment.id) && (m.status === "scheduled" || m.status === "in_progress")));
      } catch { /* ignore */ }
      setLoading(false);
    };
    load();
  }, [environment.id]);

  const effectiveStatus = (health?.effectiveStatus || "unknown") as HealthStatus;
  const derivedStatus = (health?.derivedStatus || "unknown") as HealthStatus;
  const colors = getStatusColors(effectiveStatus);
  const lifecycle = environment.lifecycleStatus;

  return (
    <div className="fixed inset-0 z-50 flex" style={{ top: "64px" }}>
      <div className="absolute inset-0 bg-navy/10 backdrop-blur-[2px]" onClick={onClose} />
      <div className="relative ml-auto w-full max-w-lg bg-[#fafbfc] shadow-2xl overflow-y-auto border-l border-gray-100">
        {/* Header */}
        <div className="sticky top-0 bg-white border-b border-gray-100 px-6 py-4 flex items-start justify-between z-10 shadow-sm">
          <div>
            <h2 className="text-[15px] font-semibold text-navy">{environment.displayName}</h2>
            <p className="text-xs text-gray-500 mt-0.5">{environment.purpose}</p>
          </div>
          <button onClick={onClose} className="text-gray-300 hover:text-navy text-xl px-2 transition-colors">×</button>
        </div>

        <div className="px-6 py-5 space-y-5">
          {/* Status summary */}
          <div className="space-y-2">
            <div className="flex items-center gap-2">
              <span className={`w-3 h-3 rounded-full ${colors.dot}`} />
              <span className={`text-sm font-semibold ${colors.text}`}>{getStatusLabel(effectiveStatus)}</span>
              {health?.manualOverrideActive && (
                <span className="text-xs px-2 py-0.5 rounded-full bg-amber-50 text-amber-600 border border-amber-200">Override</span>
              )}
            </div>
            {health?.manualOverrideActive && (
              <p className="text-xs text-gray-500">Derived: {getStatusLabel(derivedStatus)}</p>
            )}
            {health?.message && <p className="text-xs text-gray-600">{health.message}</p>}
            {health?.rationale && <p className="text-xs text-gray-500 italic">{health.rationale}</p>}
          </div>

          {/* Metadata */}
          <div className="grid grid-cols-2 gap-2 text-xs">
            <div><span className="text-gray-400">Tier:</span> <span className="text-navy font-medium">{environment.tier}</span></div>
            <div><span className="text-gray-400">Lifecycle:</span> <span className="text-navy font-medium">{LIFECYCLE_LABELS[lifecycle] || lifecycle}</span></div>
            <div><span className="text-gray-400">Region:</span> <span className="text-navy">{environment.region}</span></div>
            <div><span className="text-gray-400">Identity:</span> <span className="text-navy">{environment.identityStatus}</span></div>
          </div>

          {/* Environment Information */}
          {environment.usageDescription && (
            <div className="bg-slate-50 rounded-lg p-4">
              <h3 className="text-xs font-semibold text-navy uppercase tracking-wide mb-2">Environment Information</h3>
              <p className="text-xs text-gray-600 leading-relaxed">{environment.usageDescription}</p>
              {environment.baseUrl && (
                <p className="text-xs text-gray-400 mt-2">URL: {environment.baseUrl}</p>
              )}
            </div>
          )}

          {/* Admin health editor */}
          {isAdmin() && health && (
            <AdminHealthEditor environmentId={environment.id} health={health} onSaved={onRefresh} />
          )}

          {/* Active incidents */}
          {incidents.length > 0 && (
            <div>
              <h3 className="text-xs font-semibold text-navy uppercase tracking-wide mb-2">Active Incidents</h3>
              <div className="space-y-2">
                {incidents.map((inc) => (
                  <div key={inc.id} className="bg-red-50 rounded-lg p-3 text-xs">
                    <p className="font-medium text-red-800">{inc.title}</p>
                    <p className="text-red-600 mt-0.5">{inc.severity} · {inc.status}</p>
                  </div>
                ))}
              </div>
            </div>
          )}

          {/* Maintenance */}
          {maintenance.length > 0 && (
            <div>
              <h3 className="text-xs font-semibold text-navy uppercase tracking-wide mb-2">Scheduled Maintenance</h3>
              <div className="space-y-2">
                {maintenance.map((mw) => (
                  <div key={mw.id} className="bg-blue-50 rounded-lg p-3 text-xs">
                    <p className="font-medium text-blue-800">{mw.title}</p>
                    <p className="text-blue-600 mt-0.5">{new Date(mw.startTime).toLocaleString()} – {new Date(mw.endTime).toLocaleTimeString()}</p>
                  </div>
                ))}
              </div>
            </div>
          )}

          {/* Components */}
          {loading ? (
            <p className="text-xs text-gray-400">Loading components...</p>
          ) : (
            <div>
              <h3 className="text-xs font-semibold text-navy uppercase tracking-wide mb-2">Components ({components.filter(c => c.enabled).length} active)</h3>
              <div className="space-y-2">
                {components.filter(c => c.enabled).map((comp) => {
                  const cs = getStatusColors(comp.status as HealthStatus);
                  return (
                    <div key={comp.componentId} className="bg-gray-50 rounded-lg p-3">
                      <div className="flex items-center justify-between">
                        <span className="text-xs font-medium text-navy">{comp.displayName}</span>
                        <span className={`text-xs px-2 py-0.5 rounded-full ${cs.bg} ${cs.text}`}>
                          {getStatusLabel(comp.status as HealthStatus)}
                        </span>
                      </div>
                      {comp.checks.length > 0 && (
                        <div className="mt-2 space-y-1">
                          {comp.checks.slice(0, 3).map((check) => (
                            <div key={check.checkId} className="flex items-center justify-between text-xs text-gray-500">
                              <span className="truncate mr-2">{check.checkName}</span>
                              <span className={check.rawStatus === "PASSED" ? "text-emerald-600" : "text-red-600"}>
                                {check.rawStatus} {check.responseTimeMs != null ? `${check.responseTimeMs}ms` : ""}
                              </span>
                            </div>
                          ))}
                          {comp.checks.length > 3 && (
                            <p className="text-xs text-gray-400">+{comp.checks.length - 3} more checks</p>
                          )}
                        </div>
                      )}
                    </div>
                  );
                })}
              </div>
            </div>
          )}

          {/* Monitoring runs */}
          {runs.length > 0 && (
            <div>
              <h3 className="text-xs font-semibold text-navy uppercase tracking-wide mb-2">Recent Monitoring Runs</h3>
              <div className="space-y-2">
                {runs.map((run) => (
                  <div key={run.runId} className="bg-gray-50 rounded-lg p-3 text-xs">
                    <div className="flex items-center justify-between">
                      <span className="font-medium text-navy">{run.suite || "Run"}</span>
                      <span className={run.overallResult === "PASSED" ? "text-emerald-600 font-medium" : "text-red-600 font-medium"}>
                        {run.overallResult}
                      </span>
                    </div>
                    <p className="text-gray-500 mt-0.5">
                      {new Date(run.testDateTime).toLocaleString()}
                      {run.durationSeconds != null && ` · ${run.durationSeconds}s`}
                      {run.agentId && ` · Agent: ${run.agentId}`}
                    </p>
                  </div>
                ))}
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
