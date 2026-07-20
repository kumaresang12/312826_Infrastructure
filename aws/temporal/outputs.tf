# =============================================================================
# Temporal Deployment Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Temporal is deployed"
  value       = kubernetes_namespace.temporal.metadata[0].name
}

output "temporal_frontend_service" {
  description = "Temporal frontend service endpoint"
  value       = "${var.temporal_release_name}-frontend-headless.${kubernetes_namespace.temporal.metadata[0].name}.svc.cluster.local:7233"
}

output "temporal_web_endpoint" {
  description = "Temporal Web UI service endpoint"
  value       = "${var.temporal_release_name}-web.${kubernetes_namespace.temporal.metadata[0].name}.svc.cluster.local:8080"
}

output "helm_release_status" {
  description = "Status of the Temporal Helm release"
  value       = helm_release.temporal.status
}

output "helm_release_version" {
  description = "Version of the deployed Temporal Helm chart"
  value       = helm_release.temporal.version
}

output "temporal_web_nodeport" {
  description = "NodePort assigned to Temporal Web service"
  value       = try(data.kubernetes_service.temporal_web.spec[0].port[0].node_port, null)
}

# =============================================================================
# ALB Integration Outputs
# =============================================================================

output "temporal_target_group_arn" {
  description = "ARN of the Temporal target group"
  value       = var.enable_alb_integration ? aws_lb_target_group.temporal[0].arn : ""
}

output "temporal_target_group_name" {
  description = "Name of the Temporal target group"
  value       = var.enable_alb_integration ? aws_lb_target_group.temporal[0].name : ""
}

output "temporal_listener_rule_arn" {
  description = "ARN of the Temporal ALB listener rule"
  value       = var.enable_alb_integration ? aws_lb_listener_rule.temporal[0].arn : ""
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

output "temporal_release_name" {
  description = "Temporal Helm release name"
  value       = var.temporal_release_name
}

# =============================================================================
# SSM Outputs (for reference)
# =============================================================================

output "ssm_prefix" {
  description = "SSM Parameter Store prefix used for this deployment"
  value       = local.ssm_prefix
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
  sensitive   = true
}

output "temporal_external_url" {
  description = "External URL for Temporal access (e.g., https://devops18.app-coe.com/temporal)"
  value       = local.temporal_external_url
  sensitive   = true
}

output "temporal_sso_callback_url" {
  description = "SSO callback URL for Keycloak authentication"
  value       = local.temporal_sso_callback_url
  sensitive   = true
}

output "keycloak_realm_url" {
  description = "Keycloak realm URL used for authentication"
  value       = local.keycloak_realm_url
  sensitive   = true
}