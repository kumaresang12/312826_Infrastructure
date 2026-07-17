/**
 * Status display utilities using Reinvention.AI brand colors.
 */

import type { HealthStatus, LifecycleStatus } from "./types";

export const STATUS_LABELS: Record<HealthStatus, string> = {
  operational: "Operational",
  degraded: "Degraded",
  partial_outage: "Partial Outage",
  major_outage: "Major Outage",
  maintenance: "Maintenance",
  unknown: "Unknown",
};

// Using the brand color system from the real app CSS
export const STATUS_COLORS: Record<HealthStatus, { bg: string; text: string; dot: string; border: string }> = {
  operational: { bg: "bg-[#d1fae5]", text: "text-[#065f46]", dot: "bg-[#10b981]", border: "border-[#a7f3d0]" },
  degraded: { bg: "bg-[#fef3c7]", text: "text-[#92400e]", dot: "bg-[#f59e0b]", border: "border-[#fde68a]" },
  partial_outage: { bg: "bg-[#ffedd5]", text: "text-[#9a3412]", dot: "bg-[#f97316]", border: "border-[#fed7aa]" },
  major_outage: { bg: "bg-[#fee2e2]", text: "text-[#991b1b]", dot: "bg-[#ef4444]", border: "border-[#fecaca]" },
  maintenance: { bg: "bg-[#dbeafe]", text: "text-[#1e40af]", dot: "bg-[#3b82f6]", border: "border-[#bfdbfe]" },
  unknown: { bg: "bg-[#f5f8f8]", text: "text-[#74777a]", dot: "bg-[#9ca3af]", border: "border-[#dfe7e8]" },
};

export const LIFECYCLE_LABELS: Record<LifecycleStatus, string> = {
  in_use: "In Use",
  available: "Available",
  in_setup: "In Setup",
  planned: "Planned",
  decommissioned: "Decommissioned",
  needs_review: "Needs Review",
};

export function getStatusLabel(status: HealthStatus): string {
  return STATUS_LABELS[status] || status;
}

export function getStatusColors(status: HealthStatus) {
  return STATUS_COLORS[status] || STATUS_COLORS.unknown;
}
