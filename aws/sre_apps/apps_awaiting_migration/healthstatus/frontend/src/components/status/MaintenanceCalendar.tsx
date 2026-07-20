import { useState, useMemo } from "react";
import type { MaintenanceWindow } from "../../lib/types";

interface Props {
  windows: MaintenanceWindow[];
  onDaySelect?: (date: string | null) => void;
}

const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

const STATUS_BAR_COLORS: Record<string, string> = {
  in_progress: "bg-blue-500",
  scheduled: "bg-blue-300",
  completed: "bg-green-300",
  cancelled: "bg-gray-300",
  rescheduled: "bg-amber-300",
};

export default function MaintenanceCalendar({ windows, onDaySelect }: Props) {
  const today = new Date();
  const [viewYear, setViewYear] = useState(today.getFullYear());
  const [viewMonth, setViewMonth] = useState(today.getMonth());
  const [selectedDay, setSelectedDay] = useState<string | null>(null);

  const { days, startOffset } = useMemo(() => {
    const firstDay = new Date(viewYear, viewMonth, 1);
    const lastDay = new Date(viewYear, viewMonth + 1, 0);
    const startOffset = firstDay.getDay();
    const totalDays = lastDay.getDate();
    const days: number[] = [];
    for (let d = 1; d <= totalDays; d++) days.push(d);
    return { days, startOffset };
  }, [viewYear, viewMonth]);

  // Map day-of-month to maintenance windows that start on that day
  const dayEvents = useMemo(() => {
    const map = new Map<number, MaintenanceWindow[]>();
    for (const mw of windows) {
      const start = new Date(mw.startTime);
      if (start.getFullYear() === viewYear && start.getMonth() === viewMonth) {
        const day = start.getDate();
        if (!map.has(day)) map.set(day, []);
        map.get(day)!.push(mw);
      }
    }
    return map;
  }, [windows, viewYear, viewMonth]);

  function prevMonth() {
    if (viewMonth === 0) {
      setViewMonth(11);
      setViewYear(viewYear - 1);
    } else {
      setViewMonth(viewMonth - 1);
    }
  }

  function nextMonth() {
    if (viewMonth === 11) {
      setViewMonth(0);
      setViewYear(viewYear + 1);
    } else {
      setViewMonth(viewMonth + 1);
    }
  }

  function handleDayClick(day: number) {
    const dateStr = `${viewYear}-${String(viewMonth + 1).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
    const next = selectedDay === dateStr ? null : dateStr;
    setSelectedDay(next);
    onDaySelect?.(next);
  }

  const isToday = (day: number) =>
    viewYear === today.getFullYear() &&
    viewMonth === today.getMonth() &&
    day === today.getDate();

  const monthLabel = new Date(viewYear, viewMonth).toLocaleString("default", {
    month: "long",
    year: "numeric",
  });

  return (
    <div className="mb-4">
      {/* Header with navigation */}
      <div className="flex items-center justify-between mb-3">
        <button
          onClick={prevMonth}
          className="text-xs px-2 py-1 rounded border border-gray-200 text-gray-500 hover:bg-gray-50 transition-colors"
          aria-label="Previous month"
        >
          ‹
        </button>
        <span className="text-sm font-medium text-navy">{monthLabel}</span>
        <button
          onClick={nextMonth}
          className="text-xs px-2 py-1 rounded border border-gray-200 text-gray-500 hover:bg-gray-50 transition-colors"
          aria-label="Next month"
        >
          ›
        </button>
      </div>

      {/* Day-of-week headers */}
      <div className="grid grid-cols-7 gap-px mb-1">
        {DAYS.map((d) => (
          <div key={d} className="text-center text-[10px] font-medium text-gray-400 py-1">
            {d}
          </div>
        ))}
      </div>

      {/* Day grid */}
      <div className="grid grid-cols-7 gap-px bg-gray-100 rounded overflow-hidden">
        {/* Empty cells before first day */}
        {Array.from({ length: startOffset }).map((_, i) => (
          <div key={`empty-${i}`} className="bg-white h-12" />
        ))}

        {days.map((day) => {
          const events = dayEvents.get(day);
          const dateStr = `${viewYear}-${String(viewMonth + 1).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
          const isSelected = selectedDay === dateStr;

          return (
            <button
              key={day}
              onClick={() => handleDayClick(day)}
              className={`bg-white h-12 p-0.5 flex flex-col items-start relative transition-colors
                ${isToday(day) ? "ring-1 ring-inset ring-[#46afb8]" : ""}
                ${isSelected ? "bg-blue-50" : "hover:bg-gray-50"}
                ${events ? "cursor-pointer" : "cursor-default"}
              `}
            >
              <span
                className={`text-[10px] leading-tight pl-0.5 ${
                  isToday(day) ? "font-bold text-[#46afb8]" : "text-gray-500"
                }`}
              >
                {day}
              </span>
              {events && (
                <div className="flex flex-col gap-px mt-auto w-full px-0.5 pb-0.5">
                  {events.slice(0, 2).map((mw) => (
                    <div
                      key={mw.id}
                      className={`h-1.5 w-full rounded-sm ${STATUS_BAR_COLORS[mw.status] || "bg-gray-300"}`}
                      title={mw.title}
                    />
                  ))}
                  {events.length > 2 && (
                    <span className="text-[8px] text-gray-400 leading-none">
                      +{events.length - 2}
                    </span>
                  )}
                </div>
              )}
            </button>
          );
        })}
      </div>
    </div>
  );
}
