# =============================================================================
# Keycloak Deployment Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Keycloak is deployed"
  value       = kubernetes_namespace.keycloak.metadata[0].name
}

output "keycloak_config_name" {
  description = "Name of the Keycloak ConfigMap"
  value       = "keycloak-config"
}

output "keycloak_secret_name" {
  description = "Name of the Keycloak Secret"
  value       = "keycloak-secret"
}

output "keycloak_realm_config_name" {
  description = "Name of the Keycloak Realm ConfigMap"
  value       = "keycloak-realm-config"
}

# =============================================================================
# Service Outputs
# =============================================================================

output "keycloak_endpoint" {
  description = "Keycloak internal service endpoint"
  value       = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local:${var.keycloak_service_port}"
}

output "keycloak_host" {
  description = "Keycloak internal service host"
  value       = "keycloak.${kubernetes_namespace.keycloak.metadata[0].name}.svc.cluster.local"
}

output "keycloak_port" {
  description = "Keycloak service port"
  value       = var.keycloak_service_port
}

# =============================================================================
# ALB Integration Outputs
# =============================================================================

output "keycloak_target_group_arn" {
  description = "ARN of the Keycloak target group"
  value       = var.enable_alb_integration ? aws_lb_target_group.keycloak[0].arn : null
}

output "keycloak_target_group_name" {
  description = "Name of the Keycloak target group"
  value       = var.enable_alb_integration ? aws_lb_target_group.keycloak[0].name : null
}

output "keycloak_listener_rule_arn" {
  description = "ARN of the Keycloak ALB listener rule"
  value       = var.enable_alb_integration ? aws_lb_listener_rule.keycloak[0].arn : null
}

# =============================================================================
# Configuration Outputs
# =============================================================================

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

output "keycloak_realm" {
  description = "Keycloak realm name (client alias)"
  value       = var.client_alias
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
  sensitive = true
}

output "keycloak_external_url" {
  description = "External URL for Keycloak access (e.g., https://devops03.app-coe.com/keycloak)"
  value       = local.keycloak_external_url
  sensitive = true
}

output "keycloak_realm_url" {
  description = "Keycloak realm URL for OIDC configuration"
  value       = local.keycloak_realm_url
  sensitive = true
}

# =============================================================================
# SSM Outputs (for reference)
# =============================================================================

output "ssm_prefix" {
  description = "SSM Parameter Store prefix used for this deployment"
  value       = local.ssm_prefix
}