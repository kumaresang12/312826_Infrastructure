output "cluster_name" {
  description = "IH-Agents EKS cluster name"
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "IH-Agents EKS cluster API endpoint"
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64 encoded CA certificate"
  value       = module.eks.cluster_certificate_authority_data
  sensitive   = true
}

output "oidc_provider_arn" {
  description = "OIDC provider ARN for IRSA"
  value       = module.eks.oidc_provider_arn
}

output "oidc_provider_url" {
  description = "OIDC provider URL (without https://)"
  value       = module.eks.oidc_provider_url
}

output "alb_arn" {
  description = "Internal ALB ARN"
  value       = aws_lb.ih_agents.arn
}

output "alb_dns_name" {
  description = "Internal ALB DNS name"
  value       = aws_lb.ih_agents.dns_name
}

output "alb_listener_arn" {
  description = "HTTP listener ARN (pipeline attaches per-agent rules here)"
  value       = aws_lb_listener.http.arn
}

output "alb_security_group_id" {
  description = "ALB security group ID"
  value       = aws_security_group.alb.id
}

output "node_role_arn" {
  description = "EKS node group IAM role ARN"
  value       = module.eks.node_group_iam_role_arn
}
