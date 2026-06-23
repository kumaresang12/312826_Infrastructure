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
# Canvas backend — RBAC to allow Job creation in agent-builds namespace
# =============================================================================

variable "canvas_namespace" {
  description = "Kubernetes namespace where the Canvas backend runs"
  type        = string
  default     = "canvas"
}

variable "canvas_service_account" {
  description = "Kubernetes ServiceAccount name of the Canvas backend"
  type        = string
  default     = "canvas-backend"
}

# =============================================================================
# Tags
# =============================================================================

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
