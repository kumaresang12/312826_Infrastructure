# =============================================================================
# Local Variables
# =============================================================================

locals {
  # SSM prefix consistent with other modules
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS cluster name from variable or SSM
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value

  # Common tags for all resources
  common_tags = merge(
    {
      EnvironmentName = var.environment_name
      EnvironmentType = var.environment_type
      Application     = "litellm"
      ClientId        = var.client_id
      Product         = var.product
      Owner           = var.owner
      ManagedBy       = var.managed_by
    },
    var.tags
  )

  # LiteLLM connection info
  litellm_host = "${var.litellm_release_name}.${var.litellm_namespace}.svc.cluster.local"
  litellm_port = var.litellm_service_port
  litellm_url  = "http://${local.litellm_host}:${local.litellm_port}"

  # Database mode resolution (new variable takes precedence over deprecated)
  # If litellm_database_mode is explicitly set (not "none"), use it
  # Otherwise fall back to deprecated litellm_use_database for backward compatibility
  effective_database_mode = var.litellm_database_mode != "none" ? var.litellm_database_mode : (
    var.litellm_use_database ? "external" : "none"
  )

  # Database URL - only relevant for "external" mode (Aurora)
  database_url = local.effective_database_mode == "external" ? (
    var.litellm_database_url != "" ? var.litellm_database_url : try(data.aws_ssm_parameter.aurora_url[0].value, "")
  ) : ""

  # Embedded PostgreSQL - enabled only for "embedded" mode
  use_embedded_postgresql = local.effective_database_mode == "embedded"

  # Custom image configuration
  # ECR URL is constructed from account ID and region (repo created by CI/CD action)
  ecr_registry_url = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${data.aws_region.current.name}.amazonaws.com"
  
  # When using custom image, repository is the ECR URL; otherwise use official ghcr.io
  litellm_image_repository = var.litellm_use_custom_image ? (
    "${local.ecr_registry_url}/${var.litellm_ecr_repository_name}"
  ) : "ghcr.io/berriai/litellm"

  # Image tag: use custom tag if specified, otherwise fall back to litellm_image_tag
  litellm_effective_image_tag = var.litellm_custom_image_tag != "" ? var.litellm_custom_image_tag : var.litellm_image_tag

  # Authentication credentials (use provided or auto-generated)
  litellm_master_key  = var.litellm_master_key != "" ? var.litellm_master_key : random_password.litellm_master_key[0].result
  litellm_ui_username = var.litellm_ui_username != "" ? var.litellm_ui_username : random_password.litellm_ui_username[0].result
  litellm_ui_password = var.litellm_ui_password != "" ? var.litellm_ui_password : random_password.litellm_ui_password[0].result

  # ALB Configuration (optional - only if enable_alb_integration is true)
  vpc_id                 = var.enable_alb_integration && !var.use_nginx_ingress ? data.aws_ssm_parameter.vpc_id[0].value : ""
  alb_https_listener_arn = var.enable_alb_integration ? data.aws_ssm_parameter.alb_https_listener_arn[0].value : ""
  
  # Direct mode: forward to LiteLLM NodePort target group
  autoscaling_group_name = var.enable_alb_integration && !var.use_nginx_ingress ? data.aws_ssm_parameter.autoscaling_group_name[0].value : ""
  
  # Nginx mode: forward to nginx-ingress target group
  nginx_ingress_target_group_arn = var.enable_alb_integration && var.use_nginx_ingress ? data.aws_ssm_parameter.nginx_ingress_target_group_arn[0].value : ""

  # Health check path - only used in direct mode
  # In nginx mode, nginx-ingress handles health checks
  effective_health_check_path = var.litellm_root_path != "" ? "${var.litellm_root_path}${var.litellm_health_check_path}" : var.litellm_health_check_path
}
