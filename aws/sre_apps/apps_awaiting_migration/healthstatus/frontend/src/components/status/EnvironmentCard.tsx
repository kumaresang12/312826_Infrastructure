import type { Environment, EnvironmentHealth, HealthStatus } from "../../lib/types";
import { getStatusLabel, getStatusColors, LIFECYCLE_LABELS } from "../../lib/status";

interface Props {
  environment: Environment;
  health?: EnvironmentHealth;
  onClick?: () => void;
}

export default function EnvironmentCard({ environment, health, onClick }: Props) {
  const effectiveStatus: HealthStatus = health?.effectiveStatus || "unknown";
  const colors = getStatusColors(effectiveStatus);
  const lifecycle = environment.lifecycleStatus;
  const isNotActive = lifecycle === "planned" || lifecycle === "in_setup" || lifecycle === "needs_review";

  return (
    <div
      onClick={onClick}
      role={onClick ? "button" : undefined}
      tabIndex={onClick ? 0 : undefined}
      onKeyDown={
        onClick
          ? (e) => {
              if (e.key === "Enter" || e.key === " ") {
                e.preventDefault();
                onClick();
              }
            }
          : undefined
      }
      className={`card-hover p-3.5 cursor-pointer ${
        isNotActive ? "border-dashed !border-gray-200 !bg-gray-50/30" : ""
      }`}
    >
    >
      <div className="flex items-start justify-between gap-2">
        <div className="min-w-0">
          <p className="text-[13px] font-medium text-navy truncate">
            {environment.displayName}
          </p>
          <p className="text-[11px] text-gray-400 truncate mt-0.5">
            {environment.purpose}
          </p>
        </div>
        <span className={`w-2 h-2 rounded-full shrink-0 mt-1.5 ${colors.dot}`} />
      </div>

      <div className="flex items-center gap-1.5 mt-2.5 flex-wrap">
        <span className={`badge ${colors.bg} ${colors.text}`}>
          {getStatusLabel(effectiveStatus)}
        </span>
        {isNotActive && (
          <span className="badge bg-sky-50 text-sky-600">
            {LIFECYCLE_LABELS[lifecycle] || lifecycle}
          </span>
        )}
      </div>

      {health?.manualOverrideActive && (
        <p className="text-[10px] text-amber-600 mt-1.5 font-medium">Override active</p>
      )}
    </div>
  );
}
