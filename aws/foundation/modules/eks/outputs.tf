# Cluster Outputs
output "cluster_id" {
  description = "The ID of the EKS cluster"
  value       = aws_eks_cluster.main.id
}

output "cluster_arn" {
  description = "The Amazon Resource Name (ARN) of the cluster"
  value       = aws_eks_cluster.main.arn
}

output "cluster_endpoint" {
  description = "Endpoint for your Kubernetes API server"
  value       = aws_eks_cluster.main.endpoint
}

output "cluster_version" {
  description = "The Kubernetes server version for the cluster"
  value       = aws_eks_cluster.main.version
}

output "cluster_platform_version" {
  description = "Platform version for the cluster"
  value       = aws_eks_cluster.main.platform_version
}

output "cluster_status" {
  description = "Status of the EKS cluster. One of `CREATING`, `ACTIVE`, `DELETING`, `FAILED`"
  value       = aws_eks_cluster.main.status
}

output "cluster_security_group_id" {
  description = "Cluster security group that was created by Amazon EKS for the cluster"
  value       = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

output "additional_security_group_id" {
  description = "ID of the additional security group created for the EKS cluster"
  value       = var.create_additional_security_group ? aws_security_group.additional[0].id : null
}

output "cluster_certificate_authority_data" {
  description = "Base64 encoded certificate data required to communicate with the cluster"
  value       = aws_eks_cluster.main.certificate_authority[0].data
}

# Node Group Outputs (null when Auto Mode is enabled)
output "node_group_arn" {
  description = "Amazon Resource Name (ARN) of the EKS Node Group"
  value       = var.enable_auto_mode ? null : aws_eks_node_group.main[0].arn
}

output "node_group_status" {
  description = "Status of the EKS Node Group"
  value       = var.enable_auto_mode ? null : aws_eks_node_group.main[0].status
}

output "node_group_capacity_type" {
  description = "Type of capacity associated with the EKS Node Group"
  value       = var.enable_auto_mode ? null : aws_eks_node_group.main[0].capacity_type
}

output "node_group_instance_types" {
  description = "Set of instance types associated with the EKS Node Group"
  value       = var.enable_auto_mode ? null : aws_eks_node_group.main[0].instance_types
}

# IAM Role Outputs
output "cluster_iam_role_name" {
  description = "IAM role name associated with EKS cluster"
  value       = aws_iam_role.eks_cluster.name
}

output "cluster_iam_role_arn" {
  description = "IAM role ARN associated with EKS cluster"
  value       = aws_iam_role.eks_cluster.arn
}

output "node_group_iam_role_name" {
  description = "IAM role name associated with EKS node group (Auto Mode node role when enabled)"
  value       = var.enable_auto_mode ? aws_iam_role.auto_mode_nodes[0].name : aws_iam_role.eks_nodes.name
}

output "node_group_iam_role_arn" {
  description = "IAM role ARN associated with EKS node group (Auto Mode node role when enabled)"
  value       = var.enable_auto_mode ? aws_iam_role.auto_mode_nodes[0].arn : aws_iam_role.eks_nodes.arn
}

# OIDC Provider Outputs
output "oidc_provider_arn" {
  description = "ARN of the OIDC Provider for EKS"
  value       = aws_iam_openid_connect_provider.eks.arn
}

output "oidc_provider_url" {
  description = "URL of the OIDC Provider for EKS (without https://)"
  value       = replace(aws_eks_cluster.main.identity[0].oidc[0].issuer, "https://", "")
}

# Access Entry Output
output "access_entry_created" {
  description = "Indicates access entry was created"
  value       = true
  depends_on  = [aws_eks_access_policy_association.admin]
}

# Cluster Name
output "cluster_name" {
  description = "The name of the EKS cluster"
  value       = aws_eks_cluster.main.name
}

# Node Group Name
output "node_group_name" {
  description = "The name of the EKS node group (null when Auto Mode is enabled)"
  value       = var.enable_auto_mode ? null : aws_eks_node_group.main[0].node_group_name
}

# Autoscaling Group Name (for downstream services)
output "node_group_autoscaling_group_name" {
  description = "Name of the autoscaling group for the EKS node group (null when Auto Mode is enabled)"
  value       = var.enable_auto_mode ? null : aws_eks_node_group.main[0].resources[0].autoscaling_groups[0].name
}

# Auto Mode outputs
output "auto_mode_enabled" {
  description = "Whether EKS Auto Mode is enabled"
  value       = var.enable_auto_mode
}

output "auto_mode_node_role_arn" {
  description = "ARN of the Auto Mode node IAM role"
  value       = var.enable_auto_mode ? aws_iam_role.auto_mode_nodes[0].arn : null
}
