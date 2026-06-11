# =============================================================================
# Namespace Outputs
# =============================================================================

output "namespace" {
  description = "Kubernetes namespace where Milvus is deployed"
  value       = kubernetes_namespace.milvus.metadata[0].name
}

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

# =============================================================================
# EKS Cluster (from SSM)
# =============================================================================

output "eks_cluster_name" {
  description = "EKS cluster name (resolved from SSM)"
  value       = local.eks_cluster_name
  sensitive   = true
}

# =============================================================================
# Milvus Service Outputs
# =============================================================================

output "milvus_service_endpoint" {
  description = "Milvus service endpoint for internal cluster access"
  value       = "${var.milvus_release_name}.${kubernetes_namespace.milvus.metadata[0].name}.svc.cluster.local:${var.milvus_service_port}"
}

output "milvus_service_name" {
  description = "Milvus Kubernetes service name"
  value       = var.milvus_release_name
}

output "milvus_service_port" {
  description = "Milvus service port"
  value       = var.milvus_service_port
}

output "helm_release_status" {
  description = "Status of the Milvus Helm release"
  value       = helm_release.milvus.status
}

output "helm_release_version" {
  description = "Version of the Milvus Helm chart deployed"
  value       = helm_release.milvus.version
}

# =============================================================================
# S3 Bucket Outputs
# =============================================================================

output "s3_bucket_name" {
  description = "Name of the S3 bucket used for Milvus storage"
  value       = var.create_s3_bucket ? aws_s3_bucket.milvus[0].id : var.s3_bucket_name
}

output "s3_bucket_arn" {
  description = "ARN of the S3 bucket used for Milvus storage"
  value       = var.create_s3_bucket ? aws_s3_bucket.milvus[0].arn : "arn:aws:s3:::${var.s3_bucket_name}"
}

output "s3_bucket_region" {
  description = "Region of the S3 bucket"
  value       = var.aws_region
}

# =============================================================================
# IAM Outputs
# =============================================================================

output "milvus_iam_role_arn" {
  description = "ARN of the IAM role for Milvus service account (IRSA)"
  value       = var.s3_use_iam_role ? aws_iam_role.milvus[0].arn : null
}

output "milvus_iam_policy_arn" {
  description = "ARN of the IAM policy for Milvus S3 access"
  value       = aws_iam_policy.milvus_s3.arn
}

# =============================================================================
# Storage Class Outputs
# =============================================================================

output "storage_class_name" {
  description = "Name of the storage class created for Milvus etcd"
  value       = var.create_storage_class ? kubernetes_storage_class.ebs_gp3[0].metadata[0].name : var.storage_class_name
}

# =============================================================================
# Connection Information
# =============================================================================

output "milvus_connection_info" {
  description = "Connection information for Milvus clients"
  value = {
    host = "${var.milvus_release_name}.${kubernetes_namespace.milvus.metadata[0].name}.svc.cluster.local"
    port = var.milvus_service_port
    uri  = "http://${var.milvus_release_name}.${kubernetes_namespace.milvus.metadata[0].name}.svc.cluster.local:${var.milvus_service_port}"
  }
}

# =============================================================================
# Dynamic URL Outputs
# =============================================================================

output "domain_name" {
  description = "Base domain name used for URL construction"
  value       = local.resolved_domain_name
}

output "milvus_external_url" {
  description = "External URL for Milvus access (e.g., https://devops03.app-coe.com/milvus)"
  value       = local.milvus_external_url
}

# =============================================================================
# Node Group Outputs
# =============================================================================

output "node_group_id" {
  description = "ID of the Milvus dedicated node group"
  value       = aws_eks_node_group.milvus.id
}

output "node_group_arn" {
  description = "ARN of the Milvus dedicated node group"
  value       = aws_eks_node_group.milvus.arn
}

output "node_group_status" {
  description = "Status of the Milvus dedicated node group"
  value       = aws_eks_node_group.milvus.status
}

output "launch_template_id" {
  description = "ID of the launch template used for Milvus nodes"
  value       = aws_launch_template.milvus_nodes.id
}

output "launch_template_latest_version" {
  description = "Latest version number of the Milvus node launch template"
  value       = aws_launch_template.milvus_nodes.latest_version
}