output "namespace" {
  description = "Kubernetes namespace where Temporal is deployed"
  value       = kubernetes_namespace.temporal.metadata[0].name
}

output "temporal_frontend_service" {
  description = "Temporal frontend service endpoint"
  value       = "${var.temporal_release_name}-frontend-headless.${var.temporal_namespace}-${var.environment}.svc.cluster.local:7233"
}

output "helm_release_status" {
  description = "Status of the Temporal Helm release"
  value       = helm_release.temporal.status
}

output "temporal_web_nodeport" {
  description = "NodePort assigned to Temporal Web service"
  value       = data.kubernetes_service.temporal_web.spec[0].port[0].node_port
}

# ALB Integration Outputs
output "temporal_target_group_arn" {
  description = "ARN of the Temporal target group"
  value       = aws_lb_target_group.temporal.arn
}

output "temporal_target_group_name" {
  description = "Name of the Temporal target group"
  value       = aws_lb_target_group.temporal.name
}

output "temporal_listener_rule_arn" {
  description = "ARN of the Temporal ALB listener rule"
  value       = aws_lb_listener_rule.temporal.arn
}