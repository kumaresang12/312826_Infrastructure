# AWS Configuration

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment" {
  description = "Environment name"
  type        = string
}

# Temporal Configuration
variable "temporal_namespace" {
  description = "Kubernetes namespace for Temporal"
  type        = string
}

variable "temporal_release_name" {
  description = "Helm release name"
  type        = string
}

variable "eks_cluster_name" {
  description = "EKS Cluster name"
  type        = string
}

# PostgreSQL Configuration for Temporal DB initialization
variable "postgresql_host" {
  description = "PostgreSQL/Aurora host address"
  type        = string
}

variable "postgresql_port" {
  description = "PostgreSQL port"
  type        = string
  default     = "5432"
}

variable "postgresql_user" {
  description = "PostgreSQL admin user"
  type        = string
}

variable "postgresql_password" {
  description = "PostgreSQL admin password"
  type        = string
  sensitive   = true
}

# ALB Integration

variable "alb_https_listener_arn" {
  description = "ARN of the ALB HTTPS listener to add the Temporal rule"
  type        = string
}

variable "autoscaling_group_name" {
  description = "Name of the EKS node group autoscaling group for target group attachment"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID where the target group will be created"
  type        = string
}

variable "temporal_health_check_path" {
  description = "Health check path for Temporal target group"
  type        = string
  default     = "/temporal"
}

variable "alb_listener_rule_priority" {
  description = "Priority for the Temporal ALB listener rule"
  type        = number
  default     = 110
}

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}

# Keycloak Configuration

variable "keycloak_realm_url" {
  description = "Keycloak realm URL for authentication"
  type        = string
}

variable "keycloak_client_id" {
  description = "Keycloak client ID for Temporal"
  type        = string
}

variable "keycloak_client_secret" {
  description = "Keycloak client secret for Temporal"
  type        = string
  sensitive   = true
}

variable "domain_name" {
  description = "Domain name for Temporal UI"
  type        = string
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
