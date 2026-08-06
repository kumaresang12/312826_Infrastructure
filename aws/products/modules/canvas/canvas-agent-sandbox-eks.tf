# =============================================================================
# Canvas Agent Sandbox — Dedicated EKS Cluster (optional)
# =============================================================================
# Provisions a dedicated EKS cluster for agent sandbox workloads.
# Gated by var.enable_agent_sandbox_eks — disabled by default.
#
# When disabled, the agent sandbox substrate (canvas-agent-sandbox-substrate.tf)
# defaults to the primary cluster. The output below signals which cluster
# the substrate should target.
#
# When enabled (future work), this file will provision:
#   * EKS cluster (control plane, node groups or Fargate-only)
#   * Fargate profiles for the agents namespace
#   * IAM access entries (Admin, Developer, GitHub Actions roles)
#   * SSM outputs for cluster name/endpoint (read by setup-eks-access action)
# =============================================================================

# -----------------------------------------------------------------------------
# Cluster target output
# When enable_agent_sandbox_eks = false, the sandbox targets the primary cluster.
# When enable_agent_sandbox_eks = true (future), substitute the dedicated cluster name.
# -----------------------------------------------------------------------------
variable "enable_agent_sandbox_eks" {
  description = "Enable a dedicated EKS cluster for agent sandbox workloads. When false, the agent sandbox substrate targets the primary cluster."
  type        = bool
  default     = false
}

locals {
  # Primary cluster name follows the convention established in foundation
  primary_eks_cluster_name = "${var.environment_name}-riai-eks"

  # Dedicated per-env agent cluster name (used when enable_agent_sandbox_eks = true)
  dedicated_eks_cluster_name = "${var.environment_name}-riai-agent-eks"

  # Resolved target cluster — override > dedicated > primary
  agent_sandbox_eks_cluster_name = (
    var.agent_sandbox_cluster_name_override != "" ? var.agent_sandbox_cluster_name_override :
    var.enable_agent_sandbox_eks ? local.dedicated_eks_cluster_name :
    local.primary_eks_cluster_name
  )
}
