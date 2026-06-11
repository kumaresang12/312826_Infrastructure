import { useEffect, useState } from "react";
import api from "../../lib/api";
import HelpTooltip from "../shared/HelpTooltip";

interface Subscription {
  id: string;
  email: string;
  environmentIds: string[];
  componentIds: string[];
  severityThreshold: string;
  notifyOnIncidents: boolean;
  notifyOnMaintenance: boolean;
  createdAt: string;
}

export default function AdminSubscriptions() {
  const [subs, setSubs] = useState<Subscription[]>([]);

  useEffect(() => {
    api.get<Subscription[]>("/api/admin/subscriptions").then(setSubs).catch(() => {});
  }, []);

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2">
        <h3 className="text-sm font-semibold text-navy">Subscriptions ({subs.length})</h3>
        <HelpTooltip text="Viewer notification subscriptions. Users subscribe to incidents, maintenance, or health changes for specific environments and severity levels. Subscriptions are created from the viewer dashboard." />
      </div>
      {subs.length === 0 && (
        <p className="text-xs text-gray-400 py-4 text-center">No subscriptions yet.</p>
      )}
      <div className="space-y-2">
        {subs.map((sub) => (
          <div key={sub.id} className="border border-gray-100 rounded-lg p-3">
            <div className="flex items-start justify-between">
              <div>
                <p className="text-xs font-medium text-navy">{sub.email}</p>
                <p className="text-xs text-gray-500 mt-0.5">
                  Environments: {sub.environmentIds.length > 0 ? sub.environmentIds.join(", ") : "all"} ·
                  Severity ≥ {sub.severityThreshold}
                </p>
                <p className="text-xs text-gray-400 mt-0.5">
                  Incidents: {sub.notifyOnIncidents ? "yes" : "no"} ·
                  Maintenance: {sub.notifyOnMaintenance ? "yes" : "no"} ·
                  Created: {new Date(sub.createdAt).toLocaleDateString()}
                </p>
              </div>
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
