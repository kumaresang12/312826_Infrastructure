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

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging"
  type        = string
  default     = "secgov"
}

variable "owner" {
  description = "Owner team for resource tagging"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Feature Flags
# =============================================================================

variable "enable_s3" {
  description = "Enable S3 bucket + IRSA sub-module"
  type        = bool
  default     = true
}

variable "enable_keycloak_config" {
  description = "Enable reading Keycloak realm configuration from SSM and re-publishing it for the Evidence API. Requires the Keycloak pipeline to have been applied first."
  type        = bool
  default     = false
}

# =============================================================================
# SecGov / Evidence API Configuration
# =============================================================================

variable "secgov_namespace" {
  description = "Kubernetes namespace for the Evidence API"
  type        = string
  default     = "security-api"
}

variable "secgov_service_account_name" {
  description = "Kubernetes ServiceAccount name for Evidence API"
  type        = string
  default     = "evidence-api-sa"
}

variable "create_namespace" {
  description = "Whether to create the Kubernetes namespace for SecGov. Set to false if it already exists."
  type        = bool
  default     = true
}
