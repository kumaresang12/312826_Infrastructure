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

variable "temporal_server_cpu_request" {
  description = "CPU request for Temporal server pods"
  type        = string
  default     = "500m"
}

variable "temporal_server_cpu_limit" {
  description = "CPU limit for Temporal server pods"
  type        = string
  default     = "2"
}

variable "temporal_server_memory_request" {
  description = "Memory request for Temporal server pods"
  type        = string
  default     = "1Gi"
}

variable "temporal_server_memory_limit" {
  description = "Memory limit for Temporal server pods"
  type        = string
  default     = "2Gi"
}

variable "temporal_web_cpu_request" {
  description = "CPU request for Temporal web pods"
  type        = string
  default     = "250m"
}

variable "temporal_web_cpu_limit" {
  description = "CPU limit for Temporal web pods"
  type        = string
  default     = "1"
}

variable "temporal_web_memory_request" {
  description = "Memory request for Temporal web pods"
  type        = string
  default     = "512Mi"
}

variable "temporal_web_memory_limit" {
  description = "Memory limit for Temporal web pods"
  type        = string
  default     = "1Gi"
}

variable "elasticsearch_cpu_request" {
  description = "CPU request for Elasticsearch pods"
  type        = string
  default     = "500m"
}

variable "elasticsearch_cpu_limit" {
  description = "CPU limit for Elasticsearch pods"
  type        = string
  default     = "1"
}

variable "elasticsearch_memory_request" {
  description = "Memory request for Elasticsearch pods"
  type        = string
  default     = "1Gi"
}

variable "elasticsearch_memory_limit" {
  description = "Memory limit for Elasticsearch pods"
  type        = string
  default     = "2Gi"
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

# =============================================================================
# KEDA Autoscaling (Temporal Frontend only)
# =============================================================================

variable "keda_enabled" {
  description = "Enable KEDA autoscaling for Temporal Frontend"
  type        = bool
  default     = false
}

variable "keda_min_replicas" {
  description = "Minimum number of frontend replicas when KEDA is enabled"
  type        = number
  default     = 2
}

variable "keda_max_replicas" {
  description = "Maximum number of frontend replicas when KEDA is enabled"
  type        = number
  default     = 6
}

variable "keda_cpu_threshold" {
  description = "CPU utilization percentage to trigger scaling"
  type        = number
  default     = 80
}

variable "keda_memory_threshold" {
  description = "Memory utilization percentage to trigger scaling"
  type        = number
  default     = 80
}

variable "keda_cooldown_period" {
  description = "Seconds to wait after last trigger before scaling down"
  type        = number
  default     = 120
}

variable "keda_polling_interval" {
  description = "Seconds between each trigger check"
  type        = number
  default     = 30
}
