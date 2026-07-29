# =============================================================================
# Outputs for Talent Acquisition Submodule
# =============================================================================

output "talent_acquisition_url" {
  description = "Talent Acquisition application URL"
  value       = local.talent_acquisition_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Talent Acquisition"
  value       = keycloak_openid_client.talent_acquisition.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.talent_acquisition.id
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID (string) for Talent Acquisition Backend"
  value       = keycloak_openid_client.talent_acquisition_backend.client_id
}

output "keycloak_backend_client_uuid" {
  description = "Keycloak client internal UUID for Talent Acquisition Backend"
  value       = keycloak_openid_client.talent_acquisition_backend.id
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
  description = "Keycloak OIDC issuer URL for Talent Acquisition"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Talent Acquisition Keycloak client ID"
  value       = aws_ssm_parameter.talent_acquisition_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Talent Acquisition Keycloak realm"
  value       = aws_ssm_parameter.talent_acquisition_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Talent Acquisition Keycloak URL"
  value       = aws_ssm_parameter.talent_acquisition_keycloak_url.name
}

# IRSA outputs
output "irsa_role_arn" {
  description = "IAM role ARN for Talent Acquisition IRSA"
  value       = aws_iam_role.talent_acquisition.arn
}

output "kms_key_arn" {
  description = "KMS key ARN for Talent Acquisition Secrets Manager encryption"
  value       = aws_kms_key.talent_acquisition_secrets.arn
}

# S3 outputs
output "s3_bucket_name" {
  description = "S3 bucket name for Talent Acquisition object storage"
  value       = aws_s3_bucket.talent_acquisition.bucket
}

output "s3_bucket_arn" {
  description = "S3 bucket ARN for Talent Acquisition object storage"
  value       = aws_s3_bucket.talent_acquisition.arn
}

# Keycloak role ID outputs (used by cross-products for riai_default_group_roles)
output "talent_acquisition_manager_role_id" {
  description = "Keycloak role ID for talent-acquisition web manager"
  value       = keycloak_role.talent_acquisition_manager.id
}

output "talent_acquisition_viewer_role_id" {
  description = "Keycloak role ID for talent-acquisition web viewer"
  value       = keycloak_role.talent_acquisition_viewer.id
}

output "talent_acquisition_backend_manager_role_id" {
  description = "Keycloak role ID for talent-acquisition backend manager"
  value       = keycloak_role.talent_acquisition_backend_manager.id
}

output "talent_acquisition_backend_viewer_role_id" {
  description = "Keycloak role ID for talent-acquisition backend viewer"
  value       = keycloak_role.talent_acquisition_backend_viewer.id
}
