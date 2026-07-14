# =============================================================================
# Outputs for Marketplace Submodule
# =============================================================================

output "marketplace_url" {
  description = "Marketplace application URL"
  value       = local.marketplace_external_url
}

output "keycloak_client_id" {
  description = "Keycloak client ID for Marketplace"
  value       = keycloak_openid_client.marketplace.client_id
}

output "keycloak_client_uuid" {
  description = "Keycloak client internal UUID"
  value       = keycloak_openid_client.marketplace.id
}

output "keycloak_backend_client_uuid" {
  description = "Keycloak client internal UUID for Marketplace backend client"
  value       = keycloak_openid_client.marketplace_backend.id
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
  description = "Keycloak OIDC issuer URL for Marketplace"
  value       = "${var.keycloak_external_url}/realms/${var.keycloak_realm_name}"
  sensitive   = true
}

output "backend_admin_role" {
  description = "Name of the Marketplace Backend admin role created in Keycloak"
  value       = keycloak_role.marketplace_backend_admin.name
}

# SSM Parameter paths
output "ssm_client_id_path" {
  description = "SSM parameter path for Marketplace Keycloak client ID"
  value       = aws_ssm_parameter.marketplace_client_id.name
}

output "ssm_keycloak_realm_path" {
  description = "SSM parameter path for Marketplace Keycloak realm"
  value       = aws_ssm_parameter.marketplace_keycloak_realm.name
}

output "ssm_keycloak_url_path" {
  description = "SSM parameter path for Marketplace Keycloak URL"
  value       = aws_ssm_parameter.marketplace_keycloak_url.name
}

output "keycloak_backend_client_id" {
  description = "Keycloak client ID (string) for the Marketplace Backend client"
  value       = keycloak_openid_client.marketplace_backend.client_id
}

output "marketplace_backend_manager_role_id" {
  description = "Keycloak role ID for the Marketplace Backend manager client role"
  value       = keycloak_role.marketplace_backend_manager.id
}

output "marketplace_backend_admin_role_id" {
  description = "Keycloak role ID for the Marketplace Backend admin client role"
  value       = keycloak_role.marketplace_backend_admin.id
}

output "marketplace_backend_contributor_role_id" {
  description = "Keycloak role ID for the Marketplace Backend contributor client role"
  value       = keycloak_role.marketplace_backend_contributor.id
}

output "marketplace_backend_reviewer_role_id" {
  description = "Keycloak role ID for the Marketplace Backend reviewer client role"
  value       = keycloak_role.marketplace_backend_reviewer.id
}

output "marketplace_backend_user_role_id" {
  description = "Keycloak role ID for the Marketplace Backend user client role"
  value       = keycloak_role.marketplace_backend_user.id
}

output "marketplace_backend_viewer_role_id" {
  description = "Keycloak role ID for the Marketplace Backend viewer client role"
  value       = keycloak_role.marketplace_backend_viewer.id
}

# =============================================================================
# CDN Outputs
# =============================================================================

output "cdn_distribution_id" {
  description = "CloudFront distribution ID for marketplace CDN"
  value       = aws_cloudfront_distribution.marketplace.id
}

output "cdn_distribution_domain" {
  description = "CloudFront distribution domain for marketplace CDN"
  value       = aws_cloudfront_distribution.marketplace.domain_name
}

output "s3_bucket_name" {
  description = "S3 bucket name for marketplace storage"
  value       = aws_s3_bucket.marketplace.bucket
}

output "marketplace_admin_client_role_id" {
  description = "Keycloak role ID for marketplace-web admin client role"
  value       = keycloak_role.marketplace_admin_client.id
}

output "marketplace_contributor_client_role_id" {
  description = "Keycloak role ID for marketplace-web contributor client role"
  value       = keycloak_role.marketplace_contributor_client.id
}

output "marketplace_reviewer_client_role_id" {
  description = "Keycloak role ID for marketplace-web reviewer client role"
  value       = keycloak_role.marketplace_reviewer_client.id
}

output "marketplace_user_client_role_id" {
  description = "Keycloak role ID for marketplace-web user client role"
  value       = keycloak_role.marketplace_user_client.id
}

output "marketplace_backend_admin_role_id" {
  description = "Keycloak role ID for marketplace-backend-core admin role"
  value       = keycloak_role.marketplace_backend_admin.id
}

output "marketplace_backend_contributor_role_id" {
  description = "Keycloak role ID for marketplace-backend-core contributor role"
  value       = keycloak_role.marketplace_backend_contributor.id
}

output "marketplace_backend_reviewer_role_id" {
  description = "Keycloak role ID for marketplace-backend-core reviewer role"
  value       = keycloak_role.marketplace_backend_reviewer.id
}

output "marketplace_backend_user_role_id" {
  description = "Keycloak role ID for marketplace-backend-core user role"
  value       = keycloak_role.marketplace_backend_user.id
}
