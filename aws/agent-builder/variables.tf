# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

# =============================================================================
# Agent Builder Configuration
# =============================================================================

variable "namespace" {
  description = "Kubernetes namespace for agent build jobs"
  type        = string
  default     = "agent-builds"
}

variable "service_account_name" {
  description = "Kubernetes ServiceAccount name for build job pods"
  type        = string
  default     = "agent-builder"
}

# =============================================================================
# S3 + ECR — Build pipeline targets
# =============================================================================

variable "ecr_repo_name" {
  description = "ECR repository name that build jobs push agent images to"
  type        = string
}

# =============================================================================
# Job creator — RBAC to allow the triggering service to create Jobs
# =============================================================================

# =============================================================================
# TODO: Populate these once the build_agent_service K8s manifests are defined.
#
# These must match the namespace and ServiceAccount name of the service that
# will trigger build jobs — the same way a backend service SA is the known
# identity for that application.
#
# Until set, this module cannot be fully applied (these have no default).
# =============================================================================
variable "job_creator_namespace" {
  description = "Kubernetes namespace of the service that triggers build jobs"
  type        = string
}

variable "job_creator_service_account" {
  description = "Kubernetes ServiceAccount name of the service that triggers build jobs"
  type        = string
}

# =============================================================================
# Tags
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging (e.g., common, tools, connectors)"
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owner team for resource tagging (e.g., SRE, PE)"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
