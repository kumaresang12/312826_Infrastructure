import type { Tier, Environment, EnvironmentHealth, HealthStatus } from "../../lib/types";
import { getStatusLabel, getStatusColors } from "../../lib/status";

interface Props {
  tiers: Tier[];
  environments: Environment[];
  environmentHealth: EnvironmentHealth[];
  activeTiers?: string[];
  onTierClick?: (tierName: string) => void;
}

const SEVERITY_ORDER: HealthStatus[] = [
  "operational", "unknown", "maintenance", "degraded", "partial_outage", "major_outage",
];

function getWorstStatus(statuses: HealthStatus[]): HealthStatus {
  let worstIdx = -1;
  for (const s of statuses) {
    const idx = SEVERITY_ORDER.indexOf(s);
    if (idx > worstIdx) worstIdx = idx;
  }
  return worstIdx >= 0 ? SEVERITY_ORDER[worstIdx] : "unknown";
}

function getTierSummary(
  tier: Tier,
  environments: Environment[],
  environmentHealth: EnvironmentHealth[]
): { status: HealthStatus; message: string } {
  const tierEnvs = environments.filter((e) => tier.environmentIds.includes(e.id));
  const healthRecords = tierEnvs
    .map((e) => environmentHealth.find((h) => h.environmentId === e.id))
    .filter(Boolean) as EnvironmentHealth[];

  if (healthRecords.length === 0) return { status: "unknown", message: "No health data" };

  // Exclude planned/in_setup/needs_review envs from health assessment
  const activeEnvIds = tierEnvs
    .filter((e) => !["planned", "in_setup", "needs_review"].includes(e.lifecycleStatus))
    .map((e) => e.id);
  const activeHealthRecords = healthRecords.filter((h) => activeEnvIds.includes(h.environmentId));

  if (activeHealthRecords.length === 0) {
    // All environments in this tier are not yet active
    return { status: "unknown", message: `${tierEnvs.length} environment${tierEnvs.length !== 1 ? "s" : ""} not yet active` };
  }

  const statuses = activeHealthRecords.map((h) => h.effectiveStatus);
  const worst = getWorstStatus(statuses);

  if (worst === "operational") {
    return { status: "operational", message: "All systems operational" };
  }

  // Find which environments have actual issues (not just unknown from missing data)
  const issueEnvs = activeHealthRecords.filter(
    (h) => h.effectiveStatus !== "operational" && h.effectiveStatus !== "unknown"
  );

  if (issueEnvs.length === 0) {
    // Worst is "unknown" but only because of missing check data, not a real issue
    return { status: "operational", message: `${activeHealthRecords.length} active, monitoring pending` };
  }

  // Build a descriptive message
  const envNames = issueEnvs
    .map((h) => {
      const env = environments.find((e) => e.id === h.environmentId);
      return env?.displayName || h.environmentId;
    })
    .slice(0, 2);

  const suffix = issueEnvs.length > 2 ? ` +${issueEnvs.length - 2} more` : "";
  const message = `${getStatusLabel(worst)} in ${envNames.join(", ")}${suffix}`;

  return { status: worst, message };
}

export default function TierStatusBar({ tiers, environments, environmentHealth, activeTiers, onTierClick }: Props) {
  return (
    <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
      {tiers.map((tier) => {
        const { status, message } = getTierSummary(tier, environments, environmentHealth);
        const colors = getStatusColors(status);
        const isActive = activeTiers && activeTiers.includes(tier.name);
        const isFilterMode = activeTiers && activeTiers.length > 0;
        return (
          <div
            key={tier.name}
            onClick={() => onTierClick?.(tier.name)}
            role={onTierClick ? "button" : undefined}
            tabIndex={onTierClick ? 0 : undefined}
            onKeyDown={onTierClick ? (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); onTierClick(tier.name); } } : undefined}
            className={`rounded-xl p-4 border transition-all ${
              onTierClick ? "cursor-pointer hover:shadow-md" : ""
            } ${
              isActive
                ? "border-brand-teal ring-2 ring-brand-teal/20 shadow-sm"
                : isFilterMode
                  ? `${colors.border} ${colors.bg} opacity-50`
                  : `${colors.border} ${colors.bg}`
            }`}
          >
            <div className="flex items-center gap-2 mb-1.5">
              <span className={`w-2 h-2 rounded-full ${colors.dot}`} />
              <span className="text-xs font-semibold text-navy tracking-wide">{tier.name}</span>
            </div>
            <p className={`text-[11px] ${colors.text} leading-snug`}>{message}</p>
          </div>
        );
      })}
    </div>
  );
}
