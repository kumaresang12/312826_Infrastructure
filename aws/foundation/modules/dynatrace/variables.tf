# =============================================================================
# Dynatrace Submodule Variables
# =============================================================================

variable "enable_dynakube" {
  description = "Enable DynKube CR deployment (Phase 2 — requires operator to be deployed first)"
  type        = bool
  default     = false
}

variable "namespace" {
  description = "Kubernetes namespace for Dynatrace"
  type        = string
  default     = "dynatrace"
}

variable "dynakube_name" {
  description = "Name of the DynKube custom resource and tokens secret"
  type        = string
}

variable "dynatrace_api_url" {
  description = "Dynatrace tenant API URL (e.g., https://<env-id>.live.dynatrace.com/api)"
  type        = string
  default     = ""
}

variable "dynatrace_api_token" {
  description = "Dynatrace API token"
  type        = string
  sensitive   = true
  default     = ""
}

variable "dynatrace_data_ingest_token" {
  description = "Dynatrace data ingest token"
  type        = string
  sensitive   = true
  default     = ""
}

variable "operator_chart_version" {
  description = "Dynatrace Operator Helm chart version"
  type        = string
  default     = "1.8.1"
}

# -----------------------------------------------------------------------------
# ActiveGate (routing, debugging)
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
    tag        = "0.48.0"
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
# Namespace Injection (Opt-Out)
# -----------------------------------------------------------------------------

variable "dynatrace_injection_excluded_namespaces" {
  description = "Namespaces to exclude from Dynatrace OneAgent injection (opt-out model)"
  type        = list(string)
  default = [
    "amazon-cloudwatch",
    "cert-manager",
    "dynatrace",
    "external-dns",
    "knative-serving",
    "kourier-system",
    "kube-node-lease",
    "kube-public",
    "kube-system",
  ]
}

variable "environment_name" {
  description = "Environment name for Dynatrace host group tagging (e.g., dev01, prod01)"
  type        = string
}
