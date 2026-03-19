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

  validation {
    condition     = var.service_parameter != ""
    error_message = "service_parameter must not be empty. Provide Prisma Cloud service parameter from GitHub Secret or environment variable TF_VAR_prisma_defender_service_parameter."
  }
}

variable "defender_ca_pem" {
  description = "Defender CA certificate (base64 encoded)"
  type        = string
  sensitive   = true

  validation {
    condition     = var.defender_ca_pem != ""
    error_message = "defender_ca_pem must not be empty. Provide Defender CA certificate from GitHub Secret or environment variable TF_VAR_prisma_defender_ca_pem."
  }
}

  validation {
    condition     = var.defender_client_cert_pem != ""
    error_message = "defender_client_cert_pem must not be empty. Provide Defender client certificate from GitHub Secret or environment variable TF_VAR_prisma_defender_client_cert_pem."
  }

variable "defender_client_cert_pem" {
  description = "Defender client certificate (base64 encoded)"
  type        = string
  sensitive   = true
}

  validation {
    condition     = var.defender_client_key_pem != ""
    error_message = "defender_client_key_pem must not be empty. Provide Defender client key from GitHub Secret or environment variable TF_VAR_prisma_defender_client_key_pem."
  }


  validation {
    condition     = var.admission_cert_pem != ""
    error_message = "admission_cert_pem must not be empty. Provide admission controller certificate from GitHub Secret or environment variable TF_VAR_prisma_defender_admission_cert_pem."
  }
variable "defender_client_key_pem" {
  description = "Defender client key (base64 encoded, encrypted)"
  type        = string
  sensitive   = true
}


  validation {
    condition     = var.admission_key_pem != ""
    error_message = "admission_key_pem must not be empty. Provide admission controller key from GitHub Secret or environment variable TF_VAR_prisma_defender_admission_key_pem."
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

  validation {
    condition     = var.install_bundle != ""
    error_message = "install_bundle must not be empty. Provide installation bundle from GitHub Secret or environment variable TF_VAR_prisma_defender_install_bundle."
  }
  type        = string
  default     = "wss://us-west1.cloud.twistlock.com:443"
}

variable "defender_cluster_id" {
  description = "Unique cluster ID for the Defender"
  type        = string
  default     = "3ba55be7-266c-429e-d465-5b57a15e4b0f"
}

variable "install_bundle" {
  description = "Installation bundle for Defender (base64 encoded JSON from Prisma Cloud Console)"
  type        = string
  default     = ""
  sensitive   = true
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
