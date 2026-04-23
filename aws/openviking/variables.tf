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

# Note: eks_cluster_name is now read from SSM via ssm-inputs.tf
# The variable below is kept for backward compatibility but deprecated
variable "eks_cluster_name" {
  description = "DEPRECATED: EKS Cluster name - now read from SSM. Keep empty to use SSM."
  type        = string
  default     = ""
}

# =============================================================================
# OpenViking Configuration
# =============================================================================

variable "openviking_namespace" {
  description = "Kubernetes namespace for OpenViking"
  type        = string
  default     = "openviking"
}

variable "openviking_release_name" {
  description = "Helm release name for OpenViking"
  type        = string
  default     = "openviking"
}

variable "openviking_version" {
  description = "OpenViking version/tag to deploy (e.g., v0.3.10)"
  type        = string
  default     = "v0.3.10"
}

variable "openviking_chart_path" {
  description = "Path to the OpenViking Helm chart (cloned by workflow)"
  type        = string
  default     = ""  # Set by workflow after cloning repo
}

variable "openviking_image_repository" {
  description = "OpenViking container image repository"
  type        = string
  default     = "ghcr.io/volcengine/openviking"
}

variable "openviking_image_tag" {
  description = "OpenViking container image tag (defaults to chart appVersion)"
  type        = string
  default     = ""
}

variable "openviking_image_pull_policy" {
  description = "Image pull policy for OpenViking"
  type        = string
  default     = "IfNotPresent"
}

# =============================================================================
# OpenViking Service Configuration
# =============================================================================

variable "openviking_service_type" {
  description = "Kubernetes service type for OpenViking (LoadBalancer, NodePort, ClusterIP)"
  type        = string
  default     = "ClusterIP"
}

variable "openviking_service_port" {
  description = "OpenViking service port"
  type        = number
  default     = 1933
}

variable "replica_count" {
  description = "Number of OpenViking replicas"
  type        = number
  default     = 1
}

# =============================================================================
# OpenViking Resource Configuration
# =============================================================================

variable "cpu_request" {
  description = "CPU request for OpenViking"
  type        = string
  default     = "500m"
}

variable "cpu_limit" {
  description = "CPU limit for OpenViking"
  type        = string
  default     = "2"
}

variable "memory_request" {
  description = "Memory request for OpenViking"
  type        = string
  default     = "1Gi"
}

variable "memory_limit" {
  description = "Memory limit for OpenViking"
  type        = string
  default     = "4Gi"
}

# =============================================================================
# Persistence Configuration (RocksDB)
# =============================================================================

variable "persistence_enabled" {
  description = "Enable persistent storage for RocksDB data"
  type        = bool
  default     = true
}

variable "persistence_size" {
  description = "Size of the PVC for RocksDB data"
  type        = string
  default     = "20Gi"
}

variable "persistence_storage_class" {
  description = "Storage class for OpenViking PVC (empty string uses default)"
  type        = string
  default     = ""
}

# =============================================================================
# Storage Class Configuration
# =============================================================================

variable "storage_class_name" {
  description = "Name of the storage class for OpenViking PVC (uses existing cluster storage class)"
  type        = string
  default     = "ebs-gp3-sc"
}

# =============================================================================
# Ingress Configuration
# =============================================================================

variable "ingress_enabled" {
  description = "Enable ingress for OpenViking"
  type        = bool
  default     = false
}

variable "ingress_class_name" {
  description = "Ingress class name"
  type        = string
  default     = "nginx"
}

variable "ingress_host" {
  description = "Ingress hostname for OpenViking"
  type        = string
  default     = ""
}

variable "ingress_tls_enabled" {
  description = "Enable TLS for ingress"
  type        = bool
  default     = false
}

variable "ingress_tls_secret_name" {
  description = "TLS secret name for ingress"
  type        = string
  default     = ""
}

# =============================================================================
# API Keys Configuration
# =============================================================================

variable "root_api_key" {
  description = "Root API key for OpenViking server (required when binding to 0.0.0.0)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "embedding_api_key" {
  description = "API key for embedding service (e.g., Volcengine)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "vlm_api_key" {
  description = "API key for VLM service (e.g., Volcengine)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "use_secrets_from_ssm" {
  description = "Read API keys from SSM Parameter Store instead of variables"
  type        = bool
  default     = false
}

# =============================================================================
# Extra Environment Variables
# =============================================================================

variable "extra_env" {
  description = "Additional environment variables for OpenViking"
  type        = list(object({
    name  = string
    value = string
  }))
  default = []
}

variable "extra_env_from_secrets" {
  description = "Additional environment variables from Kubernetes secrets"
  type        = list(object({
    name       = string
    secret_name = string
    secret_key  = string
  }))
  default = []
}

# =============================================================================
# ALB Integration (optional)
# =============================================================================

variable "enable_alb_integration" {
  description = "Enable ALB integration for OpenViking service"
  type        = bool
  default     = false
}

variable "alb_https_listener_arn" {
  description = "ARN of the ALB HTTPS listener to add the OpenViking rule"
  type        = string
  default     = ""
}

variable "autoscaling_group_name" {
  description = "Name of the EKS node group autoscaling group for target group attachment"
  type        = string
  default     = ""
}

variable "vpc_id" {
  description = "VPC ID where the target group will be created"
  type        = string
  default     = ""
}

variable "alb_listener_rule_priority" {
  description = "Priority for the OpenViking ALB listener rule"
  type        = number
  default     = 130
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
# These variables enable dynamic URL construction for OpenViking.
# URLs are derived using the pattern: https://{environment_name}.{domain_name}/openviking
# Example: https://devops03.app-coe.com/openviking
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
