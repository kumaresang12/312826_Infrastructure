import { useState, useMemo } from "react";
import type { MaintenanceWindow } from "../../lib/types";
import MaintenanceCalendar from "./MaintenanceCalendar";

interface Props {
  windows: MaintenanceWindow[];
}

export default function MaintenanceSection({ windows }: Props) {
  const [selectedDate, setSelectedDate] = useState<string | null>(null);

  const filteredWindows = useMemo(() => {
    if (!selectedDate) return windows;
    return windows.filter((mw) => {
      const start = new Date(mw.startTime);
      const dateStr = `${start.getFullYear()}-${String(start.getMonth() + 1).padStart(2, "0")}-${String(start.getDate()).padStart(2, "0")}`;
      return dateStr === selectedDate;
    });
  }, [windows, selectedDate]);

  if (windows.length === 0) {
    return <p className="text-xs text-gray-400 py-2">No scheduled maintenance.</p>;
  }

  return (
    <div>
      <MaintenanceCalendar windows={windows} onDaySelect={setSelectedDate} />

      {selectedDate && filteredWindows.length === 0 && (
        <p className="text-xs text-gray-400 py-2">No maintenance scheduled for this day.</p>
      )}

      <div className="space-y-3">
        {filteredWindows.map((mw) => (
          <div key={mw.id} className="bg-blue-50/50 rounded-lg p-3 border border-blue-100">
            <p className="text-sm font-medium text-navy">{mw.title}</p>
            <p className="text-xs text-gray-500 mt-1">
              {mw.environmentIds.join(", ")} ·{" "}
              {new Date(mw.startTime).toLocaleString()} –{" "}
              {new Date(mw.endTime).toLocaleTimeString()}
            </p>
            <span className="inline-block text-xs px-2 py-0.5 rounded-full bg-blue-100 text-blue-700 font-medium mt-2">
              {mw.status}
            </span>
          </div>
        ))}
      </div>
    </div>
  );
}
