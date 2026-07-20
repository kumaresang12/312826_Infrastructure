import type { Incident } from "../../lib/types";

interface Props {
  incidents: Incident[];
}

export default function GlobalIncidentBanner({ incidents }: Props) {
  return (
    <div className="bg-red-50 border border-red-200 rounded-xl p-4">
      <div className="flex items-start gap-3">
        <span className="text-red-500 text-lg">⚠</span>
        <div>
          <p className="font-semibold text-red-800 text-sm">
            Platform-Wide Issue{incidents.length > 1 ? "s" : ""}
          </p>
          {incidents.map((inc) => (
            <p key={inc.id} className="text-sm text-red-700 mt-1">
              {inc.title}
            </p>
          ))}
        </div>
      </div>
    </div>
  );
}
