# =============================================================================
# Variables for Canvas IDE Submodule
# =============================================================================

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, dev01, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Type of environment (sandbox, development, production)"
  type        = string
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
}

# -----------------------------------------------------------------------------
# IRSA Configuration
# -----------------------------------------------------------------------------

variable "canvas_ide_namespace" {
  description = "Kubernetes namespace where the Canvas IDE backend runs"
  type        = string
  default     = "canvas-ide"
}

variable "canvas_ide_service_account_name" {
  description = "Kubernetes service account name for the Canvas IDE backend"
  type        = string
  default     = "canvas-ide-backend"
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
