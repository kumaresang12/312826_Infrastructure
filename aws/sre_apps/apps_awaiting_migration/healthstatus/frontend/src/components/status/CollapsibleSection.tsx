import { useState } from "react";

interface Props {
  title: string;
  summary: string;
  defaultCollapsed?: boolean;
  children: React.ReactNode;
  accentColor?: string;
  dotColor?: string;
}

export default function CollapsibleSection({
  title,
  summary,
  defaultCollapsed = true,
  children,
  accentColor,
  dotColor,
}: Props) {
  const [collapsed, setCollapsed] = useState(defaultCollapsed);

  return (
    <div className="card overflow-hidden">
      <button
        onClick={() => setCollapsed(!collapsed)}
        className="w-full flex items-center justify-between px-5 py-4 hover:bg-gray-50/40 transition-colors text-left"
      >
        <div className="flex items-center gap-2.5 min-w-0">
          <svg
            className={`w-3 h-3 text-gray-300 transition-transform ${collapsed ? "" : "rotate-90"}`}
            fill="currentColor"
            viewBox="0 0 20 20"
          >
            <path fillRule="evenodd" d="M7.21 14.77a.75.75 0 01.02-1.06L11.168 10 7.23 6.29a.75.75 0 111.04-1.08l4.5 4.25a.75.75 0 010 1.08l-4.5 4.25a.75.75 0 01-1.06-.02z" clipRule="evenodd" />
          </svg>
          {dotColor && (
            <span className={`w-2 h-2 rounded-full shrink-0 ${dotColor}`} aria-hidden="true" />
          )}
          <h3 className="font-semibold text-navy text-[13px]">{title}</h3>
        </div>
        <span className={`text-xs font-medium ${accentColor || "text-gray-400"} whitespace-nowrap ml-3`}>
          {summary}
        </span>
      </button>
      {!collapsed && (
        <div className="px-5 pb-5 pt-1 border-t border-gray-50">
          {children}
        </div>
      )}
    </div>
  );
}
