# =============================================================================
# Variables
# =============================================================================

# -----------------------------------------------------------------------------
# Environment
# -----------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "environment_name" {
  description = "Environment name (e.g., devops18, dev01, demo01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

variable "client_id" {
  description = "Client identifier"
  type        = string
  default     = "RIAI"
}

variable "product" {
  description = "Product name"
  type        = string
  default     = "RIAI"
}

variable "owner" {
  description = "Owner of the resources"
  type        = string
  default     = "Platform"
}

variable "managed_by" {
  description = "Tool managing the resources"
  type        = string
  default     = "OpenTofu"
}

variable "eks_cluster_name" {
  description = "EKS cluster name (if empty, read from SSM)"
  type        = string
  default     = ""
}

variable "common_tags" {
  description = "Common tags applied to all resources"
  type        = map(string)
  default     = {}
}

variable "tags" {
  description = "Additional tags"
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Feature Flags
# -----------------------------------------------------------------------------

variable "enable_dynatrace" {
  description = "Enable Dynatrace operator deployment (Phase 1)"
  type        = bool
  default     = true
}

variable "enable_dynakube" {
  description = "Enable DynKube CR deployment (Phase 2 — requires operator deployed first)"
  type        = bool
  default     = false
}

variable "enable_rum_listener_rules" {
  description = "Enable RUM ALB listener rules (requires ALB in foundation)"
  type        = bool
  default     = false
}

variable "enable_s3_log_forwarder" {
  description = "Enable S3 log forwarder for ALB access logs"
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Dynatrace Credentials
# -----------------------------------------------------------------------------

variable "dynatrace_api_url" {
  description = "Dynatrace tenant API URL (e.g., https://<env-id>.live.dynatrace.com/api)"
  type        = string
  default     = ""

  validation {
    condition     = !var.enable_dynatrace || var.dynatrace_api_url != ""
    error_message = "dynatrace_api_url must not be empty when enable_dynatrace is true."
  }
}

variable "dynatrace_api_token" {
  description = "Dynatrace API token"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_dynatrace || var.dynatrace_api_token != ""
    error_message = "dynatrace_api_token must not be empty when enable_dynatrace is true."
  }
}

variable "dynatrace_data_ingest_token" {
  description = "Dynatrace data ingest token"
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = !var.enable_dynatrace || var.dynatrace_data_ingest_token != ""
    error_message = "dynatrace_data_ingest_token must not be empty when enable_dynatrace is true."
  }
}

# -----------------------------------------------------------------------------
# Operator Configuration
# -----------------------------------------------------------------------------

variable "operator_chart_version" {
  description = "Dynatrace Operator Helm chart version"
  type        = string
  default     = "1.8.1"
}

# -----------------------------------------------------------------------------
# ActiveGate
# -----------------------------------------------------------------------------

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
    requests_memory = "4Gi"
    limits_cpu      = "2000m"
    limits_memory   = "4Gi"
  }
}

variable "activegate_replicas" {
  description = "Number of ActiveGate replicas"
  type        = number
  default     = 3
}

# -----------------------------------------------------------------------------
# Telemetry Ingest
# -----------------------------------------------------------------------------

variable "enable_telemetry_ingest" {
  description = "Enable telemetry ingest (OTLP, Jaeger, StatsD, Zipkin)"
  type        = bool
  default     = true
}

variable "telemetry_ingest_protocols" {
  description = "Protocols to enable for telemetry ingest"
  type        = list(string)
  default     = ["jaeger", "otlp", "statsd", "zipkin"]
}

# -----------------------------------------------------------------------------
# OTel Collector
# -----------------------------------------------------------------------------

variable "enable_otel_collector" {
  description = "Enable Dynatrace OTel collector"
  type        = bool
  default     = true
}

variable "otel_collector_image" {
  description = "Dynatrace OTel collector image"
  type = object({
    repository = string
    tag        = string
  })
  default = {
    repository = "public.ecr.aws/dynatrace/dynatrace-otel-collector"
    tag        = "0.49.0"
  }
}

# -----------------------------------------------------------------------------
# Log Monitoring
# -----------------------------------------------------------------------------

variable "enable_log_monitoring" {
  description = "Enable Dynatrace log monitoring"
  type        = bool
  default     = true
}

variable "log_monitoring_image" {
  description = "Dynatrace log monitoring image"
  type = object({
    repository = string
    tag        = string
  })
  default = {
    repository = "public.ecr.aws/dynatrace/dynatrace-logmodule"
    tag        = "1.335.58.20260423-145051"
  }
}

# -----------------------------------------------------------------------------
# S3 Log Forwarder
# -----------------------------------------------------------------------------

variable "s3_forwarder_image_tag" {
  description = "Image tag for the dynatrace-aws-s3-log-forwarder container in ECR"
  type        = string
  default     = "v0.6.7-x86_64"
}

variable "s3_forwarder_memory_size" {
  description = "Memory size in MB for the S3 log forwarder Lambda"
  type        = number
  default     = 256
}

variable "s3_forwarder_max_concurrency" {
  description = "Maximum concurrent Lambda executions for the S3 log forwarder"
  type        = number
  default     = 10
}
