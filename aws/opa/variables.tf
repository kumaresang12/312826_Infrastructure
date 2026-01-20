# AWS Configuration
variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment" {
  description = "Environment name (e.g., dev, staging, prod)"
  type        = string
}

# Client Configuration
variable "client_id" {
  description = "Client identifier (e.g., cl5, cl6, cl7)"
  type        = string
  default     = "cl5"
}

variable "client_name" {
  description = "Client name for resource naming"
  type        = string
  default     = "client5"
}

variable "project_name" {
  description = "Name of the project for resource naming"
  type        = string
  default     = "riai"
}

variable "eks_cluster_name" {
  description = "EKS Cluster name"
  type        = string
}

# OPA Configuration
variable "opa_namespace" {
  description = "Kubernetes namespace for OPA"
  type        = string
  default     = "opa"
}

variable "opa_configmap_bucket_name" {
  description = "S3 bucket for ConfigMap files"
  type        = string
  default     = "opa-configmap"
}

variable "opa_sync_interval_seconds" {
  description = "Interval in seconds for the sidecar to poll S3 for bundle updates."
  type        = number
  default     = 60
}


/*
# Aurora/PostgreSQL Configuration

variable "aurora_endpoint" {
  description = "Aurora PostgreSQL endpoint for Keycloak database"
  type        = string
}

variable "postgresql_user" {
  description = "PostgreSQL admin user"
  type        = string
}
*/
variable "postgresql_password" {
  description = "PostgreSQL admin password"
  type        = string
  sensitive   = true
}
/*
# Keycloak Admin Configuration

variable "keycloak_admin_user" {
  description = "Keycloak admin username"
  type        = string
  default     = "admin"
}

variable "keycloak_admin_password" {
  description = "Keycloak admin password"
  type        = string
  sensitive   = true
}

# Keycloak Client/Realm Configuration

variable "client_alias" {
  description = "Client alias for Keycloak realm"
  type        = string
}

variable "client_display_name" {
  description = "Client Display Name for Keycloak realm"
  type        = string
}

# SMTP Configuration

variable "smtp_host" {
  description = "SMTP server host for email notifications"
  type        = string
  default     = "smtp.example.com"
}

variable "smtp_port" {
  description = "SMTP server port"
  type        = string
  default     = "587"
}

variable "smtp_user" {
  description = "SMTP user for authentication"
  type        = string
  default     = ""
}

variable "smtp_password" {
  description = "SMTP password for authentication"
  type        = string
  sensitive   = true
}

# ALB Integration

variable "alb_https_listener_arn" {
  description = "ARN of the ALB HTTPS listener to add the Keycloak rule"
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

variable "keycloak_health_check_path" {
  description = "Health check path for Keycloak target group"
  type        = string
  default     = "/keycloak/realms/master"
}

variable "alb_listener_rule_priority" {
  description = "Priority for the Keycloak ALB listener rule"
  type        = number
  default     = 100
}

variable "tags" {
  description = "Tags to apply to resources"
  type        = map(string)
  default     = {}
}
*/