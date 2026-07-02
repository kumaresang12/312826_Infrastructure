# ALB Configuration
variable "name" {
  description = "Name of the Application Load Balancer"
  type        = string
}

variable "internal" {
  description = "Whether the load balancer is internal or internet-facing"
  type        = bool
  default     = false
}

variable "vpc_id" {
  description = "ID of the VPC where the ALB will be created"
  type        = string
}

variable "vpc_cidr_block" {
  description = "CIDR block of the VPC for egress traffic rules"
  type        = string
}

variable "subnet_ids" {
  description = "List of subnet IDs for the ALB"
  type        = list(string)
}

variable "security_group_ids" {
  description = "List of security group IDs to attach to the ALB"
  type        = list(string)
  default     = []
}

variable "create_security_group" {
  description = "Whether to create a security group for the ALB"
  type        = bool
  default     = true
}

variable "security_group_name" {
  description = "Name of the security group to create for the ALB"
  type        = string
  default     = null
}

variable "security_group_description" {
  description = "Description of the security group"
  type        = string
  default     = "Security group for Application Load Balancer"
}

variable "ingress_cidr_blocks" {
  description = "List of CIDR blocks to allow ingress traffic from"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# SSL/TLS Configuration
variable "certificate_arn" {
  description = "ARN of the SSL certificate to use for HTTPS listener"
  type        = string
}

variable "ssl_policy" {
  description = "SSL policy for HTTPS listener"
  type        = string
  default     = "ELBSecurityPolicy-TLS-1-2-2017-01"
}

# Access Logs Configuration
variable "enable_access_logs" {
  description = "Whether to enable access logs for the ALB"
  type        = bool
  default     = false
}

variable "access_logs_bucket" {
  description = "S3 bucket name for access logs"
  type        = string
  default     = ""
}

variable "access_logs_prefix" {
  description = "S3 bucket prefix for access logs"
  type        = string
  default     = ""
}

# Other Configuration
variable "idle_timeout" {
  description = "Time in seconds that the connection is allowed to be idle"
  type        = number
  default     = 900
}

variable "enable_deletion_protection" {
  description = "Whether to enable deletion protection for the ALB"
  type        = bool
  default     = false
}

variable "enable_http2" {
  description = "Whether to enable HTTP/2"
  type        = bool
  default     = true
}

variable "drop_invalid_header_fields" {
  description = "Whether to drop invalid header fields (recommended: true to prevent HTTP request smuggling)"
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "airid" {
  description = "Accenture AIR ID for cost allocation tagging"
  type        = string
  default     = "312826"
}

# =============================================================================
# Security Headers Configuration
# =============================================================================
# These headers are applied to ALL ALB responses (2XX, 3XX, 4XX, 5XX).
# They guide the browser in enforcing security controls and mitigating risks
# such as XSS, clickjacking, and data leakage.
#
# Note: Referrer-Policy and Cache-Control are NOT supported as native ALB
# listener attributes. These must be configured at the NGINX/application layer.
# =============================================================================

variable "strict_transport_security_header" {
  description = "Value for the Strict-Transport-Security header (HSTS)"
  type        = string
  default     = "max-age=31536000; includeSubDomains; preload"
}

variable "x_content_type_options_header" {
  description = "Value for the X-Content-Type-Options header. Only valid value is 'nosniff'"
  type        = string
  default     = "nosniff"
}

variable "x_frame_options_header" {
  description = "Value for the X-Frame-Options header. Valid values: DENY, SAMEORIGIN, or ALLOW-FROM https://example.com"
  type        = string
  default     = "SAMEORIGIN"
}

variable "content_security_policy_header" {
  description = "Value for the Content-Security-Policy header. This baseline is intentionally permissive to avoid breaking UIs. Applications should override with stricter policies via NGINX annotations or app-level config."
  type        = string
  default     = "default-src 'self' 'unsafe-inline' 'unsafe-eval'; script-src 'self' 'unsafe-inline' 'unsafe-eval' https://js-cdn.dynatrace.com; img-src * data: blob:; font-src * data:; connect-src *; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; frame-src 'self' blob: https://view.officeapps.live.com https://docs.google.com https://www.youtube.com; worker-src 'self' blob:; frame-ancestors 'self'"
}

variable "server_header_enabled" {
  description = "Whether to include the Server header in responses. Set to false to suppress server identity."
  type        = bool
  default     = false
}

# =============================================================================
# WAF Configuration
# =============================================================================

variable "enable_waf" {
  description = "Enable AWS WAF in monitoring (count-only) mode"
  type        = bool
  default     = false
}

variable "waf_log_retention_days" {
  description = "CloudWatch log retention for WAF logs in days"
  type        = number
  default     = 30
}

variable "waf_allowed_hostnames" {
  description = "Explicit list of allowed hostnames (e.g. [\"devops03.riai.accenture.com\", \"devops03-minio.riai.accenture.com\"]). When non-empty and enable_waf is true, a blocking WAF rule is added at priority 0 that rejects any request whose Host header does not match one of these values. No wildcards — each entry must be an exact hostname."
  type        = list(string)
  default     = []
}
