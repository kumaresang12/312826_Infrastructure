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
  description = "Interval in seconds for the persistence sidecar to snapshot the OPA Data API state to the S3-mounted volume"
  type        = number
  default     = 30
}



variable "opa_policy_version" {
  description = "OPA policy version (e.g., v1, v2)"
  type        = string
  default     = "v1"
}

variable "opa_semantic_version" {
  description = "OPA bundle semantic version (e.g., 0.0.1-alpha)"
  type        = string
  default     = "0.0.1-alpha"
}

variable "opa_revision" {
  description = "Git revision (short SHA) of the policies repository"
  type        = string
  default     = "unknown"
}

variable "opa_github_run_id" {
  description = "GitHub Actions run ID that built this bundle"
  type        = string
  default     = "manual"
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
# Example: https://devops03.app-coe.com/opa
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
# OPA Policies S3 Sync
# =============================================================================

variable "sync_opa_policies_s3" {
  description = "Whether to sync OPA policy files from the policies repository to S3 during deployment. Default true for fresh deployments; set false to skip on redeployments."
  type        = bool
  default     = true
}