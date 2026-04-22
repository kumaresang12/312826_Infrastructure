# =============================================================================
# Common Variables
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name (e.g., devops03, demo01, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, performance, production)"
  type        = string
}

variable "client_id" {
  description = "Client identifier"
  type        = string
  default     = "riai"
}

variable "product" {
  description = "Product name"
  type        = string
  default     = "riai"
}

variable "owner" {
  description = "Owner tag value"
  type        = string
  default     = "RI.AI SRE Devops Team"
}

variable "managed_by" {
  description = "ManagedBy tag value"
  type        = string
  default     = "opentofu"
}

variable "tags" {
  description = "Additional tags to apply to resources"
  type        = map(string)
  default     = {}
}

variable "eks_cluster_name" {
  description = "EKS cluster name. If empty, resolved from SSM parameter store."
  type        = string
  default     = ""
}

# =============================================================================
# Dynatrace Operator
# =============================================================================

variable "dynatrace_namespace" {
  description = "Kubernetes namespace for Dynatrace"
  type        = string
  default     = "dynatrace"
}

variable "enable_dynatrace" {
  description = "Enable Dynatrace operator and DynKube deployment"
  type        = bool
  default     = false
}

variable "operator_chart_version" {
  description = "Dynatrace Operator Helm chart version"
  type        = string
  default     = "1.4.1"
}

# =============================================================================
# DynKube Configuration
# =============================================================================

variable "dynatrace_api_url" {
  description = "Dynatrace tenant API URL (e.g., https://<env-id>.live.dynatrace.com/api)"
  type        = string
}

variable "skip_cert_check" {
  description = "Skip TLS certificate validation. Set to false for production."
  type        = bool
  default     = false
}

variable "dynatrace_api_token" {
  description = "Dynatrace API token. Passed via -var from GitHub secret DYNATRACE_API_TOKEN."
  type        = string
  sensitive   = true
}

variable "dynatrace_data_ingest_token" {
  description = "Dynatrace data ingest token. Passed via -var from GitHub secret DYNATRACE_DATA_INGEST_TOKEN."
  type        = string
  sensitive   = true
}

# =============================================================================
# ActiveGate
# =============================================================================

variable "activegate_capabilities" {
  description = "ActiveGate capabilities to enable"
  type        = list(string)
  default     = ["routing", "kubernetes-monitoring", "dynatrace-api"]
}

variable "activegate_resources" {
  description = "Resource requests/limits for ActiveGate"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "500m"
    requests_memory = "6Gi"
    limits_cpu      = "1000m"
    limits_memory   = "6Gi"
  }
}

# =============================================================================
# OneAgent
# =============================================================================

variable "oneagent_tolerations" {
  description = "Tolerations for OneAgent DaemonSet"
  type = list(object({
    key      = string
    operator = string
    effect   = string
  }))
  default = [
    {
      key      = "node-role.kubernetes.io/master"
      operator = "Exists"
      effect   = "NoSchedule"
    },
    {
      key      = "node-role.kubernetes.io/control-plane"
      operator = "Exists"
      effect   = "NoSchedule"
    }
  ]
}

# =============================================================================
# Feature Toggles
# =============================================================================

variable "enable_log_monitoring" {
  description = "Enable Dynatrace log monitoring"
  type        = bool
  default     = true
}

variable "enable_metadata_enrichment" {
  description = "Enable metadata enrichment for traces and metrics"
  type        = bool
  default     = true
}
