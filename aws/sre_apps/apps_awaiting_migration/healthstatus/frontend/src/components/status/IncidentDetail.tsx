import type { Incident } from "../../lib/types";

interface Props {
  incident: Incident;
}

const STATUS_BADGE: Record<string, string> = {
  investigating: "bg-red-100 text-red-700",
  identified: "bg-orange-100 text-orange-700",
  monitoring: "bg-amber-100 text-amber-700",
  resolved: "bg-green-100 text-green-700",
  cancelled: "bg-gray-100 text-gray-600",
};

export default function IncidentDetail({ incident }: Props) {
  return (
    <div className="mt-2 pt-2 border-t border-gray-100 space-y-3 text-xs">
      {/* Full summary */}
      <div>
        <span className="font-medium text-gray-600">Summary:</span>
        <p className="text-gray-600 mt-0.5">{incident.summary}</p>
      </div>

      {/* Timeline */}
      {incident.updates && incident.updates.length > 0 && (
        <div>
          <span className="font-medium text-gray-600">Timeline:</span>
          <div className="mt-1 space-y-1.5">
            {incident.updates.map((upd) => (
              <div key={upd.id} className="flex items-start gap-2">
                <span
                  className={`inline-block px-1.5 py-0.5 rounded text-[10px] font-medium whitespace-nowrap ${
                    STATUS_BADGE[upd.status] || STATUS_BADGE.investigating
                  }`}
                >
                  {upd.status}
                </span>
                <div className="min-w-0 flex-1">
                  <p className="text-gray-600">{upd.message}</p>
                  <p className="text-gray-400 text-[10px]">
                    {new Date(upd.createdAt).toLocaleString()}
                  </p>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Root Cause */}
      {incident.rootCause && (
        <div>
          <span className="font-medium text-gray-600">Root Cause:</span>
          <p className="text-gray-600 mt-0.5">{incident.rootCause}</p>
        </div>
      )}

      {/* Customer Impact */}
      {incident.customerImpact && (
        <div>
          <span className="font-medium text-gray-600">Customer Impact:</span>
          <p className="text-gray-600 mt-0.5">{incident.customerImpact}</p>
        </div>
      )}

      {/* Internal Notes */}
      {incident.internalNotes && (
        <div>
          <span className="font-medium text-gray-600">Internal Notes:</span>
          <p className="text-gray-600 mt-0.5 whitespace-pre-line">{incident.internalNotes}</p>
        </div>
      )}
    </div>
  );
}
