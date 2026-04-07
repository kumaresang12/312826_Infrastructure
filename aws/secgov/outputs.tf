# =============================================================================
# SecGov Module Outputs
# =============================================================================

output "s3_bucket_name" {
  description = "S3 bucket name for Evidence API"
  value       = var.enable_s3 ? module.s3[0].bucket_name : null
}

output "s3_bucket_arn" {
  description = "S3 bucket ARN for Evidence API"
  value       = var.enable_s3 ? module.s3[0].bucket_arn : null
}

output "irsa_role_arn" {
  description = "IAM Role ARN for IRSA (EKS pod access to S3)"
  value       = var.enable_s3 ? module.s3[0].irsa_role_arn : null
}

output "irsa_role_name" {
  description = "IAM Role name for IRSA (EKS pod access to S3)"
  value       = var.enable_s3 ? module.s3[0].irsa_role_name : null
}

output "service_account_name" {
  description = "Kubernetes ServiceAccount name for the Evidence API"
  value       = var.enable_s3 ? module.s3[0].service_account_name : null
}

output "namespace" {
  description = "Kubernetes namespace for the Evidence API"
  value       = var.enable_s3 ? module.s3[0].namespace : null
}

output "keycloak_realm_name" {
  description = "Name of the created Keycloak tenant realm (null when enable_tenant_setup = false)"
  value       = var.enable_tenant_setup ? module.keycloak_tenant[0].realm_name : null
}

output "keycloak_url" {
  description = "Keycloak external URL for the Evidence API (null when enable_tenant_setup = false)"
  value       = var.enable_tenant_setup ? local.keycloak_external_url : null
  sensitive   = true
}

output "keycloak_issuer_url" {
  description = "Keycloak OIDC issuer URL for Evidence API token validation (null when enable_tenant_setup = false)"
  value       = var.enable_tenant_setup ? "${local.keycloak_external_url}/realms/${module.keycloak_tenant[0].realm_name}" : null
  sensitive   = true
}
