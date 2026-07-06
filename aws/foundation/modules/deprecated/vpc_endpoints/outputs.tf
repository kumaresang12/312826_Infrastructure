output "security_group_id" {
  description = "Security group ID for VPC endpoints"
  value       = aws_security_group.vpc_endpoints.id
}

output "eks_endpoint_id" {
  description = "EKS VPC endpoint ID"
  value       = var.enable_eks_endpoint ? aws_vpc_endpoint.eks[0].id : null
}

output "ec2_endpoint_id" {
  description = "EC2 VPC endpoint ID"
  value       = var.enable_ec2_endpoint ? aws_vpc_endpoint.ec2[0].id : null
}

output "ecr_dkr_endpoint_id" {
  description = "ECR DKR VPC endpoint ID"
  value       = var.enable_ecr_dkr_endpoint ? aws_vpc_endpoint.ecr_dkr[0].id : null
}

output "ecr_api_endpoint_id" {
  description = "ECR API VPC endpoint ID"
  value       = var.enable_ecr_api_endpoint ? aws_vpc_endpoint.ecr_api[0].id : null
}

output "s3_endpoint_id" {
  description = "S3 VPC endpoint ID"
  value       = var.enable_s3_endpoint ? aws_vpc_endpoint.s3[0].id : null
}

output "logs_endpoint_id" {
  description = "CloudWatch Logs VPC endpoint ID"
  value       = var.enable_logs_endpoint ? aws_vpc_endpoint.logs[0].id : null
}

output "sts_endpoint_id" {
  description = "STS VPC endpoint ID"
  value       = var.enable_sts_endpoint ? aws_vpc_endpoint.sts[0].id : null
}