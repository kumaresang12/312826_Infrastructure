import { useState, useMemo } from "react";
import type { Tier, Environment, EnvironmentHealth, HealthStatus } from "../../lib/types";
import EnvironmentCard from "./EnvironmentCard";

interface Props {
  tier: Tier;
  environments: Environment[];
  environmentHealth: EnvironmentHealth[];
  onEnvClick: (env: Environment) => void;
}

/** Returns the worst status dot color for a set of environment health entries. */
function getWorstStatusDot(healthEntries: EnvironmentHealth[]): string {
  if (healthEntries.length === 0) return "bg-gray-400";

  const severityOrder: HealthStatus[] = [
    "major_outage",
    "partial_outage",
    "degraded",
    "maintenance",
    "unknown",
    "operational",
  ];

  let worstIndex = severityOrder.length - 1;
  for (const h of healthEntries) {
    const idx = severityOrder.indexOf(h.effectiveStatus);
    if (idx >= 0 && idx < worstIndex) worstIndex = idx;
  }

  const DOT_COLORS: Record<string, string> = {
    major_outage: "bg-[#ef4444]",
    partial_outage: "bg-[#f97316]",
    degraded: "bg-[#f59e0b]",
    maintenance: "bg-[#3b82f6]",
    unknown: "bg-gray-400",
    operational: "bg-[#10b981]",
  };

  return DOT_COLORS[severityOrder[worstIndex]] || "bg-gray-400";
}

export default function TierSection({ tier, environments, environmentHealth, onEnvClick }: Props) {
  const [collapsed, setCollapsed] = useState(tier.collapsedByDefault);

  const tierEnvs = environments
    .filter((e) => tier.environmentIds.includes(e.id))
    .sort((a, b) => a.displayOrder - b.displayOrder);

  const tierHealth = useMemo(() => {
    const envIds = new Set(tierEnvs.map((e) => e.id));
    return environmentHealth.filter((h) => envIds.has(h.environmentId));
  }, [tierEnvs, environmentHealth]);

  const dotColor = useMemo(() => getWorstStatusDot(tierHealth), [tierHealth]);

  if (tierEnvs.length === 0) return null;

  return (
    <div className="rounded-lg overflow-hidden">
      <button
        onClick={() => setCollapsed(!collapsed)}
        className="w-full flex items-center justify-between px-3 py-2.5 hover:bg-gray-50 transition-colors rounded-lg"
      >
        <div className="flex items-center gap-2">
          <svg
            className={`w-2.5 h-2.5 text-gray-300 transition-transform ${collapsed ? "" : "rotate-90"}`}
            fill="currentColor"
            viewBox="0 0 20 20"
          >
            <path fillRule="evenodd" d="M7.21 14.77a.75.75 0 01.02-1.06L11.168 10 7.23 6.29a.75.75 0 111.04-1.08l4.5 4.25a.75.75 0 010 1.08l-4.5 4.25a.75.75 0 01-1.06-.02z" clipRule="evenodd" />
          </svg>
          <span className={`w-2 h-2 rounded-full shrink-0 ${dotColor}`} aria-hidden="true" />
          <h4 className="font-medium text-navy text-xs">{tier.name}</h4>
          <span className="text-[11px] text-gray-300">({tierEnvs.length})</span>
        </div>
      </button>

      {!collapsed && (
        <div className="pt-1 pb-2 grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-2.5">
          {tierEnvs.map((env) => {
            const health = environmentHealth.find(
              (h) => h.environmentId === env.id
            );
            return (
              <EnvironmentCard
                key={env.id}
                environment={env}
                health={health}
                onClick={() => onEnvClick(env)}
              />
            );
          })}
        </div>
      )}
    </div>
  );
}
