# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

variable "eks_cluster_name" {
  description = "EKS Cluster name - if empty, read from SSM"
  type        = string
  default     = ""
}

variable "domain_name" {
  description = "Domain name for the environment (optional, passed by workflow)"
  type        = string
  default     = ""
}

# =============================================================================
# MinIO Configuration
# =============================================================================

variable "minio_namespace" {
  description = "Kubernetes namespace for MinIO"
  type        = string
  default     = "minio"
}

variable "minio_release_name" {
  description = "Helm release name for MinIO"
  type        = string
  default     = "minio"
}

variable "minio_chart_version" {
  description = "MinIO Helm chart version (empty string uses latest)"
  type        = string
  default     = ""
}

variable "minio_mode" {
  description = "MinIO deployment mode: standalone or distributed"
  type        = string
  default     = "standalone"
  validation {
    condition     = contains(["standalone", "distributed"], var.minio_mode)
    error_message = "minio_mode must be 'standalone' or 'distributed'"
  }
}

# =============================================================================
# MinIO Credentials
# =============================================================================

variable "minio_root_user" {
  description = "MinIO root user (admin username)"
  type        = string
  default     = "admin"
}

variable "minio_root_password" {
  description = "MinIO root password (if empty, a random password will be generated)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "store_credentials_in_ssm" {
  description = "Store MinIO credentials in SSM Parameter Store"
  type        = bool
  default     = true
}

# =============================================================================
# MinIO Service Account User Configuration
# =============================================================================
# A service account user is created with its own access key for S3 API access.
# This is more secure than using root credentials directly.
#
# Hierarchy:
#   Root User (admin)
#     └── Service Account User (minio_svc_user_name)
#           └── Access Key (minio_access_key_id)

variable "minio_svc_user_name" {
  description = "Name of the service account user (not the root user)"
  type        = string
  default     = "minio-svc"
}

variable "minio_svc_user_password" {
  description = "Password for the service account user (if empty, a random password will be generated)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "minio_svc_user_policy" {
  description = "Policy to assign to the service account user (readwrite, readonly, writeonly, consoleAdmin)"
  type        = string
  default     = "readwrite"
}

# =============================================================================
# MinIO Access Key Configuration (for the Service Account User)
# =============================================================================

variable "minio_access_key_id" {
  description = "Access Key ID for S3 API access (belongs to the service account user)"
  type        = string
  default     = "minio-svc-key"
}

variable "minio_access_key_secret" {
  description = "Access Key Secret for S3 API access (if empty, a random key will be generated)"
  type        = string
  default     = ""
  sensitive   = true
}

# =============================================================================
# MinIO Storage Configuration
# =============================================================================

variable "minio_storage_size" {
  description = "Storage size for MinIO PVC (e.g., 10Gi, 50Gi, 100Gi)"
  type        = string
  default     = "10Gi"
}

variable "minio_storage_class" {
  description = "Kubernetes storage class for MinIO PVC (empty uses default)"
  type        = string
  default     = ""
}

# =============================================================================
# MinIO Resource Configuration
# =============================================================================

variable "minio_replicas" {
  description = "Number of MinIO replicas (for distributed mode, must be >= 4)"
  type        = number
  default     = 1
}

variable "minio_requests_memory" {
  description = "Memory request for MinIO pods"
  type        = string
  default     = "512Mi"
}

variable "minio_requests_cpu" {
  description = "CPU request for MinIO pods"
  type        = string
  default     = "250m"
}

variable "minio_limits_memory" {
  description = "Memory limit for MinIO pods"
  type        = string
  default     = "1Gi"
}

variable "minio_limits_cpu" {
  description = "CPU limit for MinIO pods"
  type        = string
  default     = "500m"
}

# =============================================================================
# MinIO Service Configuration
# =============================================================================

variable "minio_service_type" {
  description = "Kubernetes service type for MinIO (ClusterIP, NodePort, LoadBalancer)"
  type        = string
  default     = "ClusterIP"
}

variable "minio_service_port" {
  description = "MinIO API service port"
  type        = number
  default     = 9000
}

variable "minio_console_port" {
  description = "MinIO Console service port"
  type        = number
  default     = 9001
}

# =============================================================================
# MinIO Buckets (Auto-create)
# =============================================================================

variable "minio_default_buckets" {
  description = "List of buckets to create on startup (comma-separated)"
  type        = string
  default     = ""
}

# =============================================================================
# Tagging
# =============================================================================

variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "client_id" {
  description = "Client ID for tagging"
  type        = string
  default     = ""
}

variable "product" {
  description = "Product name for tagging"
  type        = string
  default     = ""
}

variable "owner" {
  description = "Owner for tagging"
  type        = string
  default     = ""
}

variable "managed_by" {
  description = "Managed by value for tagging"
  type        = string
  default     = "opentofu"
}

# =============================================================================
# ALB Integration
# =============================================================================

variable "enable_alb_integration" {
  description = "Enable ALB integration (listener rules, target groups). Set to false if ALB is not yet deployed."
  type        = bool
  default     = false
}

variable "use_nginx_ingress" {
  description = "Route traffic through nginx-ingress instead of direct ALB target groups. Required for path rewriting."
  type        = bool
  default     = true
}

variable "nginx_ingress_class_name" {
  description = "IngressClass name for nginx-ingress controller"
  type        = string
  default     = "nginx"
}

variable "expose_minio_api" {
  description = "Expose MinIO API via ALB (in addition to Console). Use with caution in production."
  type        = bool
  default     = false
}

variable "alb_https_listener_arn" {
  description = "DEPRECATED: ARN of the ALB HTTPS listener - now read from SSM"
  type        = string
  default     = ""
}

variable "autoscaling_group_name" {
  description = "DEPRECATED: Name of the EKS node group autoscaling group - now read from SSM"
  type        = string
  default     = ""
}

variable "vpc_id" {
  description = "DEPRECATED: VPC ID - now read from SSM"
  type        = string
  default     = ""
}

variable "minio_console_health_check_path" {
  description = "Health check path for MinIO Console target group"
  type        = string
  default     = "/"
}

variable "minio_api_health_check_path" {
  description = "Health check path for MinIO API target group"
  type        = string
  default     = "/minio/health/live"
}

variable "minio_health_check_interval" {
  description = "Health check interval in seconds"
  type        = number
  default     = 30
}

variable "minio_health_check_timeout" {
  description = "Health check timeout in seconds"
  type        = number
  default     = 5
}

variable "alb_console_listener_rule_priority" {
  description = "Priority for the MinIO Console ALB listener rule"
  type        = number
  default     = 300
}

variable "alb_api_listener_rule_priority" {
  description = "Priority for the MinIO API ALB listener rule"
  type        = number
  default     = 301
}

# =============================================================================
# MinIO Dedicated Subdomain for S3 API (Presigned URLs)
# =============================================================================
# MinIO S3 presigned URLs require the API to be served at the root of a host
# (no path prefix). When enabled, a dedicated subdomain is created:
#   <environment_name>-minio.<domain_name>  (e.g., devops11-minio.riai-le.accenture.com)
# The Console continues to be served via the path-based route (/minio-console).
#
# SECURITY NOTE:
#   Enabling this option configures a host-based ALB rule/ingress for the MinIO
#   S3 API on the dedicated subdomain. This can make the API externally reachable,
#   even when `expose_minio_api` is set to false, depending on your ALB/ingress
#   and network configuration. Only enable this if you intend the API to be
#   accessible via the subdomain and have appropriate network controls in place.

variable "enable_minio_api_subdomain" {
  description = "Enable a dedicated subdomain (<environment_name>-minio.<domain_name>) for the MinIO S3 API via a host-based ALB rule/ingress. This can expose the API externally (even if expose_minio_api = false), so only set to true when external access is intended. Required for presigned URLs to work correctly."
  type        = bool
  default     = false
}

variable "alb_api_subdomain_listener_rule_priority" {
  description = "Priority for the MinIO API subdomain ALB listener rule"
  type        = number
  default     = 302
}
