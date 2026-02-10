# =============================================================================
# NGINX Ingress Controller Module - Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where NGINX Ingress Controller is deployed"
  value       = kubernetes_namespace.nginx_ingress.metadata[0].name
}

output "ingress_class_name" {
  description = "IngressClass name for applications to reference"
  value       = var.ingress_class_name
}

output "target_group_arn" {
  description = "ARN of the ALB target group for NGINX Ingress"
  value       = aws_lb_target_group.nginx_ingress.arn
}

output "listener_rule_arn" {
  description = "ARN of the ALB listener rule for /api/*"
  value       = aws_lb_listener_rule.nginx_ingress.arn
}

output "node_port_http" {
  description = "NodePort used for HTTP traffic"
  value       = var.node_port_http
}

output "node_port_health" {
  description = "NodePort used for health checks"
  value       = var.node_port_health
}

output "helm_release_name" {
  description = "Name of the Helm release"
  value       = helm_release.nginx_ingress.name
}

output "helm_release_status" {
  description = "Status of the Helm release"
  value       = helm_release.nginx_ingress.status
}
