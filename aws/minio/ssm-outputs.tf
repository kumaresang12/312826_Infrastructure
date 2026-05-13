# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes MinIO configuration to SSM so other services can use it.
# =============================================================================

resource "aws_ssm_parameter" "minio_endpoint" {
  name        = "${local.ssm_prefix}/minio/endpoint"
  description = "MinIO internal endpoint host and port"
  type        = "String"
  value       = "${var.minio_release_name}.${var.minio_namespace}.svc.cluster.local:${var.minio_service_port}"
  tags        = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["CreatedDate"],
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "minio_console_endpoint" {
  name        = "${local.ssm_prefix}/minio/console_endpoint"
  description = "MinIO Console internal endpoint host and port"
  type        = "String"
  value       = "${var.minio_release_name}-console.${var.minio_namespace}.svc.cluster.local:${var.minio_console_port}"
  tags        = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["CreatedDate"],
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "minio_root_user" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/minio/root_user"
  description = "MinIO root user"
  type        = "SecureString"
  value       = var.minio_root_user
  tags        = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["CreatedDate"],
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "minio_root_password" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/minio/root_password"
  description = "MinIO root password"
  type        = "SecureString"
  value       = local.minio_root_password
  tags        = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["CreatedDate"],
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# S3-compatible Access Key credentials (Service Account)
# -----------------------------------------------------------------------------
# These are the credentials for S3 API access via the service account.
# Use these instead of root credentials for application access.

resource "aws_ssm_parameter" "minio_access_key" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/minio/access_key"
  description = "MinIO Access Key ID for S3 API access"
  type        = "SecureString"
  value       = var.minio_access_key_id
  tags        = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["CreatedDate"],
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "minio_secret_key" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/minio/secret_key"
  description = "MinIO Access Key Secret for S3 API access"
  type        = "SecureString"
  value       = local.minio_access_key_secret
  tags        = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["CreatedDate"],
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# MinIO API Subdomain URL (for presigned URLs)
# -----------------------------------------------------------------------------
# Applications should use this URL as the MinIO endpoint when generating
# presigned URLs. Only created when a dedicated subdomain is configured.

resource "aws_ssm_parameter" "minio_api_subdomain_url" {
  count       = var.enable_minio_api_subdomain && var.domain_name != "" ? 1 : 0
  name        = "${local.ssm_prefix}/minio/api_subdomain_url"
  description = "MinIO API dedicated subdomain URL for presigned URLs"
  type        = "String"
  value       = "https://${var.environment_name}-minio.${var.domain_name}"
  tags        = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["CreatedDate"],
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "minio_api_subdomain" {
  count       = var.enable_minio_api_subdomain && var.domain_name != "" ? 1 : 0
  name        = "${local.ssm_prefix}/minio/api_subdomain"
  description = "MinIO API dedicated subdomain hostname (without https://)"
  type        = "String"
  value       = "${var.environment_name}-minio.${var.domain_name}"
  tags        = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["CreatedDate"],
      tags["EnvironmentType"],
    ]
  }
}
