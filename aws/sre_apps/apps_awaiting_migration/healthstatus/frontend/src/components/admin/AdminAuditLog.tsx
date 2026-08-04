import { useEffect, useState } from "react";
import api from "../../lib/api";
import type { AuditEntry } from "../../lib/types";
import HelpTooltip from "../shared/HelpTooltip";

export default function AdminAuditLog() {
  const [entries, setEntries] = useState<AuditEntry[]>([]);

  useEffect(() => {
    api.get<AuditEntry[]>("/api/admin/audit-log?limit=50").then(setEntries).catch(() => {});
  }, []);

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2">
        <h3 className="text-sm font-semibold text-navy">Audit Log ({entries.length})</h3>
        <HelpTooltip text="Chronological record of all admin actions. Every incident, maintenance, alert rule, and health override change is logged with the actor, action, and target. This is append-only and cannot be modified." />
      </div>
      {entries.length === 0 && (
        <p className="text-xs text-gray-400 py-4 text-center">No audit events recorded.</p>
      )}
      <div className="overflow-x-auto">
        <table className="w-full text-xs">
          <thead>
            <tr className="border-b border-gray-100 text-left">
              <th className="py-2 pr-3 font-medium text-gray-500">Time</th>
              <th className="py-2 pr-3 font-medium text-gray-500">Actor</th>
              <th className="py-2 pr-3 font-medium text-gray-500">Action</th>
              <th className="py-2 pr-3 font-medium text-gray-500">Target</th>
            </tr>
          </thead>
          <tbody>
            {entries.map((entry) => (
              <tr key={entry.id} className="border-b border-gray-50 hover:bg-gray-50/50">
                <td className="py-2 pr-3 text-gray-400 whitespace-nowrap">
                  {new Date(entry.createdAt).toLocaleString()}
                </td>
                <td className="py-2 pr-3 text-navy whitespace-nowrap">
                  {entry.actor}
                  <span className="text-gray-400 ml-1">({entry.actorRole})</span>
                </td>
                <td className="py-2 pr-3 text-gray-700">
                  {entry.action.replace(/_/g, " ")}
                </td>
                <td className="py-2 pr-3 text-gray-500 font-mono">
                  {entry.targetType && `${entry.targetType}:`}
                  {entry.targetId}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
