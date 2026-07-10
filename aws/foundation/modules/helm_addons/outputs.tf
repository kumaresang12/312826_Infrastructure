output "aws_load_balancer_controller_iam_role_arn" {
  description = "ARN of IAM role for AWS Load Balancer Controller"
  value       = var.enable_aws_load_balancer_controller ? aws_iam_role.aws_load_balancer_controller[0].arn : null
}

output "external_dns_iam_role_arn" {
  description = "ARN of IAM role for ExternalDNS"
  value       = var.enable_external_dns ? aws_iam_role.external_dns[0].arn : null
}

output "cert_manager_iam_role_arn" {
  description = "ARN of IAM role for cert-manager"
  value       = var.enable_cert_manager && var.cert_manager_enable_route53 ? aws_iam_role.cert_manager[0].arn : null
}

output "cluster_autoscaler_iam_role_arn" {
  description = "ARN of IAM role for Cluster Autoscaler"
  value       = var.enable_cluster_autoscaler ? aws_iam_role.cluster_autoscaler[0].arn : null
}

output "aws_load_balancer_controller_status" {
  description = "Status of AWS Load Balancer Controller Helm release"
  value       = var.enable_aws_load_balancer_controller ? helm_release.aws_load_balancer_controller[0].status : "not_installed"
}

output "external_dns_status" {
  description = "Status of ExternalDNS Helm release"
  value       = var.enable_external_dns ? helm_release.external_dns[0].status : "not_installed"
}

output "cert_manager_status" {
  description = "Status of cert-manager Helm release"
  value       = var.enable_cert_manager ? helm_release.cert_manager[0].status : "not_installed"
}

output "cluster_autoscaler_status" {
  description = "Status of Cluster Autoscaler Helm release"
  value       = var.enable_cluster_autoscaler ? helm_release.cluster_autoscaler[0].status : "not_installed"
}

output "metrics_server_status" {
  description = "Status of Metrics Server Helm release"
  value       = var.enable_metrics_server ? helm_release.metrics_server[0].status : "not_installed"
}

output "reloader_status" {
  description = "Status of Stakater Reloader Helm release"
  value       = var.enable_reloader ? helm_release.reloader[0].status : "not_installed"
}

output "secrets_store_csi_driver_status" {
  description = "Status of Secrets Store CSI Driver Helm release"
  value       = helm_release.secrets_store_csi_driver.status
}

output "secrets_store_csi_provider_aws_status" {
  description = "Status of Secrets Store CSI Driver Provider AWS Helm release"
  value       = helm_release.secrets_store_csi_driver_provider_aws.status
}

output "default_storage_class" {
  description = "Name of the default encrypted storage class"
  value       = var.create_default_storage_class ? kubernetes_storage_class_v1.gp3_encrypted[0].metadata[0].name : "gp2"
}

output "storage_classes_created" {
  description = "List of storage classes created"
  value       = var.create_default_storage_class ? ["gp3-encrypted (default)", "gp2-encrypted"] : []
}
