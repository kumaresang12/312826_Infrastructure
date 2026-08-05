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
