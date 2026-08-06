# =============================================================================
# Outputs for Integration Hub Submodule
# =============================================================================

output "integration_hub_url" {
  description = "Integration Hub application URL"
  value       = local.integration_hub_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Integration Hub"
  value       = keycloak_openid_client.integration_hub.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.integration_hub.id
}

output "keycloak_backend_client_uuid" {
  description = "Keycloak internal UUID of the Integration Hub Backend client"
  value       = keycloak_openid_client.integration_hub_backend.id
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID (string) for Integration Hub Backend"
  value       = keycloak_openid_client.integration_hub_backend.client_id
}

output "integration_hub_backend_manager_role_id" {
  description = "Keycloak role ID for the Integration Hub Backend manager client role"
  value       = keycloak_role.integration_hub_backend_manager.id
}

output "integration_hub_backend_viewer_role_id" {
  description = "Keycloak role ID for the Integration Hub Backend viewer client role"
  value       = keycloak_role.integration_hub_backend_viewer.id
}

output "keycloak_realm" {
  description = "Keycloak realm name"
  value       = var.keycloak_realm_name
}

output "keycloak_url" {
  description = "Keycloak external URL"
  value       = var.keycloak_external_url
  sensitive   = true
}

output "keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Integration Hub"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Integration Hub Keycloak client ID"
  value       = aws_ssm_parameter.integration_hub_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Integration Hub Keycloak realm"
  value       = aws_ssm_parameter.integration_hub_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Integration Hub Keycloak URL"
  value       = aws_ssm_parameter.integration_hub_keycloak_url.name
}

# IRSA outputs
output "irsa_role_arn" {
  description = "IAM role ARN for Integration Hub IRSA"
  value       = aws_iam_role.integration_hub.arn
}

output "irsa_role_name" {
  description = "IAM role name for Integration Hub IRSA"
  value       = aws_iam_role.integration_hub.name
}

output "ssm_irsa_role_arn_path" {
  description = "SSM parameter path for Integration Hub IRSA role ARN"
  value       = aws_ssm_parameter.irsa_role_arn.name
}

# Forward-engineering agents IRSA outputs
output "ih_agents_forward_eng_irsa_role_arn" {
  description = "IAM role ARN for the Integration Hub forward-engineering agents IRSA"
  value       = var.enable_ih_agents ? aws_iam_role.ih_agents_forward_eng[0].arn : null
}

output "ih_agents_forward_eng_irsa_role_name" {
  description = "IAM role name for the Integration Hub forward-engineering agents IRSA"
  value       = var.enable_ih_agents ? aws_iam_role.ih_agents_forward_eng[0].name : null
}

output "ssm_ih_agents_forward_eng_irsa_role_arn_path" {
  description = "SSM parameter path for the Integration Hub forward-engineering agents IRSA role ARN"
  value       = var.enable_ih_agents ? aws_ssm_parameter.ih_agents_forward_eng_irsa_role_arn[0].name : null
}

output "vscode_uploads_bucket" {
  description = "S3 bucket name for VSCode uploads (created by canvas-ide module)"
  value       = local.vscode_uploads_bucket
}

# =============================================================================
# IH-Agents ECS Fargate Substrate Outputs
# =============================================================================

output "ih_agents_cluster_arn" {
  description = "ARN of the ih-agents ECS cluster"
  value       = var.enable_ih_agents ? aws_ecs_cluster.ih_agents[0].arn : null
}

output "ih_agents_cluster_name" {
  description = "Name of the ih-agents ECS cluster"
  value       = var.enable_ih_agents ? aws_ecs_cluster.ih_agents[0].name : null
}

output "ih_agents_task_execution_role_arn" {
  description = "ARN of the ih-agents task execution role"
  value       = var.enable_ih_agents ? aws_iam_role.ih_agents_task_execution[0].arn : null
}

output "ih_agents_task_role_arn" {
  description = "ARN of the shared ih-agents task role (Bedrock, Lambda, ECR, S3, IAM permissions)"
  value       = var.enable_ih_agents ? aws_iam_role.ih_agents_task[0].arn : null
}

output "ih_agents_alb_arn" {
  description = "ARN of the ih-agents ALB"
  value       = var.enable_ih_agents ? aws_lb.ih_agents[0].arn : null
}

output "ih_agents_alb_dns_name" {
  description = "DNS name of the ih-agents ALB"
  value       = var.enable_ih_agents ? aws_lb.ih_agents[0].dns_name : null
}

output "ih_agents_alb_https_listener_arn" {
  description = "ARN of the HTTPS listener on the ih-agents ALB"
  value       = var.enable_ih_agents ? aws_lb_listener.ih_agents_https[0].arn : null
}

output "ih_agents_task_security_group_id" {
  description = "Security group ID for ih-agent tasks"
  value       = var.enable_ih_agents ? aws_security_group.ih_agents_tasks[0].id : null
}

output "ih_agents_log_group_name" {
  description = "CloudWatch log group name for ih-agents"
  value       = var.enable_ih_agents ? aws_cloudwatch_log_group.ih_agents[0].name : null
}

# =============================================================================
# IH-Agents EKS Cluster Outputs
# =============================================================================

output "ih_agents_eks_cluster_name" {
  description = "Name of the IH-Agents EKS cluster"
  value       = var.enable_ih_agents_eks ? aws_eks_cluster.ih_agents_eks[0].name : null
}

output "ih_agents_eks_cluster_endpoint" {
  description = "API endpoint of the IH-Agents EKS cluster"
  value       = var.enable_ih_agents_eks ? aws_eks_cluster.ih_agents_eks[0].endpoint : null
}

output "ih_agents_eks_oidc_provider_arn" {
  description = "OIDC provider ARN of the IH-Agents EKS cluster (for IRSA)"
  value       = var.enable_ih_agents_eks ? aws_iam_openid_connect_provider.ih_agents_eks[0].arn : null
}

output "ih_agents_eks_alb_dns_name" {
  description = "DNS name of the IH-Agents EKS internal ALB"
  value       = var.enable_ih_agents_eks ? aws_lb.ih_agents_eks[0].dns_name : null
}

output "ih_agents_eks_alb_listener_arn" {
  description = "ARN of the HTTP listener on the IH-Agents EKS internal ALB"
  value       = var.enable_ih_agents_eks ? aws_lb_listener.ih_agents_eks_http[0].arn : null
}

# =============================================================================
# Integration Hub Module Aurora Database Outputs
# =============================================================================

output "integration_hub_db_namespace" {
  description = "Kubernetes namespace where Integration Hub DB is deployed"
  value       = kubernetes_namespace.integrationhub_db.metadata[0].name
}

output "ssm_integrationhub_db_user_paths" {
  description = "SSM parameter paths for Integration Hub database usernames (by logical key)"
  value       = { for k, v in aws_ssm_parameter.integrationhub_db_user : k => v.name }
}

output "ssm_integrationhub_db_password_paths" {
  description = "SSM parameter paths for Integration Hub database passwords (by logical key)"
  value       = { for k, v in aws_ssm_parameter.integrationhub_db_password : k => v.name }
  sensitive   = true
}

output "ssm_integrationhub_db_name_paths" {
  description = "SSM parameter paths for Integration Hub database names (by logical key)"
  value       = { for k, v in aws_ssm_parameter.integrationhub_db_name : k => v.name }
}

output "integrationhub_database_names" {
  description = "Integration Hub database names by logical key"
  value       = { for k, v in local.integrationhub_databases_resolved : k => v.database_name }
  sensitive   = true
}

output "integrationhub_database_host" {
  description = "Integration Hub database host (Aurora endpoint)"
  value       = var.aurora_endpoint
  sensitive   = true
}

output "integrationhub_database_port" {
  description = "Integration Hub database port"
  value       = var.postgresql_port
  sensitive   = true
}

output "integrationhub_database_users" {
  description = "Integration Hub database usernames by logical key"
  value       = { for k, v in local.integrationhub_databases_resolved : k => v.db_user }
  sensitive   = true
}

output "integrationhub_database_passwords" {
  description = "Integration Hub database passwords by logical key"
  value       = { for k, v in local.integrationhub_databases_resolved : k => v.db_password }
  sensitive   = true
}

output "integrationhub_database_urls" {
  description = "Integration Hub database connection URLs by logical key"
  value = {
    for k, v in local.integrationhub_databases_resolved :
    k => "postgresql://${v.db_user}:${v.db_password}@${var.aurora_endpoint}:${var.postgresql_port}/${v.database_name}?sslmode=${var.postgresql_ssl_mode}"
  }
  sensitive = true
}

output "integration_hub_manager_role_id" {
  description = "Keycloak role ID for integration-hub-web-core manager"
  value       = keycloak_role.integration_hub_manager.id
}

output "integration_hub_viewer_role_id" {
  description = "Keycloak role ID for integration-hub-web-core viewer"
  value       = keycloak_role.integration_hub_viewer.id
}

output "broker_read_token_role_id" {
  description = "Keycloak role ID for the broker client read-token role (required for integration hub token exchange)"
  value       = data.keycloak_role.broker_read_token.id
}