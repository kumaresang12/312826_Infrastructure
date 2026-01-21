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

# ALB Integration Outputs
output "keycloak_target_group_arn" {
  description = "ARN of the Keycloak target group"
  value       = aws_lb_target_group.keycloak.arn
}

output "keycloak_target_group_name" {
  description = "Name of the Keycloak target group"
  value       = aws_lb_target_group.keycloak.name
}

output "keycloak_listener_rule_arn" {
  description = "ARN of the Keycloak ALB listener rule"
  value       = aws_lb_listener_rule.keycloak.arn
}
