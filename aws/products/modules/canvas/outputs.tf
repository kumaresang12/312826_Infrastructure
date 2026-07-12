# =============================================================================
# Outputs for Canvas Submodule
# =============================================================================

output "canvas_namespace" {
  description = "Kubernetes namespace where Canvas resources are deployed"
  value       = kubernetes_namespace.canvas.metadata[0].name
}

output "canvas_db_namespace" {
  description = "Kubernetes namespace where Canvas DB resources are deployed"
  value       = kubernetes_db_namespace.canvas.metadata[0].name
}

output "canvas_url" {
  description = "Canvas application URL"
  value       = local.canvas_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Canvas"
  value       = keycloak_openid_client.canvas.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.canvas.id
}

output "keycloak_backend_client_uuid" {
  description = "Keycloak client internal UUID for Canvas Backend client"
  value       = keycloak_openid_client.canvas_backend.id
}

output "keycloak_backend_service_account_user_id" {
  description = "Keycloak service account user ID for Canvas Backend client"
  value       = keycloak_openid_client.canvas_backend.service_account_user_id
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
  description = "Keycloak OIDC issuer URL for Canvas"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Canvas Keycloak client ID"
  value       = aws_ssm_parameter.canvas_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Canvas Keycloak realm"
  value       = aws_ssm_parameter.canvas_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Canvas Keycloak URL"
  value       = aws_ssm_parameter.canvas_keycloak_url.name
}

# IRSA outputs
output "irsa_role_arn" {
  description = "IAM role ARN for Canvas backend IRSA. Null when IRSA is disabled. The application pipeline uses this ARN to annotate the Kubernetes ServiceAccount."
  value       = var.enable_irsa ? aws_iam_role.canvas_backend[0].arn : null
}

output "ssm_irsa_role_arn_path" {
  description = "SSM parameter path for the Canvas backend IRSA role ARN. Null when IRSA is disabled."
  value       = var.enable_irsa ? aws_ssm_parameter.canvas_irsa_role_arn[0].name : null
}

# Builder agent artefacts bucket outputs
output "builder_agent_artifacts_bucket" {
  description = "S3 bucket name for Canvas builder agent artefacts"
  value       = aws_s3_bucket.builder_agent_artefacts.bucket
}

output "ssm_builder_agent_artifacts_bucket_path" {
  description = "SSM parameter path for the Canvas builder agent artefacts bucket name"
  value       = aws_ssm_parameter.canvas_builder_agent_artifacts_bucket.name
}

# -----------------------------------------------------------------------------
# Canvas Database SSM Parameter Paths
# -----------------------------------------------------------------------------

output "ssm_canvas_db_user_paths" {
  description = "SSM parameter paths for canvas database usernames"
  value       = { for k, v in aws_ssm_parameter.canvas_db_user : k => v.name }
}

output "ssm_canvas_db_password_paths" {
  description = "SSM parameter paths for canvas database passwords"
  value       = { for k, v in aws_ssm_parameter.canvas_db_password : k => v.name }
  sensitive   = true
}

output "ssm_canvas_db_name_paths" {
  description = "SSM parameter paths for canvas database names"
  value       = { for k, v in aws_ssm_parameter.canvas_db_name : k => v.name }
}

# -----------------------------------------------------------------------------
# Codegen-Apps Outputs (null when enable_codegen_apps = false)
# -----------------------------------------------------------------------------

output "codegen_apps_cluster_name" {
  description = "Name of the codegen-apps ECS cluster"
  value       = try(aws_ecs_cluster.codegen_apps[0].name, null)
}

output "codegen_apps_cluster_arn" {
  description = "ARN of the codegen-apps ECS cluster"
  value       = try(aws_ecs_cluster.codegen_apps[0].arn, null)
}

output "codegen_apps_alb_dns_name" {
  description = "DNS name of the codegen-apps ALB"
  value       = try(aws_lb.codegen_apps[0].dns_name, null)
}

output "codegen_apps_alb_https_listener_arn" {
  description = "ARN of the HTTPS listener on the codegen-apps ALB"
  value       = try(aws_lb_listener.codegen_apps_https[0].arn, null)
}

output "codegen_apps_task_role_arn" {
  description = "ARN of the shared codegen-apps task role"
  value       = try(aws_iam_role.codegen_apps_task[0].arn, null)
}

output "codegen_apps_task_execution_role_arn" {
  description = "ARN of the codegen-apps ECS task-execution role"
  value       = try(aws_iam_role.codegen_apps_task_execution[0].arn, null)
}

output "codegen_apps_log_group_name" {
  description = "Shared CloudWatch log group name for codegen-app tasks"
  value       = try(aws_cloudwatch_log_group.codegen_apps[0].name, null)
}

output "codegen_apps_base_domain" {
  description = "Resolved base domain used to compose codegen-app host names"
  value       = try(local.codegen_apps_base_domain, null)
}

# =============================================================================
# Canvas Module Aurora Database Outputs
# =============================================================================

output "canvas_database_names" {
  description = "Canvas database names by logical key"
  value       = { for k, v in local.canvas_databases_resolved : k => v.database_name }
  sensitive   = true
}

output "canvas_database_host" {
  description = "Canvas database host (Aurora endpoint)"
  value       = var.aurora_endpoint
  sensitive   = true
}

output "canvas_database_port" {
  description = "Canvas database port"
  value       = var.postgresql_port
  sensitive   = true
}

output "canvas_database_users" {
  description = "Canvas database usernames by logical key"
  value       = { for k, v in local.canvas_databases_resolved : k => v.db_user }
  sensitive   = true
}

output "canvas_database_passwords" {
  description = "Canvas database passwords by logical key"
  value       = { for k, v in local.canvas_databases_resolved : k => v.db_password }
  sensitive   = true
}

output "canvas_web_manager_role_id" {
  description = "Keycloak role ID for canvas-web-core manager"
  value       = keycloak_role.canvas_manager.id
}

output "canvas_web_viewer_role_id" {
  description = "Keycloak role ID for canvas-web-core viewer"
  value       = keycloak_role.canvas_viewer.id
}

output "canvas_backend_manager_role_id" {
  description = "Keycloak role ID for canvas-backend-core manager"
  value       = keycloak_role.canvas_backend_manager.id
}

output "canvas_backend_viewer_role_id" {
  description = "Keycloak role ID for canvas-backend-core viewer"
  value       = keycloak_role.canvas_backend_viewer.id
}