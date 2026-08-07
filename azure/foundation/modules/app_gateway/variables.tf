# =============================================================================
# Foundation / Application Gateway submodule - Variables
# =============================================================================

variable "name" {
  type = string
}

variable "location" {
  type = string
}

variable "resource_group_name" {
  type = string
}

variable "subnet_id" {
  type        = string
  description = "GATEWAY subnet ID (dedicated to the Application Gateway)."
}

variable "public_ip_name" {
  type = string
}

variable "sku" {
  type    = string
  default = "Standard_v2"
}

variable "min_capacity" {
  type    = number
  default = 2
}

variable "max_capacity" {
  type    = number
  default = 10
}

variable "zones" {
  type    = list(string)
  default = ["1", "2", "3"]
}

variable "enable_waf" {
  type    = bool
  default = false
}

variable "waf_mode" {
  type    = string
  default = "Detection"
}

variable "ssl_policy_type" {
  type        = string
  default     = "Custom"
  description = "Application Gateway SSL policy type. 'Custom' (min protocol + cipher suites) or 'Predefined'. Must satisfy the azure-363-custom-ssl-policy deny rule."

  validation {
    condition     = contains(["Custom", "Predefined"], var.ssl_policy_type)
    error_message = "ssl_policy_type must be either 'Custom' or 'Predefined'."
  }
}

variable "ssl_policy_name" {
  type        = string
  default     = "AppGwSslPolicy20220101S"
  description = "Predefined SSL policy name (used only when ssl_policy_type = 'Predefined'). Policy allows AppGwSslPolicy20170401S or AppGwSslPolicy20220101S."
}

variable "ssl_min_protocol_version" {
  type        = string
  default     = "TLSv1_2"
  description = "Minimum TLS protocol version for the Custom SSL policy. Must be TLSv1_2 to satisfy the deny policy."
}

variable "ssl_cipher_suites" {
  type = list(string)
  default = [
    "TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384",
    "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256",
    "TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384",
    "TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256",
    "TLS_ECDHE_ECDSA_WITH_AES_256_CBC_SHA384",
    "TLS_ECDHE_ECDSA_WITH_AES_128_CBC_SHA256",
    "TLS_ECDHE_RSA_WITH_AES_256_CBC_SHA384",
    "TLS_ECDHE_RSA_WITH_AES_128_CBC_SHA256",
  ]
  description = "Approved cipher suites for the Custom SSL policy. Must exclude the weak suites banned by the azure-363-custom-ssl-policy deny rule (3DES / DHE_DSS / plain-SHA)."
}

variable "rewrite_rule_set_name" {
  type        = string
  default     = "security-response-headers"
  description = "Name of the rewrite rule set that injects security response headers (HSTS). AGIC ingresses reference it via the appgw.ingress.kubernetes.io/rewrite-rule-set annotation."
}

variable "hsts_header_value" {
  type        = string
  default     = "max-age=31536000; includeSubDomains"
  description = "Value for the Strict-Transport-Security (HSTS) response header. max-age must be >= 31536000 to satisfy the Accenture Application Security Standard."
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "enable_backend_https" {
  type        = bool
  default     = false
  description = "Enable backend end-to-end TLS (azure-362). Generates a self-signed backend certificate and installs its public half as a Trusted Root Certificate on the gateway so AGIC ingresses can set backend-protocol=https. Requires the app pods to serve TLS (e.g. via a sidecar mounting the published cert)."
}

variable "backend_trusted_root_cert_name" {
  type        = string
  default     = "backend-e2e-tls"
  description = "Name of the Trusted Root Certificate installed on the gateway. AGIC ingresses reference it via the appgw.ingress.kubernetes.io/appgw-trusted-root-certificate annotation."
}

variable "backend_cert_common_name" {
  type        = string
  default     = "backend.internal"
  description = "Common name / SAN of the self-signed backend certificate. Must match the appgw.ingress.kubernetes.io/backend-hostname annotation so App Gateway can validate the backend during the E2E TLS handshake."
}

variable "backend_cert_validity_hours" {
  type        = number
  default     = 87600
  description = "Validity period (hours) of the self-signed backend certificate. Default 10 years (long-lived internal backend trust; rotated by re-applying foundation)."
}
