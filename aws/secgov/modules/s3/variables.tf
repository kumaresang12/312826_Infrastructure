# =============================================================================
# S3 + IRSA Sub-Module Variables
# =============================================================================

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
  type        = string
}

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "aws_region" {
  description = "AWS region"
  type        = string
}

# =============================================================================
# IRSA / EKS Configuration
# =============================================================================

variable "eks_oidc_provider_arn" {
  description = "EKS OIDC provider ARN for IRSA trust policy"
  type        = string
}

variable "eks_oidc_provider_url" {
  description = "EKS OIDC provider URL for IRSA trust policy"
  type        = string
}

variable "service_account_name" {
  description = "Kubernetes ServiceAccount name that will assume the IRSA role (created in application repo)"
  type        = string
  default     = "evidence-api-sa"
}

variable "secgov_namespace" {
  description = "Kubernetes namespace where the Evidence API runs"
  type        = string
  default     = "security-api"
}

variable "create_namespace" {
  description = "Whether to create the Kubernetes namespace. Set to false if it already exists."
  type        = bool
  default     = true
}

# =============================================================================
# S3 Lifecycle Configuration
# =============================================================================


variable "noncurrent_transition_days" {
  description = "Days before noncurrent versions transition to STANDARD_IA"
  type        = number
  default     = 30
}

variable "noncurrent_expiration_days" {
  description = "Days before noncurrent versions are permanently deleted"
  type        = number
  default     = 90
}

# =============================================================================
# Tagging
# =============================================================================

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}