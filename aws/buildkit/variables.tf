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
# BuildKit Configuration
# =============================================================================

variable "buildkit_namespace" {
  description = "Kubernetes namespace for BuildKit agent-build jobs"
  type        = string
  default     = "agent-builds"
}

variable "buildkit_service_account" {
  description = "Kubernetes ServiceAccount name for BuildKit job pods"
  type        = string
  default     = "buildkit"
}

# =============================================================================
# S3 + ECR — Build pipeline targets
# =============================================================================

variable "s3_build_bucket" {
  description = "S3 bucket containing agent source zips (builds_canvas_agent/ prefix)"
  type        = string
}

variable "ecr_repo_name" {
  description = "ECR repository name that BuildKit pushes built agent images to"
  type        = string
  default     = "reinvention-ai/agent-source-code"
}

# =============================================================================
# Job creator — RBAC to allow the triggering service to create Jobs
# =============================================================================

# =============================================================================
# TODO: Populate these once the build_agent_service K8s manifests are defined.
#
# These must match the namespace and ServiceAccount name declared in the
# build_agent_service application manifests — the same way `canvas-backend`
# in namespace `canvas` is the known identity for the Canvas backend service.
#
# Example (canvas pattern, for reference):
#   job_creator_namespace         = "canvas"
#   job_creator_service_account   = "canvas-backend"
#
# Until set, this module cannot be fully applied (these have no default).
# =============================================================================
variable "job_creator_namespace" {
  description = "Kubernetes namespace of the service that triggers BuildKit jobs (build_agent_service)"
  type        = string
}

variable "job_creator_service_account" {
  description = "Kubernetes ServiceAccount name of the service that triggers BuildKit jobs (build_agent_service)"
  type        = string
}

# =============================================================================
# Tags
# =============================================================================

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
