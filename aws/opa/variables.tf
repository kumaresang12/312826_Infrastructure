# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops18, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, test, performance, production)"
  type        = string
  default     = "sandbox"
}

# Note: eks_cluster_name is now read from SSM via ssm-inputs.tf
# The variable below is kept for backward compatibility but deprecated
variable "eks_cluster_name" {
  description = "DEPRECATED: EKS Cluster name - now read from SSM. Keep empty to use SSM."
  type        = string
  default     = ""
}

# =============================================================================
# OPA Configuration
# =============================================================================

variable "opa_namespace" {
  description = "Kubernetes namespace for OPA"
  type        = string
  default     = "opa"
}

variable "opa_sync_interval_seconds" {
  description = "Interval in seconds for the sidecar to poll S3 for bundle updates"
  type        = number
  default     = 60
}

variable "opa_persist_interval_seconds" {
  description = "Interval in seconds for the persistence sidecar to snapshot the OPA Data API state to the S3-mounted volume. Lower values reduce data loss on crash but increase S3 PutObject request costs (each cycle writes one file per data key)."
  type        = number
  default     = 5
}

variable "opa_s3_noncurrent_version_days" {
  description = "Days to retain non-current S3 object versions. The data-persistence sidecar writes every opa_persist_interval_seconds, so versions accumulate quickly. Set higher in production for a longer audit window."
  type        = number
  default     = 30
}

variable "opa_bearer_token" {
  description = "Optional: explicit OPA bearer token. If empty, a 64-character alphanumeric token is generated and stored in SSM."
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops18, pesb01)"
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
  description = "Team managing this infrastructure (optional, defaults to 'SRE IAC DevOps')"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Dynamic URL Configuration
# =============================================================================
# These variables enable dynamic URL construction for OPA.
# URLs are derived using the pattern: https://{environment_name}.{domain_name}/opa
# Example: https://devops18.app-coe.com/opa
# =============================================================================

variable "domain_name" {
  description = "Base domain name for URL construction. If not provided, reads from SSM."
  type        = string
  default     = ""
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}

# =============================================================================
# OPA Resource Configuration
# =============================================================================

variable "opa_requests_cpu" {
  description = "CPU request for OPA container"
  type        = string
  default     = "50m"
}

variable "opa_requests_memory" {
  description = "Memory request for OPA container"
  type        = string
  default     = "320Mi"
}

variable "opa_limits_cpu" {
  description = "CPU limit for OPA container"
  type        = string
  default     = "100m"
}

variable "opa_limits_memory" {
  description = "Memory limit for OPA container"
  type        = string
  default     = "384Mi"
}

# =============================================================================
# OPA Management Application (ALB Ingress)
# =============================================================================

variable "enable_opa_management" {
  description = "Whether to create ALB listener rules for OPA Management app"
  type        = bool
  default     = true
}

variable "opa_management_api_priority" {
  description = "ALB listener rule priority for OPA Management backend API"
  type        = number
  default     = 140
}

variable "opa_management_web_priority" {
  description = "ALB listener rule priority for OPA Management frontend web"
  type        = number
  default     = 141
}