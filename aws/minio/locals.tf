# =============================================================================
# Local Values for MinIO
# =============================================================================

locals {
  # SSM Parameter Store prefix
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS cluster name from SSM or variable
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name.value

  # OIDC provider for IRSA
  oidc_provider_arn = data.aws_ssm_parameter.eks_oidc_provider_arn.value
  oidc_provider_url = replace(data.aws_ssm_parameter.eks_oidc_provider_url.value, "https://", "")

  # VPC Configuration
  vpc_id = data.aws_ssm_parameter.vpc_id.value

  # ALB Configuration (optional - only if enable_alb_integration is true)
  alb_https_listener_arn = var.enable_alb_integration ? data.aws_ssm_parameter.alb_https_listener_arn[0].value : ""
  
  # Direct mode: use autoscaling group for target registration
  autoscaling_group_name = var.enable_alb_integration && (!var.use_nginx_ingress || var.enable_minio_api_subdomain) ? data.aws_ssm_parameter.autoscaling_group_name[0].value : ""
  
  # Nginx mode: forward to nginx-ingress target group
  nginx_ingress_target_group_arn = var.enable_alb_integration && var.use_nginx_ingress ? data.aws_ssm_parameter.nginx_ingress_target_group_arn[0].value : ""

  # Subdomain for external URLs (from Foundation SSM, defaults to environment_name)
  subdomain_name = try(data.aws_ssm_parameter.subdomain_name[0].value, var.environment_name)

  # =============================================================================
  # Common tags for all resources
  # =============================================================================
  common_tags = merge(var.tags, {
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
    Application     = "minio"
  })
}
