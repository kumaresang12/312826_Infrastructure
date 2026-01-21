# AWS Configuration

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment" {
  description = "Environment name (e.g., dev, staging, prod)"
  type        = string
}

variable "eks_cluster_name" {
  description = "EKS Cluster name"
  type        = string
}

# KEDA Configuration

variable "keda_namespace" {
  description = "Kubernetes namespace for KEDA"
  type        = string
  default     = "keda"
}

variable "keda_release_name" {
  description = "Helm release name for KEDA"
  type        = string
  default     = "keda"
}

variable "keda_chart_version" {
  description = "KEDA Helm chart version"
  type        = string
  default     = "2.17.0"
}

# KEDA Operator Configuration

variable "keda_operator_replica_count" {
  description = "Number of KEDA operator replicas"
  type        = number
  default     = 1
}

variable "keda_metrics_server_replica_count" {
  description = "Number of KEDA metrics server replicas"
  type        = number
  default     = 1
}

variable "keda_admission_webhooks_enabled" {
  description = "Enable KEDA admission webhooks"
  type        = bool
  default     = true
}

# Resource Limits

variable "keda_operator_resources" {
  description = "Resource limits for KEDA operator"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "100m"
    requests_memory = "128Mi"
    limits_cpu      = "1000m"
    limits_memory   = "512Mi"
  }
}

variable "keda_metrics_server_resources" {
  description = "Resource limits for KEDA metrics server"
  type = object({
    requests_cpu    = string
    requests_memory = string
    limits_cpu      = string
    limits_memory   = string
  })
  default = {
    requests_cpu    = "100m"
    requests_memory = "128Mi"
    limits_cpu      = "1000m"
    limits_memory   = "512Mi"
  }
}

# Logging Configuration

variable "keda_log_level" {
  description = "Log level for KEDA components (debug, info, error)"
  type        = string
  default     = "info"
}

# Tags

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}
