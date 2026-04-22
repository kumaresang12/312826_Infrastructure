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
  default     = "1.4.1"
}

variable "skip_cert_check" {
  description = "Skip TLS certificate validation"
  type        = bool
  default     = false
}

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
