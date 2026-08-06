# =============================================================================
# Variables for Integration Hub Submodule
# =============================================================================

variable "environment_name" {
  description = "Name of the environment (e.g., devops01, devops18, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Type of environment (sandbox, development, production)"
  type        = string
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
}

# -----------------------------------------------------------------------------
# Keycloak Configuration (passed from parent module)
# -----------------------------------------------------------------------------

variable "keycloak_realm_name" {
  description = "Keycloak realm name"
  type        = string
}

variable "keycloak_external_url" {
  description = "Keycloak external URL"
  type        = string
}

variable "keycloak_name_prefix" {
  description = "Prefix used for Integration Hub Keycloak role/group naming"
  type        = string
  default     = "312826-RIAI"
}

variable "keycloak_name_env_code" {
  description = "Environment code segment used in Integration Hub Keycloak role/group names"
  type        = string
  default     = "N"
}

variable "oidc_identity_provider_alias" {
  description = "Alias of external OIDC identity provider configured in Keycloak"
  type        = string
  default     = "accenture-oidc"
}

variable "oidc_identity_provider_mapper_sync_mode" {
  description = "Sync mode applied by Integration Hub identity provider mappers"
  type        = string
  default     = "FORCE"
}

variable "enable_oidc_role_mappers" {
  description = "Whether to create Integration Hub identity provider mappers"
  type        = bool
  default     = true
}

variable "keycloak_default_group_mode" {
  description = "Controls creation of new generic groups. 'restricted' creates them; 'permissive' skips them."
  type        = string
  default     = "restricted"
}

variable "enable_granular_env_access" {
  description = "Whether to create the authorized_idp data source lookup and new generic groups."
  type        = bool
  default     = false
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Integration Hub"
  type        = string
  default     = "integration-hub-web-core"
}

variable "keycloak_client_id_backend" {
  description = "Keycloak client ID for Integration Hub Backend"
  type        = string
  default     = "integration-hub-backend-core"
}

# -----------------------------------------------------------------------------
# URL Configuration
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Base domain name"
  type        = string
  default     = ""
}

variable "integration_hub_path" {
  description = "URL path for Integration Hub"
  type        = string
  default     = "/riai/integration_hub"
}

variable "environment_base_url" {
  description = "Base URL for the environment (e.g., https://devops18.riai.rockwellautomation.com)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# IRSA Configuration
# -----------------------------------------------------------------------------

variable "integration_hub_namespace" {
  description = "Kubernetes namespace where Integration Hub is deployed"
  type        = string
  default     = "integration-hub-v3"
}

variable "integration_hub_service_account_name" {
  description = "Kubernetes service account name for Integration Hub"
  type        = string
  default     = "integration-hub"
}

# -----------------------------------------------------------------------------
# Forward-Engineering Agents IRSA Configuration
# -----------------------------------------------------------------------------

variable "ih_agents_forward_eng_namespace" {
  description = "Kubernetes namespace where the Integration Hub forward-engineering agents run (used to scope the IRSA trust policy)."
  type        = string
  default     = "ih-agent"
}

variable "ih_agents_forward_eng_service_account_name" {
  description = "Kubernetes service account name for the Integration Hub forward-engineering agents (used in the IRSA trust policy). The service account itself is created by the application pipeline."
  type        = string
  default     = "agents-serviceaccount"
}

# -----------------------------------------------------------------------------
# IH-Agents ECS Fargate Substrate
# -----------------------------------------------------------------------------

variable "enable_ih_agents" {
  description = "Enable the ECS Fargate substrate that hosts IH-Agents. Defaults to false; set to true to deploy the agents infrastructure."
  type        = bool
  default     = true
}

variable "ih_agents_base_domain" {
  description = "Base domain for ih-agent host names. Passed from parent products module, which constructs it with subdomain_name (e.g., 'dev-ih-agents.rockwellautomation.com')."
  type        = string
  default     = ""
}

variable "ih_agents_acm_certificate_arn" {
  description = "ACM certificate ARN for the ih-agents ALB HTTPS listener. Required when enable_ih_agents is true."
  type        = string
  default     = ""
}

variable "ih_agents_alb_ingress_cidr_blocks" {
  description = "CIDR blocks allowed to reach the ih-agents ALB on 80/443."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "ih_agents_log_retention_days" {
  description = "CloudWatch retention (days) for the shared ih-agents log group."
  type        = number
  default     = 30
}

variable "ih_agents_enable_fargate_spot" {
  description = "Add FARGATE_SPOT to the cluster's capacity providers (cheaper, can be reclaimed). Default true; suitable for non-prod."
  type        = bool
  default     = true
}

variable "ih_agents_container_insights" {
  description = "Enable Container Insights on the ih-agents ECS cluster."
  type        = bool
  default     = true
}

variable "ih_agents_enable_access_logs" {
  description = "Whether to enable access logs for the ih-agents ALB."
  type        = bool
  default     = false
}

variable "ih_agents_access_logs_bucket" {
  description = "S3 bucket name for ih-agents ALB access logs. Required when ih_agents_enable_access_logs is true."
  type        = string
  default     = ""
}

variable "ih_agents_access_logs_prefix" {
  description = "S3 bucket prefix for ih-agents ALB access logs. Defaults to 'ih-agents/$${environment_name}'."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# IH-Agents EKS Cluster (replacement for the ECS Fargate substrate)
# -----------------------------------------------------------------------------

variable "client_id" {
  description = "Client identifier used in IH-Agents EKS resource naming (e.g., riai)"
  type        = string
  default     = "riai"
}

variable "enable_ih_agents_eks" {
  description = "Deploy a dedicated EKS cluster for IH-Agents (replaces the ECS-based substrate)"
  type        = bool
  default     = false
}

variable "ih_agents_eks_vpn_cidr" {
  description = "VPN CIDR block for the IH-Agents EKS control plane security group rules"
  type        = string
  default     = "172.16.0.0/21"
}

variable "ih_agents_eks_kubernetes_version" {
  description = "Kubernetes version for the IH-Agents EKS cluster"
  type        = string
  default     = "1.34"
}

variable "ih_agents_eks_instance_types" {
  description = "EC2 instance types for the IH-Agents EKS node group"
  type        = list(string)
  default     = ["r6i.xlarge"]
}

variable "ih_agents_eks_ami_type" {
  description = "AMI type for the IH-Agents EKS node group"
  type        = string
  default     = "AL2023_x86_64_STANDARD"
}

variable "ih_agents_eks_capacity_type" {
  description = "Capacity type for the IH-Agents EKS node group (ON_DEMAND or SPOT)"
  type        = string
  default     = "ON_DEMAND"
}

variable "ih_agents_eks_desired_size" {
  description = "Desired number of nodes in the IH-Agents EKS node group"
  type        = number
  default     = 2
}

variable "ih_agents_eks_max_size" {
  description = "Maximum number of nodes in the IH-Agents EKS node group"
  type        = number
  default     = 4
}

variable "ih_agents_eks_min_size" {
  description = "Minimum number of nodes in the IH-Agents EKS node group"
  type        = number
  default     = 2
}

variable "ih_agents_eks_disk_size" {
  description = "Disk size in GiB for IH-Agents EKS worker nodes"
  type        = number
  default     = 50
}

variable "ih_agents_eks_enable_cloudwatch_observability" {
  description = "Enable CloudWatch Observability add-on on the IH-Agents EKS cluster"
  type        = bool
  default     = true
}

variable "ih_agents_eks_addons_versions" {
  description = "Pinned add-on versions for the IH-Agents EKS cluster"
  type        = map(string)
  default = {
    "amazon-cloudwatch-observability" = "v4.10.3-eksbuild.1"
    "coredns"                         = "v1.12.3-eksbuild.1"
    "kube-proxy"                      = "v1.34.0-eksbuild.2"
    "vpc-cni"                         = "v1.20.4-eksbuild.2"
    "aws-ebs-csi-driver"              = "v1.56.0-eksbuild.1"
  }
}

variable "ih_agents_eks_alb_enable_deletion_protection" {
  description = "Enable deletion protection on the IH-Agents EKS internal ALB"
  type        = bool
  default     = false
}

variable "ih_agents_eks_alb_enable_access_logs" {
  description = "Enable access logging on the IH-Agents EKS internal ALB"
  type        = bool
  default     = false
}

variable "ih_agents_eks_alb_access_logs_bucket" {
  description = "S3 bucket name for IH-Agents EKS ALB access logs (required when ih_agents_eks_alb_enable_access_logs is true)"
  type        = string
  default     = ""
}

variable "ih_agents_eks_alb_access_logs_prefix" {
  description = "S3 key prefix for IH-Agents EKS ALB access logs (defaults to ih-agents-eks/<environment_name>)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# WAF Configuration
# -----------------------------------------------------------------------------

variable "ih_agents_enable_waf" {
  description = "Enable AWS WAF for the ih-agents ALB in monitoring (count-only) mode."
  type        = bool
  default     = false
}

variable "ih_agents_waf_log_retention_days" {
  description = "CloudWatch log retention for ih-agents WAF logs in days."
  type        = number
  default     = 30
}

# =============================================================================
# Security Headers for ALB Listeners
# =============================================================================
# AWS ALB natively supports a subset of HTTP security headers that can be
# added to responses at the listener level. These headers are essential for
# protecting against common web vulnerabilities.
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
  default     = "default-src 'self' 'unsafe-inline' 'unsafe-eval'; script-src 'self' 'unsafe-inline' 'unsafe-eval' https://js-cdn.dynatrace.com; img-src * data: blob:; font-src * data:; connect-src *; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; frame-ancestors 'self'"
}

variable "server_header_enabled" {
  description = "Whether to include the Server header in responses. Set to false to suppress server identity."
  type        = bool
  default     = false
}

# =============================================================================
# Integration Hub Module Aurora Database Configuration
# =============================================================================

variable "integration_hub_db_namespace" {
  description = "Kubernetes namespace for Integration Hub DB"
  type        = string
  default     = "integrationhub-db"
}

variable "integrationhub_databases" {
  description = <<-EOT
    Integration Hub databases to initialize. Key is a logical identifier;
    value defines database, user, schema, and optional password.

    Set url_safe_password = true for any database whose downstream consumer
    cannot handle URL-encoded characters in the connection string. When true,
    an auto-generated password will contain only [A-Za-z0-9_-]. Any explicit
    db_password supplied for such an entry must also stay inside that charset.
  EOT
  type = map(object({
    database_name     = string
    db_user           = string
    db_schema         = string
    db_password       = optional(string, "")
    url_safe_password = optional(bool, false)
  }))
  default = {}

  validation {
    condition     = alltrue([for db in values(var.integrationhub_databases) : try(db.db_password, "") == "" || !strcontains(try(db.db_password, ""), "'")])
    error_message = "integrationhub_databases db_password values must not contain single quotes."
  }

  validation {
    condition = alltrue([
      for db in values(var.integrationhub_databases) :
      !try(db.url_safe_password, false) ||
      try(db.db_password, "") == "" ||
      can(regex("^[A-Za-z0-9_-]+$", db.db_password))
    ])
    error_message = "integrationhub_databases entries with url_safe_password = true must use a db_password containing only letters, digits, '-' or '_' (no '!', '@', '#', '$', '%', '&', '+', '=' or other URL-reserved characters)."
  }
}

variable "aurora_endpoint" {
  description = "Aurora PostgreSQL endpoint"
  type        = string
}

variable "postgresql_admin_user" {
  description = "PostgreSQL admin user for creating databases and users"
  type        = string
  default     = "admincoe"
}

variable "postgresql_admin_password" {
  description = "PostgreSQL admin password"
  type        = string
  sensitive   = true
}

variable "postgresql_port" {
  description = "PostgreSQL port"
  type        = number
  default     = 5432
}

variable "postgresql_ssl_mode" {
  description = "PostgreSQL SSL mode (disable, require, verify-ca, verify-full)"
  type        = string
  default     = "require"
}

# =============================================================================
# Database Init Job Configuration
# =============================================================================

variable "db_init_image" {
  description = "Docker image for database initialization (psql client for DB/user setup)"
  type        = string
  default     = "postgres:15-alpine"
}

variable "db_init_job_ttl_seconds" {
  description = "Time to live for completed jobs (in seconds)"
  type        = number
  default     = 300
}

# -----------------------------------------------------------------------------
# Tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}