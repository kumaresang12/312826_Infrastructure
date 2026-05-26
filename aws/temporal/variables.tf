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

# Note: eks_cluster_name is now read from SSM via ssm-inputs.tf
# The variable below is kept for backward compatibility but deprecated
variable "eks_cluster_name" {
  description = "DEPRECATED: EKS Cluster name - now read from SSM. Keep empty to use SSM."
  type        = string
  default     = ""
}

# =============================================================================
# Temporal Configuration
# =============================================================================

variable "temporal_namespace" {
  description = "Kubernetes namespace for Temporal"
  type        = string
  default     = "temporal"
}

variable "temporal_release_name" {
  description = "Helm release name for Temporal"
  type        = string
  default     = "temporal"
}

variable "temporal_chart_version" {
  description = "Version of the Temporal Helm chart to deploy"
  type        = string
  default     = "0.74.0"
}

variable "temporal_frontend_port" {
  description = "Temporal frontend service port"
  type        = number
  default     = 7233
}

variable "temporal_web_port" {
  description = "Temporal web UI service port"
  type        = number
  default     = 8080
}

# =============================================================================
# Temporal Cluster Configuration
# =============================================================================

variable "temporal_server_replicas" {
  description = "Number of Temporal server replicas"
  type        = number
  default     = 1
}

variable "elasticsearch_enabled" {
  description = "Enable Elasticsearch for Temporal visibility"
  type        = bool
  default     = true
}

variable "elasticsearch_replicas" {
  description = "Number of Elasticsearch replicas"
  type        = number
  default     = 1
}

variable "prometheus_enabled" {
  description = "Enable Prometheus monitoring"
  type        = bool
  default     = false
}

variable "grafana_enabled" {
  description = "Enable Grafana dashboards"
  type        = bool
  default     = false
}

# =============================================================================
# Temporal Resource Configuration
# =============================================================================

# --- Elasticsearch ---

variable "elasticsearch_cpu_request" {
  description = "CPU request for Elasticsearch pods"
  type        = string
  default     = "50m"
}

variable "elasticsearch_cpu_limit" {
  description = "CPU limit for Elasticsearch pods"
  type        = string
  default     = "250m"
}

variable "elasticsearch_memory_request" {
  description = "Memory request for Elasticsearch pods"
  type        = string
  default     = "2304Mi"
}

variable "elasticsearch_memory_limit" {
  description = "Memory limit for Elasticsearch pods"
  type        = string
  default     = "2368Mi"
}

variable "elasticsearch_storage_size" {
  description = <<-EOT
    Persistent volume size for Elasticsearch data (prevents data loss on restarts)
    
    ⚠️ WARNING: DO NOT CHANGE THIS VALUE AFTER INITIAL DEPLOYMENT!
    Changing storage size via Terraform will cause StatefulSet immutable field errors.
    
    To expand storage:
    1. Use kubectl patch pvc: kubectl patch pvc data-elasticsearch-master-0 -n temporal -p '{"spec":{"resources":{"requests":{"storage":"50Gi"}}}}'
    2. See MAINTENANCE-BEST-PRACTICES.md for detailed instructions
    3. StorageClass must have allowVolumeExpansion: true
    
  EOT
  type        = string
  default     = "30Gi"
}

# --- Temporal History ---

variable "temporal_history_cpu_request" {
  description = "CPU request for Temporal history pods"
  type        = string
  default     = "100m"
}

variable "temporal_history_cpu_limit" {
  description = "CPU limit for Temporal history pods"
  type        = string
  default     = "100m"
}

variable "temporal_history_memory_request" {
  description = "Memory request for Temporal history pods"
  type        = string
  default     = "512Mi"
}

variable "temporal_history_memory_limit" {
  description = "Memory limit for Temporal history pods"
  type        = string
  default     = "512Mi"
}

# --- Temporal Frontend ---

variable "temporal_frontend_cpu_request" {
  description = "CPU request for Temporal frontend pods"
  type        = string
  default     = "50m"
}

variable "temporal_frontend_cpu_limit" {
  description = "CPU limit for Temporal frontend pods"
  type        = string
  default     = "50m"
}

variable "temporal_frontend_memory_request" {
  description = "Memory request for Temporal frontend pods"
  type        = string
  default     = "128Mi"
}

variable "temporal_frontend_memory_limit" {
  description = "Memory limit for Temporal frontend pods"
  type        = string
  default     = "128Mi"
}

# --- Temporal Matching ---

variable "temporal_matching_cpu_request" {
  description = "CPU request for Temporal matching pods"
  type        = string
  default     = "50m"
}

variable "temporal_matching_cpu_limit" {
  description = "CPU limit for Temporal matching pods"
  type        = string
  default     = "50m"
}

variable "temporal_matching_memory_request" {
  description = "Memory request for Temporal matching pods"
  type        = string
  default     = "128Mi"
}

variable "temporal_matching_memory_limit" {
  description = "Memory limit for Temporal matching pods"
  type        = string
  default     = "192Mi"
}

# --- Temporal Worker ---

variable "temporal_worker_cpu_request" {
  description = "CPU request for Temporal worker pods"
  type        = string
  default     = "50m"
}

variable "temporal_worker_cpu_limit" {
  description = "CPU limit for Temporal worker pods"
  type        = string
  default     = "50m"
}

variable "temporal_worker_memory_request" {
  description = "Memory request for Temporal worker pods"
  type        = string
  default     = "128Mi"
}

variable "temporal_worker_memory_limit" {
  description = "Memory limit for Temporal worker pods"
  type        = string
  default     = "128Mi"
}

# --- Temporal Web ---

variable "temporal_web_cpu_request" {
  description = "CPU request for Temporal web pods"
  type        = string
  default     = "50m"
}

variable "temporal_web_cpu_limit" {
  description = "CPU limit for Temporal web pods"
  type        = string
  default     = "50m"
}

variable "temporal_web_memory_request" {
  description = "Memory request for Temporal web pods"
  type        = string
  default     = "64Mi"
}

variable "temporal_web_memory_limit" {
  description = "Memory limit for Temporal web pods"
  type        = string
  default     = "64Mi"
}

# --- Temporal Admin Tools ---

variable "temporal_admintools_cpu_request" {
  description = "CPU request for Temporal admin tools pods"
  type        = string
  default     = "50m"
}

variable "temporal_admintools_cpu_limit" {
  description = "CPU limit for Temporal admin tools pods"
  type        = string
  default     = "50m"
}

variable "temporal_admintools_memory_request" {
  description = "Memory request for Temporal admin tools pods"
  type        = string
  default     = "64Mi"
}

variable "temporal_admintools_memory_limit" {
  description = "Memory limit for Temporal admin tools pods"
  type        = string
  default     = "64Mi"
}

# --- Legacy server-level variables (kept for backward compatibility) ---

variable "temporal_server_cpu_request" {
  description = "DEPRECATED: Use per-component variables instead. CPU request for Temporal server pods."
  type        = string
  default     = "100m"
}

variable "temporal_server_cpu_limit" {
  description = "DEPRECATED: Use per-component variables instead. CPU limit for Temporal server pods."
  type        = string
  default     = "100m"
}

variable "temporal_server_memory_request" {
  description = "DEPRECATED: Use per-component variables instead. Memory request for Temporal server pods."
  type        = string
  default     = "512Mi"
}

variable "temporal_server_memory_limit" {
  description = "DEPRECATED: Use per-component variables instead. Memory limit for Temporal server pods."
  type        = string
  default     = "512Mi"
}

variable "temporal_default_retention" {
  description = "Default retention period for Temporal workflows"
  type        = string
  default     = "3d"
}

# =============================================================================
# PostgreSQL/Aurora Configuration
# =============================================================================

variable "use_aurora_ssm" {
  description = "Whether to read Aurora endpoint from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "postgresql_host" {
  description = "PostgreSQL/Aurora host address (only used if use_aurora_ssm is false)"
  type        = string
  default     = ""
}

variable "postgresql_port" {
  description = "PostgreSQL port"
  type        = string
  default     = "5432"
}

variable "postgresql_user" {
  description = "PostgreSQL admin user"
  type        = string
  default     = "admincoe"
}

variable "postgresql_password" {
  description = "PostgreSQL admin password"
  type        = string
  sensitive   = true
}

# PostgreSQL SSL Configuration
variable "postgresql_ssl_enabled" {
  description = "Enable SSL/TLS for PostgreSQL connections (required when Aurora force_ssl is enabled)"
  type        = bool
  default     = false
}

variable "postgresql_ssl_mode" {
  description = "SSL mode for PostgreSQL connections: require, verify-ca, verify-full"
  type        = string
  default     = "verify-full"
}

variable "rds_ca_cert_url" {
  description = "URL to download the RDS CA certificate bundle"
  type        = string
  default     = "https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem"
}

# =============================================================================
# Keycloak Configuration
# =============================================================================
# Keycloak admin URL and user are read from SSM parameters created by
# the Keycloak pipeline. The admin password is passed from pipeline secrets.
# The Temporal pipeline uses the keycloak/keycloak provider to create its 
# own OIDC client in Keycloak.
# =============================================================================

variable "keycloak_admin_password" {
  description = "Keycloak admin password for provider authentication. Passed from pipeline environment secrets."
  type        = string
  sensitive   = true
}

variable "use_keycloak_ssm" {
  description = "Whether to read Keycloak realm URL from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "keycloak_realm_url" {
  description = "Keycloak realm URL for authentication. If empty and use_keycloak_ssm=true, reads from SSM."
  type        = string
  default     = ""
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Temporal OIDC client"
  type        = string
  default     = "temporal"
}

variable "domain_name" {
  description = "Base domain name for URL construction. If not provided, reads from SSM."
  type        = string
  default     = ""
}

variable "use_ssm_domain" {
  description = "Whether to read domain_name from SSM Parameter Store"
  type        = bool
  default     = true
}

variable "enable_https" {
  description = "Whether to use HTTPS for derived URLs"
  type        = bool
  default     = true
}

# =============================================================================
# ALB Integration (read from SSM but can be overridden)
# =============================================================================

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

variable "temporal_health_check_path" {
  description = "Health check path for Temporal target group"
  type        = string
  default     = "/temporal"
}

variable "temporal_health_check_interval" {
  description = "Health check interval in seconds"
  type        = number
  default     = 30
}

variable "temporal_health_check_timeout" {
  description = "Health check timeout in seconds"
  type        = number
  default     = 5
}

variable "alb_listener_rule_priority" {
  description = "Priority for the Temporal ALB listener rule"
  type        = number
  default     = 110
}

# =============================================================================
# Tagging Configuration
# =============================================================================

variable "client_id" {
  description = "Client identifier (e.g., devops03, pesb01)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging (e.g., common, tools, connectors)"
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owner team for resource tagging (e.g., SRE, PE)"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure (optional, defaults to 'SRE IAC DevOps')"
  type        = string
  default     = "SRE IAC DevOps"
}

variable "tags" {
  description = "Additional tags to apply to resources (merged with common_tags)"
  type        = map(string)
  default     = {}
}
