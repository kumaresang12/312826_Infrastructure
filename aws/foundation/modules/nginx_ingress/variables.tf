# =============================================================================
# NGINX Ingress Controller Module - Variables
# =============================================================================

# -----------------------------------------------------------------------------
# Naming
# -----------------------------------------------------------------------------
variable "name_prefix" {
  description = "Prefix for resource naming (e.g., devops11-riai)"
  type        = string
}

# -----------------------------------------------------------------------------
# Helm Chart Configuration
# -----------------------------------------------------------------------------
variable "chart_version" {
  description = "Version of the ingress-nginx Helm chart"
  type        = string
  default     = "4.10.0"
}

variable "namespace" {
  description = "Kubernetes namespace for the NGINX Ingress Controller"
  type        = string
  default     = "ingress-nginx"
}

variable "ingress_class_name" {
  description = "IngressClass name that applications reference in their Ingress manifests"
  type        = string
  default     = "nginx"
}

# -----------------------------------------------------------------------------
# NodePort Configuration
# -----------------------------------------------------------------------------
variable "node_port_http" {
  description = "Fixed NodePort for HTTP traffic (must be in 30000-32767 range)"
  type        = number
  default     = 30080
}

variable "node_port_https" {
  description = "Fixed NodePort for HTTPS traffic (must be in 30000-32767 range)"
  type        = number
  default     = 30443
}

# -----------------------------------------------------------------------------
# ALB Integration
# -----------------------------------------------------------------------------
variable "alb_https_listener_arn" {
  description = "ARN of the ALB HTTPS listener to attach the /api/* rule"
  type        = string
}

variable "alb_listener_rule_priority" {
  description = "Priority for the ALB listener rule (lower = higher priority, must be unique)"
  type        = number
  default     = 100
}

variable "alb_path_patterns" {
  description = "Path patterns for the ALB listener rule"
  type        = list(string)
  default     = ["/api", "/api/*"]
}

variable "autoscaling_group_name" {
  description = "Name of the EKS node group autoscaling group (for target registration). Not used when Auto Mode is enabled."
  type        = string
  default     = null
}

variable "enable_auto_mode" {
  description = "Whether EKS Auto Mode is enabled. Changes target group type from instance to ip."
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Network
# -----------------------------------------------------------------------------
variable "vpc_id" {
  description = "VPC ID for the target group"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR block (used for proxy-real-ip-cidr so NGINX trusts X-Forwarded-For from ALB)"
  type        = string
}

# -----------------------------------------------------------------------------
# Controller Resources
# -----------------------------------------------------------------------------
variable "replica_count" {
  description = "Number of NGINX Ingress Controller replicas"
  type        = number
  default     = 2
}

variable "controller_requests_cpu" {
  description = "CPU request for the NGINX controller"
  type        = string
  default     = "100m"
}

variable "controller_requests_memory" {
  description = "Memory request for the NGINX controller"
  type        = string
  default     = "128Mi"
}

variable "controller_limits_cpu" {
  description = "CPU limit for the NGINX controller"
  type        = string
  default     = "500m"
}

variable "controller_limits_memory" {
  description = "Memory limit for the NGINX controller"
  type        = string
  default     = "256Mi"
}

# -----------------------------------------------------------------------------
# Autoscaling (HPA)
# -----------------------------------------------------------------------------
variable "hpa_enabled" {
  description = "Enable Horizontal Pod Autoscaler for NGINX Ingress Controller"
  type        = bool
  default     = false
}

variable "hpa_min_replicas" {
  description = "Minimum number of replicas for HPA"
  type        = number
  default     = 2
}

variable "hpa_max_replicas" {
  description = "Maximum number of replicas for HPA"
  type        = number
  default     = 10
}

variable "hpa_target_cpu" {
  description = "Target CPU utilization percentage for HPA"
  type        = number
  default     = 70
}

variable "hpa_target_memory" {
  description = "Target memory utilization percentage for HPA"
  type        = number
  default     = 80
}

# -----------------------------------------------------------------------------
# Tags
# -----------------------------------------------------------------------------
variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
