resource "aws_ssm_parameter" "cluster_name" {
  name        = "${local.ssm_prefix}/ih-agents-eks/cluster_name"
  type        = "String"
  value       = module.eks.cluster_name
  description = "IH-Agents EKS cluster name"
  overwrite   = true
  tags        = var.tags
}

resource "aws_ssm_parameter" "cluster_endpoint" {
  name        = "${local.ssm_prefix}/ih-agents-eks/cluster_endpoint"
  type        = "String"
  value       = module.eks.cluster_endpoint
  description = "IH-Agents EKS cluster API endpoint"
  overwrite   = true
  tags        = var.tags
}

resource "aws_ssm_parameter" "oidc_provider_arn" {
  name        = "${local.ssm_prefix}/ih-agents-eks/oidc_provider_arn"
  type        = "String"
  value       = module.eks.oidc_provider_arn
  description = "IH-Agents EKS OIDC provider ARN for IRSA"
  overwrite   = true
  tags        = var.tags
}

resource "aws_ssm_parameter" "alb_listener_arn" {
  name        = "${local.ssm_prefix}/ih-agents-eks/alb_listener_arn"
  type        = "String"
  value       = aws_lb_listener.http.arn
  description = "IH-Agents internal ALB HTTP listener ARN (pipeline adds per-agent rules here)"
  overwrite   = true
  tags        = var.tags
}

resource "aws_ssm_parameter" "alb_dns_name" {
  name        = "${local.ssm_prefix}/ih-agents-eks/alb_dns_name"
  type        = "String"
  value       = aws_lb.ih_agents.dns_name
  description = "IH-Agents internal ALB DNS name"
  overwrite   = true
  tags        = var.tags
}
