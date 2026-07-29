import { useState, useEffect } from "react";
import api from "../../lib/api";

interface PolledEnvironment {
  s3_folder: string;
  environment_id: string | null;
  tier: string | null;
  enabled: boolean;
  note?: string | null;
}

interface PollerStatus {
  running: boolean;
  last_poll_at: string | null;
  last_poll_result: {
    environments_polled: number;
    files_processed: number;
    environments_updated: string[];
    errors: string[];
  } | null;
  polls_completed: number;
  errors: string[];
}

const TIERS = ["Production", "Staging", "Development", "Sandbox"];

export default function AdminPollerConfig() {
  const [environments, setEnvironments] = useState<PolledEnvironment[]>([]);
  const [status, setStatus] = useState<PollerStatus | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState<string | null>(null);

  // New entry form
  const [newFolder, setNewFolder] = useState("");
  const [newEnvId, setNewEnvId] = useState("");
  const [newTier, setNewTier] = useState("Development");

  const fetchData = async () => {
    try {
      const [configRes, statusRes] = await Promise.all([
        api.get<{ polled_environments: PolledEnvironment[] }>("/api/admin/poller/config"),
        api.get<PollerStatus>("/api/admin/poller/status"),
      ]);
      setEnvironments(configRes.polled_environments || []);
      setStatus(statusRes);
    } catch (e: any) {
      setMessage(`Error loading config: ${e.message}`);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => { fetchData(); }, []);

  const handleToggle = (idx: number) => {
    const updated = [...environments];
    updated[idx] = { ...updated[idx], enabled: !updated[idx].enabled };
    setEnvironments(updated);
  };

  const handleEnvIdChange = (idx: number, value: string) => {
    const updated = [...environments];
    updated[idx] = { ...updated[idx], environment_id: value || null };
    setEnvironments(updated);
  };

  const handleTierChange = (idx: number, value: string) => {
    const updated = [...environments];
    updated[idx] = { ...updated[idx], tier: value || null };
    setEnvironments(updated);
  };

  const handleDelete = (idx: number) => {
    const updated = environments.filter((_, i) => i !== idx);
    setEnvironments(updated);
  };

  const handleAdd = () => {
    if (!newFolder.trim()) return;
    const entry: PolledEnvironment = {
      s3_folder: newFolder.trim(),
      environment_id: newEnvId.trim() || null,
      tier: newTier || null,
      enabled: true,
    };
    setEnvironments([...environments, entry]);
    setNewFolder("");
    setNewEnvId("");
    setNewTier("Development");
  };

  const handleSave = async () => {
    setSaving(true);
    setMessage(null);
    try {
      await api.put("/api/admin/poller/config/environments", environments);
      setMessage("Configuration saved to S3 successfully.");
    } catch (e: any) {
      setMessage(`Error saving: ${e.message}`);
    } finally {
      setSaving(false);
    }
  };

  if (loading) return <p className="text-sm text-gray-500">Loading poller config...</p>;

  return (
    <div className="space-y-6">
      {/* Poller Status */}
      <div className="bg-gray-50 rounded-lg p-4 border border-gray-200">
        <h4 className="text-xs font-semibold text-gray-600 uppercase tracking-wide mb-2">Poller Status</h4>
        {status ? (
          <div className="grid grid-cols-2 md:grid-cols-4 gap-3 text-xs">
            <div>
              <span className="text-gray-500">Running:</span>{" "}
              <span className={status.running ? "text-green-600 font-medium" : "text-gray-400"}>
                {status.running ? "● Active" : "○ Inactive"}
              </span>
            </div>
            <div>
              <span className="text-gray-500">Last poll:</span>{" "}
              <span className="font-mono">{status.last_poll_at || "never"}</span>
            </div>
            <div>
              <span className="text-gray-500">Cycles:</span>{" "}
              <span className="font-mono">{status.polls_completed}</span>
            </div>
            <div>
              <span className="text-gray-500">Last files:</span>{" "}
              <span className="font-mono">{status.last_poll_result?.files_processed ?? "—"}</span>
            </div>
            {status.errors.length > 0 && (
              <div className="col-span-full text-red-600">
                Errors: {status.errors.join("; ")}
              </div>
            )}
          </div>
        ) : (
          <p className="text-xs text-gray-400">Status unavailable</p>
        )}
      </div>

      {/* Environment Mapping Table */}
      <div>
        <h4 className="text-xs font-semibold text-gray-600 uppercase tracking-wide mb-3">
          Environment Mapping ({environments.length} entries)
        </h4>
        <div className="overflow-x-auto">
          <table className="w-full text-xs border-collapse">
            <thead>
              <tr className="border-b border-gray-200">
                <th className="text-left py-2 px-2 font-medium text-gray-600">S3 Folder</th>
                <th className="text-left py-2 px-2 font-medium text-gray-600">Environment ID</th>
                <th className="text-left py-2 px-2 font-medium text-gray-600">Tier</th>
                <th className="text-center py-2 px-2 font-medium text-gray-600">Enabled</th>
                <th className="text-center py-2 px-2 font-medium text-gray-600">Actions</th>
              </tr>
            </thead>
            <tbody>
              {environments.map((env, idx) => (
                <tr key={env.s3_folder} className="border-b border-gray-100 hover:bg-gray-50">
                  <td className="py-2 px-2 font-mono text-gray-700">{env.s3_folder}</td>
                  <td className="py-2 px-2">
                    <input
                      type="text"
                      value={env.environment_id || ""}
                      onChange={(e) => handleEnvIdChange(idx, e.target.value)}
                      className="w-full px-2 py-1 border border-gray-200 rounded text-xs"
                      placeholder="(unmapped)"
                    />
                  </td>
                  <td className="py-2 px-2">
                    <select
                      value={env.tier || ""}
                      onChange={(e) => handleTierChange(idx, e.target.value)}
                      className="px-2 py-1 border border-gray-200 rounded text-xs"
                    >
                      <option value="">—</option>
                      {TIERS.map((t) => <option key={t} value={t}>{t}</option>)}
                    </select>
                  </td>
                  <td className="py-2 px-2 text-center">
                    <button
                      onClick={() => handleToggle(idx)}
                      className={`w-8 h-4 rounded-full relative transition-colors ${
                        env.enabled ? "bg-green-400" : "bg-gray-300"
                      }`}
                    >
                      <span
                        className={`absolute top-0.5 w-3 h-3 rounded-full bg-white shadow transition-transform ${
                          env.enabled ? "translate-x-4" : "translate-x-0.5"
                        }`}
                      />
                    </button>
                  </td>
                  <td className="py-2 px-2 text-center">
                    <button
                      onClick={() => handleDelete(idx)}
                      className="text-red-500 hover:text-red-700"
                      title="Remove"
                    >
                      ✕
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      {/* Add new entry */}
      <div className="flex items-end gap-2 p-3 bg-gray-50 rounded-lg border border-dashed border-gray-300">
        <div className="flex-1">
          <label className="text-[10px] text-gray-500 block mb-1">S3 Folder</label>
          <input
            type="text"
            value={newFolder}
            onChange={(e) => setNewFolder(e.target.value)}
            placeholder="e.g., myenv01"
            className="w-full px-2 py-1.5 border border-gray-200 rounded text-xs"
          />
        </div>
        <div className="flex-1">
          <label className="text-[10px] text-gray-500 block mb-1">Environment ID</label>
          <input
            type="text"
            value={newEnvId}
            onChange={(e) => setNewEnvId(e.target.value)}
            placeholder="e.g., myenv01"
            className="w-full px-2 py-1.5 border border-gray-200 rounded text-xs"
          />
        </div>
        <div>
          <label className="text-[10px] text-gray-500 block mb-1">Tier</label>
          <select
            value={newTier}
            onChange={(e) => setNewTier(e.target.value)}
            className="px-2 py-1.5 border border-gray-200 rounded text-xs"
          >
            {TIERS.map((t) => <option key={t} value={t}>{t}</option>)}
          </select>
        </div>
        <button
          onClick={handleAdd}
          disabled={!newFolder.trim()}
          className="px-3 py-1.5 bg-teal-600 text-white text-xs font-medium rounded hover:bg-teal-700 disabled:opacity-50"
        >
          + Add
        </button>
      </div>

      {/* Save button and message */}
      <div className="flex items-center gap-4">
        <button
          onClick={handleSave}
          disabled={saving}
          className="px-4 py-2 bg-blue-600 text-white text-xs font-medium rounded-lg hover:bg-blue-700 disabled:opacity-50"
        >
          {saving ? "Saving..." : "Save to S3"}
        </button>
        {message && (
          <span className={`text-xs ${message.includes("Error") ? "text-red-600" : "text-green-600"}`}>
            {message}
          </span>
        )}
      </div>
    </div>
  );
}
