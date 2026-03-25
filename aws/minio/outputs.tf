# =============================================================================
# Outputs
# =============================================================================

output "minio_namespace" {
  description = "Kubernetes namespace where MinIO is deployed"
  value       = kubernetes_namespace.minio.metadata[0].name
}

output "minio_release_name" {
  description = "Helm release name for MinIO"
  value       = helm_release.minio.name
}

output "minio_endpoint" {
  description = "MinIO API endpoint host and port (internal cluster)"
  value       = "${var.minio_release_name}.${var.minio_namespace}.svc.cluster.local:${var.minio_service_port}"
}

output "minio_console_endpoint" {
  description = "MinIO Console endpoint host and port (internal cluster)"
  value       = "${var.minio_release_name}-console.${var.minio_namespace}.svc.cluster.local:${var.minio_console_port}"
}

# NOTE: Credentials are NOT exposed as outputs for security reasons.
# They are stored securely in SSM Parameter Store:
#   - /environment/riai/minio/root_user
#   - /environment/riai/minio/root_password
#   - /environment/riai/minio/access_key
#   - /environment/riai/minio/secret_key

output "ssm_minio_endpoint" {
  description = "SSM parameter path for MinIO endpoint"
  value       = aws_ssm_parameter.minio_endpoint.name
}

output "ssm_minio_console_endpoint" {
  description = "SSM parameter path for MinIO Console endpoint"
  value       = aws_ssm_parameter.minio_console_endpoint.name
}

# =============================================================================
# ALB Integration Outputs (only when enabled in Direct Mode)
# =============================================================================

output "minio_console_external_url" {
  description = "MinIO Console external URL via ALB (only if ALB integration enabled)"
  value       = var.enable_alb_integration && var.domain_name != "" ? "https://${var.environment_name}.${var.domain_name}/minio-console" : ""
}

output "minio_api_external_url" {
  description = "MinIO API external URL via ALB (only if ALB integration and API exposure enabled)"
  value       = var.enable_alb_integration && var.expose_minio_api && var.domain_name != "" ? "https://${var.environment_name}.${var.domain_name}/minio" : ""
}

output "minio_api_subdomain_url" {
  description = "MinIO API dedicated subdomain URL for presigned URLs (only if enable_minio_api_subdomain is true)"
  value       = var.enable_minio_api_subdomain && var.domain_name != "" ? "https://${var.environment_name}-minio.${var.domain_name}" : ""
}

output "minio_console_target_group_arn" {
  description = "ARN of the MinIO Console target group (only if ALB integration enabled in Direct Mode)"
  value       = var.enable_alb_integration && !var.use_nginx_ingress ? aws_lb_target_group.minio_console[0].arn : ""
}

output "minio_api_target_group_arn" {
  description = "ARN of the MinIO API target group (only if ALB integration and API exposure enabled in Direct Mode)"
  value       = var.enable_alb_integration && !var.use_nginx_ingress && var.expose_minio_api ? aws_lb_target_group.minio_api[0].arn : ""
}

output "minio_ingress_mode" {
  description = "Ingress mode: 'nginx' for nginx-ingress routing, 'direct' for direct ALB target groups"
  value       = var.use_nginx_ingress ? "nginx" : "direct"
}
