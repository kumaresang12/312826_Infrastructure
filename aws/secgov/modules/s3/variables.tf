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
  description = "Kubernetes ServiceAccount name that will assume the IRSA role. Created and managed by this module — do not recreate it in application manifests."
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
# S3 Configuration
# =============================================================================

variable "force_destroy" {
  description = "Whether to force-delete the bucket even if it contains objects. Keep false in production; set true only for ephemeral environments. NOTE: tofu destroy will fail if the bucket is non-empty and this is false."
  type        = bool
  default     = false
}

variable "kms_key_arn" {
  description = "ARN of a customer-managed KMS key for SSE-KMS encryption. Leave empty to use the AWS managed key (aws/s3)."
  type        = string
  default     = ""
}

variable "access_logging_bucket" {
  description = "Name of an existing S3 bucket to receive access logs. Leave empty to skip access logging configuration."
  type        = string
  default     = ""
}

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

variable "abort_incomplete_upload_days" {
  description = "Days after which incomplete multipart uploads are aborted"
  type        = number
  default     = 7
}

# =============================================================================
# Tagging
# =============================================================================

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}