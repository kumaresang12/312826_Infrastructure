import { useState, useEffect } from "react";
import api from "../../lib/api";
import type { Environment } from "../../lib/types";

interface SimulationResult {
  processed: number;
  environmentsUpdated: string[];
  incidentsCreated: string[];
  incidentsResolved: string[];
  actions: string[];
  simulationNote: string;
}

export default function AdminSimulator() {
  const [environments, setEnvironments] = useState<Environment[]>([]);
  const [selectedEnv, setSelectedEnv] = useState("");
  const [componentId, setComponentId] = useState("");
  const [status, setStatus] = useState<"FAILED" | "PASSED">("FAILED");
  const [details, setDetails] = useState("");
  const [loading, setLoading] = useState(false);
  const [result, setResult] = useState<SimulationResult | null>(null);
  const [error, setError] = useState<string | null>(null);

  // Common component IDs from the monitoring data
  const KNOWN_COMPONENTS = [
    "canvas",
    "keycloak",
    "litellm",
    "minio",
    "temporal",
    "int-hub",
    "tools-api",
    "enterprise-memory",
    "sec-api",
    "base-url",
    "base-riai-url",
  ];

  useEffect(() => {
    api.get<Environment[]>("/api/environments").then(setEnvironments).catch(() => {});
  }, []);

  const handleSimulate = async () => {
    if (!selectedEnv || !componentId) return;
    setLoading(true);
    setResult(null);
    setError(null);
    try {
      const res = await api.post<SimulationResult>("/api/admin/simulator/alert", {
        environmentId: selectedEnv,
        componentId,
        status,
        details: details || undefined,
      });
      setResult(res);
    } catch (e: any) {
      setError(e.message || "Simulation failed");
    } finally {
      setLoading(false);
    }
  };

  const handleRecoverAll = async () => {
    if (!selectedEnv) return;
    setLoading(true);
    setResult(null);
    setError(null);
    try {
      const res = await api.post<SimulationResult>("/api/admin/simulator/batch", {
        environmentId: selectedEnv,
        components: KNOWN_COMPONENTS.map((c) => ({ componentId: c, status: "PASSED" })),
      });
      setResult(res);
    } catch (e: any) {
      setError(e.message || "Recovery simulation failed");
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="space-y-6">
      <div className="bg-amber-50 border border-amber-200 rounded-lg p-4">
        <p className="text-xs text-amber-800">
          <strong>Alert Simulator</strong> — generates synthetic monitoring results that flow through
          the full alert pipeline. Use this to test alert rules, auto-incident creation, notification
          dispatch, and email delivery. Simulated runs appear in monitoring history with suite="SIMULATION".
        </p>
      </div>

      {/* Simulation Form */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
        <div>
          <label className="text-[11px] text-gray-500 font-medium block mb-1">Environment</label>
          <select
            value={selectedEnv}
            onChange={(e) => setSelectedEnv(e.target.value)}
            className="w-full px-3 py-2 border border-gray-200 rounded-lg text-sm"
          >
            <option value="">Select environment...</option>
            {environments.map((env) => (
              <option key={env.id} value={env.id}>
                {env.displayName} ({env.id}) — {env.tier}
              </option>
            ))}
          </select>
        </div>

        <div>
          <label className="text-[11px] text-gray-500 font-medium block mb-1">Component</label>
          <div className="flex gap-2">
            <select
              value={componentId}
              onChange={(e) => setComponentId(e.target.value)}
              className="flex-1 px-3 py-2 border border-gray-200 rounded-lg text-sm"
            >
              <option value="">Select or type below...</option>
              {KNOWN_COMPONENTS.map((c) => (
                <option key={c} value={c}>{c}</option>
              ))}
            </select>
            <input
              type="text"
              value={componentId}
              onChange={(e) => setComponentId(e.target.value)}
              placeholder="Custom ID"
              className="w-32 px-3 py-2 border border-gray-200 rounded-lg text-sm"
            />
          </div>
        </div>

        <div>
          <label className="text-[11px] text-gray-500 font-medium block mb-1">Simulated Status</label>
          <div className="flex gap-2">
            <button
              onClick={() => setStatus("FAILED")}
              className={`flex-1 py-2 px-3 rounded-lg text-xs font-medium border transition-colors ${
                status === "FAILED"
                  ? "bg-red-50 border-red-300 text-red-700"
                  : "bg-white border-gray-200 text-gray-500 hover:border-gray-300"
              }`}
            >
              ● FAILED (triggers alert)
            </button>
            <button
              onClick={() => setStatus("PASSED")}
              className={`flex-1 py-2 px-3 rounded-lg text-xs font-medium border transition-colors ${
                status === "PASSED"
                  ? "bg-green-50 border-green-300 text-green-700"
                  : "bg-white border-gray-200 text-gray-500 hover:border-gray-300"
              }`}
            >
              ● PASSED (resolves alert)
            </button>
          </div>
        </div>

        <div>
          <label className="text-[11px] text-gray-500 font-medium block mb-1">Details (optional)</label>
          <input
            type="text"
            value={details}
            onChange={(e) => setDetails(e.target.value)}
            placeholder="e.g., Testing SMTP delivery"
            className="w-full px-3 py-2 border border-gray-200 rounded-lg text-sm"
          />
        </div>
      </div>

      {/* Action Buttons */}
      <div className="flex gap-3">
        <button
          onClick={handleSimulate}
          disabled={!selectedEnv || !componentId || loading}
          className="px-4 py-2 bg-amber-600 text-white text-xs font-medium rounded-lg hover:bg-amber-700 disabled:opacity-50 transition-colors"
        >
          {loading ? "Simulating..." : "▶ Run Simulation"}
        </button>
        <button
          onClick={handleRecoverAll}
          disabled={!selectedEnv || loading}
          className="px-4 py-2 bg-green-600 text-white text-xs font-medium rounded-lg hover:bg-green-700 disabled:opacity-50 transition-colors"
        >
          ↻ Recover All Components ({selectedEnv || "..."})
        </button>
      </div>

      {/* Result */}
      {error && (
        <div className="bg-red-50 border border-red-200 rounded-lg p-4">
          <p className="text-xs text-red-700">{error}</p>
        </div>
      )}

      {result && (
        <div className="bg-white border border-gray-200 rounded-lg p-4 space-y-3">
          <h4 className="text-xs font-semibold text-gray-600 uppercase tracking-wide">Simulation Result</h4>
          <div className="grid grid-cols-2 md:grid-cols-4 gap-3 text-xs">
            <div>
              <span className="text-gray-500">Processed:</span>{" "}
              <span className="font-mono font-medium">{result.processed}</span>
            </div>
            <div>
              <span className="text-gray-500">Envs updated:</span>{" "}
              <span className="font-mono">{result.environmentsUpdated.join(", ") || "—"}</span>
            </div>
            <div>
              <span className="text-gray-500">Incidents created:</span>{" "}
              <span className={`font-mono ${result.incidentsCreated.length > 0 ? "text-red-600 font-medium" : ""}`}>
                {result.incidentsCreated.length > 0 ? result.incidentsCreated.join(", ") : "none"}
              </span>
            </div>
            <div>
              <span className="text-gray-500">Incidents resolved:</span>{" "}
              <span className={`font-mono ${result.incidentsResolved.length > 0 ? "text-green-600 font-medium" : ""}`}>
                {result.incidentsResolved.length > 0 ? result.incidentsResolved.join(", ") : "none"}
              </span>
            </div>
          </div>
          {result.simulationNote && (
            <p className="text-xs text-amber-700 bg-amber-50 rounded px-3 py-2">
              💡 {result.simulationNote}
            </p>
          )}
          {result.actions.length > 0 && (
            <details className="text-xs">
              <summary className="cursor-pointer text-gray-500 hover:text-gray-700">Actions log</summary>
              <ul className="mt-1 space-y-0.5 text-gray-600 font-mono">
                {result.actions.map((a, i) => <li key={i}>• {a}</li>)}
              </ul>
            </details>
          )}
        </div>
      )}

      {/* Help */}
      <div className="text-xs text-gray-500 space-y-1">
        <p><strong>How to test the full alert → email flow:</strong></p>
        <ol className="list-decimal ml-4 space-y-0.5">
          <li>Ensure an alert rule exists for the target environment (Alert Rules tab)</li>
          <li>Ensure you have an active subscription with email notifications (Notifications panel)</li>
          <li>Click "Run Simulation" with status=FAILED</li>
          <li>Check the Incidents tab — a new auto-incident should appear</li>
          <li>Check the Outbox tab — an email notification draft should appear</li>
          <li>Wait ~60s — the email sender background task sends it to the test recipient</li>
          <li>To resolve: run again with status=PASSED for the same env/component</li>
        </ol>
      </div>
    </div>
  );
}
