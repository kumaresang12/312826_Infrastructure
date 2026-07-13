# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes Milvus configuration to SSM for consumption by:
# - Application deployments
# - ConfigMap generation pipelines
# - Other dependent services
# =============================================================================

# -----------------------------------------------------------------------------
# Milvus Service Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "milvus_namespace" {
  name        = "${local.ssm_prefix}/milvus/namespace"
  type        = "String"
  value       = kubernetes_namespace.milvus.metadata[0].name
  description = "Kubernetes namespace where Milvus is deployed"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_external_url" {
  count = local.milvus_external_url != "" ? 1 : 0

  name        = "${local.ssm_prefix}/milvus/external_url"
  type        = "String"
  value       = local.milvus_external_url
  description = "Milvus external URL for API access"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_endpoint" {
  name        = "${local.ssm_prefix}/milvus/endpoint"
  type        = "String"
  value       = "${var.milvus_release_name}.${kubernetes_namespace.milvus.metadata[0].name}.svc.cluster.local:${var.milvus_service_port}"
  description = "Milvus internal service endpoint"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_host" {
  name        = "${local.ssm_prefix}/milvus/host"
  type        = "String"
  value       = "${var.milvus_release_name}.${kubernetes_namespace.milvus.metadata[0].name}.svc.cluster.local"
  description = "Milvus internal service host"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_port" {
  name        = "${local.ssm_prefix}/milvus/port"
  type        = "String"
  value       = tostring(var.milvus_service_port)
  description = "Milvus service port"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

# -----------------------------------------------------------------------------
# S3 Bucket Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "milvus_s3_bucket" {
  name        = "${local.ssm_prefix}/milvus/s3_bucket"
  type        = "String"
  value       = var.create_s3_bucket ? aws_s3_bucket.milvus[0].id : var.s3_bucket_name
  description = "S3 bucket used for Milvus storage"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_s3_bucket_arn" {
  name        = "${local.ssm_prefix}/milvus/s3_bucket_arn"
  type        = "String"
  value       = var.create_s3_bucket ? aws_s3_bucket.milvus[0].arn : "arn:aws:s3:::${var.s3_bucket_name}"
  description = "ARN of S3 bucket used for Milvus storage"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

# -----------------------------------------------------------------------------
# IAM Role Outputs (for IRSA)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "milvus_iam_role_arn" {
  count = var.s3_use_iam_role ? 1 : 0

  name        = "${local.ssm_prefix}/milvus/iam_role_arn"
  type        = "String"
  value       = aws_iam_role.milvus[0].arn
  description = "IAM role ARN for Milvus service account (IRSA)"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

# -----------------------------------------------------------------------------
# Helm Release Metadata
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "milvus_helm_version" {
  name        = "${local.ssm_prefix}/milvus/helm_version"
  type        = "String"
  value       = helm_release.milvus.version
  description = "Deployed Milvus Helm chart version"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_helm_status" {
  name        = "${local.ssm_prefix}/milvus/helm_status"
  type        = "String"
  value       = helm_release.milvus.status
  description = "Milvus Helm release status"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

# =============================================================================
# milvus-backup Tool Outputs (only written when enable_milvus_backup = true)
# =============================================================================
# Downstream consumers (runbooks, restore jobs, alerting) can discover the
# backup tool endpoint and bucket via SSM without needing Terraform state.
# =============================================================================

resource "aws_ssm_parameter" "milvus_backup_namespace" {
  count = var.enable_milvus_backup ? 1 : 0

  name        = "${local.ssm_prefix}/milvus-backup/namespace"
  type        = "String"
  value       = kubernetes_namespace.milvus_backup[0].metadata[0].name
  description = "Kubernetes namespace where the milvus-backup tool is deployed"

  tags = local.milvus_backup_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_backup_endpoint" {
  count = var.enable_milvus_backup ? 1 : 0

  name        = "${local.ssm_prefix}/milvus-backup/endpoint"
  type        = "String"
  value       = "http://${var.milvus_backup_release_name}.${var.milvus_backup_namespace}.svc.cluster.local:${var.milvus_backup_service_port}"
  description = "Internal REST API endpoint of the milvus-backup server"

  tags = local.milvus_backup_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_backup_image" {
  count = var.enable_milvus_backup ? 1 : 0

  name        = "${local.ssm_prefix}/milvus-backup/image"
  type        = "String"
  value       = var.milvus_backup_image
  description = "Container image (with tag) of the deployed milvus-backup server"

  tags = local.milvus_backup_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_backup_bucket" {
  count = var.enable_milvus_backup ? 1 : 0

  name        = "${local.ssm_prefix}/milvus-backup/s3_bucket"
  type        = "String"
  value       = local.milvus_backup_target_bucket
  description = "S3 bucket used by the milvus-backup tool"

  tags = local.milvus_backup_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_backup_root_path" {
  count = var.enable_milvus_backup ? 1 : 0

  name        = "${local.ssm_prefix}/milvus-backup/s3_root_path"
  type        = "String"
  value       = local.milvus_backup_prefix
  description = "Root prefix within the backup bucket where Milvus backups are written"

  tags = local.milvus_backup_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

resource "aws_ssm_parameter" "milvus_backup_iam_role_arn" {
  count = var.enable_milvus_backup ? 1 : 0

  name        = "${local.ssm_prefix}/milvus-backup/iam_role_arn"
  type        = "String"
  value       = aws_iam_role.milvus_backup[0].arn
  description = "IAM role ARN (IRSA) assumed by the milvus-backup ServiceAccount"

  tags = local.milvus_backup_tags

  lifecycle {
    ignore_changes = [insecure_value]
  }
}