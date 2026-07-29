import { useState } from "react";
import api from "../../lib/api";
import type { EnvironmentHealth, HealthStatus } from "../../lib/types";

const STATUS_OPTIONS: HealthStatus[] = [
  "operational", "degraded", "partial_outage", "major_outage", "maintenance", "unknown"
];

interface Props {
  environmentId: string;
  health: EnvironmentHealth;
  onSaved: () => void;
}

export default function AdminHealthEditor({ environmentId, health, onSaved }: Props) {
  const [editing, setEditing] = useState(false);
  const [overrideActive, setOverrideActive] = useState(health.manualOverrideActive);
  const [manualStatus, setManualStatus] = useState<string>(health.manualStatus || "degraded");
  const [message, setMessage] = useState(health.message || "");
  const [rationale, setRationale] = useState(health.rationale || "");
  const [saving, setSaving] = useState(false);

  const handleSave = async () => {
    setSaving(true);
    try {
      await api.put(`/api/admin/environments/${environmentId}/health`, {
        manualOverrideActive: overrideActive,
        manualStatus: overrideActive ? manualStatus : null,
        message: message || null,
        rationale: rationale || null,
      });
      setEditing(false);
      onSaved();
    } catch (err) {
      alert(err instanceof Error ? err.message : "Save failed");
    } finally {
      setSaving(false);
    }
  };

  if (!editing) {
    return (
      <button
        onClick={() => setEditing(true)}
        className="text-xs px-3 py-1.5 rounded-md bg-teal-50 text-teal-700 border border-teal-200 hover:bg-teal-100 transition-colors font-medium"
      >
        Edit Health Override
      </button>
    );
  }

  return (
    <div className="bg-amber-50/50 border border-amber-200 rounded-lg p-4 space-y-3">
      <h4 className="text-xs font-semibold text-amber-800 uppercase">Admin: Edit Health</h4>

      <label className="flex items-center gap-2 text-xs">
        <input
          type="checkbox"
          checked={overrideActive}
          onChange={(e) => setOverrideActive(e.target.checked)}
          className="rounded border-gray-300"
        />
        <span className="text-gray-700">Manual override active</span>
      </label>

      {overrideActive && (
        <select
          value={manualStatus}
          onChange={(e) => setManualStatus(e.target.value)}
          className="w-full text-xs px-3 py-2 rounded-md border border-gray-200"
        >
          {STATUS_OPTIONS.map((s) => (
            <option key={s} value={s}>{s.replace(/_/g, " ")}</option>
          ))}
        </select>
      )}

      <input
        type="text"
        placeholder="Status message"
        value={message}
        onChange={(e) => setMessage(e.target.value)}
        className="w-full text-xs px-3 py-2 rounded-md border border-gray-200"
      />
      <input
        type="text"
        placeholder="Rationale (internal)"
        value={rationale}
        onChange={(e) => setRationale(e.target.value)}
        className="w-full text-xs px-3 py-2 rounded-md border border-gray-200"
      />

      <div className="flex gap-2">
        <button
          onClick={handleSave}
          disabled={saving}
          className="text-xs px-3 py-1.5 rounded-md bg-teal-600 text-white hover:bg-teal-700 disabled:bg-gray-300 font-medium"
        >
          {saving ? "Saving..." : "Save"}
        </button>
        <button
          onClick={() => setEditing(false)}
          className="text-xs px-3 py-1.5 rounded-md border border-gray-200 text-gray-600 hover:bg-gray-50"
        >
          Cancel
        </button>
      </div>
    </div>
  );
}
