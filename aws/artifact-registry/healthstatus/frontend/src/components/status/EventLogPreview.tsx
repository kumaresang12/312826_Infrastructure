import { useEffect, useState } from "react";
import api from "../../lib/api";
import type { AuditEntry } from "../../lib/types";

export default function EventLogPreview() {
  const [entries, setEntries] = useState<AuditEntry[]>([]);

  useEffect(() => {
    api
      .get<AuditEntry[]>("/api/event-log?limit=5")
      .then(setEntries)
      .catch(() => {});
  }, []);

  if (entries.length === 0) return null;

  return (
    <div className="bg-white rounded-xl border border-gray-100 p-5">
      <h3 className="font-semibold text-navy text-sm mb-3">
        Event Log
      </h3>
      <div className="space-y-2">
        {entries.map((entry) => (
          <div
            key={entry.id}
            className="flex items-center justify-between gap-3 py-1.5 text-xs"
          >
            <div className="flex items-center gap-2 min-w-0">
              <span className="text-gray-400 font-mono">
                {new Date(entry.createdAt).toLocaleTimeString()}
              </span>
              <span className="text-gray-700 truncate">
                {entry.action.replace(/_/g, " ")}
              </span>
              {entry.targetId && (
                <span className="text-gray-400 truncate">
                  → {entry.targetId}
                </span>
              )}
            </div>
            <span className="text-gray-400 whitespace-nowrap">
              {entry.actor}
            </span>
          </div>
        ))}
      </div>
    </div>
  );
}
