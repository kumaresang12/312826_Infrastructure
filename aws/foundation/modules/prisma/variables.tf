# =============================================================================
# Prisma Cloud Defender Module - Variables
# =============================================================================

variable "enable_prisma_defender" {
  description = "Enable Prisma Cloud Defender deployment"
  type        = bool
  default     = true
}

variable "namespace" {
  description = "Kubernetes namespace for Twistlock/Prisma Defender"
  type        = string
  default     = "twistlock"
}

variable "create_namespace" {
  description = "Create the namespace if it doesn't exist"
  type        = bool
  default     = true
}

# =============================================================================
# Prisma Cloud Credentials (Secrets)
# =============================================================================

variable "service_parameter" {
  description = "Prisma Cloud service parameter (base64 encoded)"
  type        = string
  sensitive   = true
}

variable "defender_ca_pem" {
  description = "Defender CA certificate (base64 encoded)"
  type        = string
  sensitive   = true
}

variable "defender_client_cert_pem" {
  description = "Defender client certificate (base64 encoded)"
  type        = string
  sensitive   = true
}

variable "defender_client_key_pem" {
  description = "Defender client key (base64 encoded, encrypted)"
  type        = string
  sensitive   = true
}

variable "admission_cert_pem" {
  description = "Admission controller certificate (base64 encoded)"
  type        = string
  sensitive   = true
}

variable "admission_key_pem" {
  description = "Admission controller key (base64 encoded, encrypted)"
  type        = string
  sensitive   = true
}

# =============================================================================
# Defender Configuration
# =============================================================================

variable "defender_image" {
  description = "Prisma Defender container image"
  type        = string
  default     = "registry-auth.twistlock.com/tw_wvjork21lk0paotk3dd2sdrh0giah0v0/twistlock/defender:defender_34_03_138"
}

variable "ws_address" {
  description = "WebSocket address for Prisma Cloud console"
  type        = string
  default     = "wss://us-west1.cloud.twistlock.com:443"
}

variable "defender_cluster_id" {
  description = "Unique cluster ID for the Defender"
  type        = string
  default     = "3ba55be7-266c-429e-d465-5b57a15e4b0f"
}

variable "install_bundle" {
  description = "Installation bundle for Defender (base64 encoded JSON)"
  type        = string
  default     = "eyJzZWNyZXRzIjp7fSwiZ2xvYmFsUHJveHlPcHQiOnsiaHR0cFByb3h5IjoiIiwibm9Qcm94eSI6IiIsImNhIjoiIiwidXNlciI6IiIsInBhc3N3b3JkIjp7ImVuY3J5cHRlZCI6IiJ9fSwiY3VzdG9tZXJJRCI6InVzLTQtMTYxMDU2MzcyIiwiYXBpS2V5IjoiOXEzdFgzYUxFb0RYM01WeFlqczJUWGZPTjJGeis4ajIrMENNM0RVZFhrdHJubnFUc3BqdlBvL2NpM2pONytUR0tHWUZCK2NCVTFSdTNWT2l4eEFJcHc9PSIsIm1pY3Jvc2VnQ29tcGF0aWJsZSI6ZmFsc2V9"
}

# =============================================================================
# Resource Limits
# =============================================================================

variable "defender_cpu_limit" {
  description = "CPU limit for Defender container"
  type        = string
  default     = "900m"
}

variable "defender_memory_limit" {
  description = "Memory limit for Defender container"
  type        = string
  default     = "512Mi"
}

variable "defender_cpu_request" {
  description = "CPU request for Defender container"
  type        = string
  default     = "256m"
}

# =============================================================================
# Feature Flags
# =============================================================================

variable "monitor_service_accounts" {
  description = "Enable service account monitoring"
  type        = bool
  default     = true
}

variable "monitor_istio" {
  description = "Enable Istio monitoring"
  type        = bool
  default     = false
}

variable "collect_pod_labels" {
  description = "Collect pod labels"
  type        = bool
  default     = false
}

variable "host_custom_compliance_enabled" {
  description = "Enable host custom compliance checks"
  type        = bool
  default     = true
}

variable "cloud_hostname_enabled" {
  description = "Enable cloud hostname resolution"
  type        = bool
  default     = true
}

variable "fips_enabled" {
  description = "Enable FIPS mode"
  type        = bool
  default     = false
}

variable "nftables_enabled" {
  description = "Enable nftables support"
  type        = bool
  default     = true
}
