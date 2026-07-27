# =============================================================================
# Local Variables
# =============================================================================

locals {
  # SSM prefix consistent with other modules
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS cluster name from variable or SSM
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value

  # Domain name from variable or SSM
  domain_name = var.domain_name != "" ? var.domain_name : try(data.aws_ssm_parameter.domain_name[0].value, "")

  # URL subdomain for external access
  # Priority: 1) url_subdomain variable, 2) SSM subdomain_name (from Foundation), 3) environment_name
  url_subdomain = (
    var.url_subdomain != "" ? var.url_subdomain : 
    try(data.aws_ssm_parameter.subdomain_name[0].value, var.environment_name)
  )

  # Common tags for all resources
  common_tags = merge(
    {
      EnvironmentName = var.environment_name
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

  # Determine if we need to read Aurora SSM parameters
  # True when: external database mode AND no custom database_url provided
  needs_aurora = (var.litellm_database_mode == "external" || var.litellm_use_database) && var.litellm_database_url == ""

  # Database URL - only relevant for "external" mode (Aurora)
  # Assembled from individual Aurora SSM parameters to avoid coupling the Aurora
  # module to LiteLLM-specific naming.
  # Username, password, and database name are URL-encoded to handle reserved
  # characters (@, :, /, #, etc.) that would otherwise break the URL.
  _aurora_url_from_ssm = local.needs_aurora ? format(
    "postgresql://%s:%s@%s:%s/%s",
    urlencode(data.aws_ssm_parameter.aurora_master_username[0].value),
    urlencode(data.aws_ssm_parameter.aurora_master_password[0].value),
    data.aws_ssm_parameter.aurora_endpoint[0].value,
    data.aws_ssm_parameter.aurora_port[0].value,
    urlencode(var.litellm_database_name)
  ) : ""

  database_url = local.effective_database_mode == "external" ? (
    var.litellm_database_url != "" ? var.litellm_database_url : local._aurora_url_from_ssm
  ) : ""

  # Embedded PostgreSQL - enabled only for "embedded" mode
  use_embedded_postgresql = local.effective_database_mode == "embedded"

  # Image configuration
  # If custom repository is provided, use it; otherwise use official ghcr.io image
  litellm_image_repository = var.litellm_image_repository != "" ? var.litellm_image_repository : "ghcr.io/berriai/litellm"

  # Authentication credentials (use provided or auto-generated)
  # Master key must start with "sk-" – LiteLLM enforces this prefix for
  # authentication on admin endpoints (/key/*, /team/*, /model/*, etc.).
  litellm_master_key  = var.litellm_master_key != "" ? var.litellm_master_key : "sk-${random_password.litellm_master_key[0].result}"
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
  effective_health_check_path = var.litellm_root_path != "" ? "${trimsuffix(var.litellm_root_path, "/")}${var.litellm_health_check_path}" : var.litellm_health_check_path

  # Service Account configuration
  # When IRSA is enabled, Terraform creates the SA (Helm should not)
  # When IRSA is disabled, Helm creates the SA as usual
  litellm_helm_sa_create = !var.enable_irsa

  # Dynatrace OTLP endpoint derived from the API URL
  # Input:  https://<env-id>.live.dynatrace.com/api
  # Output: https://<env-id>.live.dynatrace.com/api/v2/otlp
  dynatrace_otlp_endpoint = var.enable_dynatrace_otel ? "${trimsuffix(var.dynatrace_api_url, "/")}/v2/otlp" : ""

  # Observability: LiteLLM callback configuration
  # Prometheus is always enabled; OTEL is conditional on Dynatrace integration
  litellm_settings = {
    callbacks        = distinct(concat(var.enable_dynatrace_otel ? ["otel"] : [], ["prometheus"]))
    service_callback = ["prometheus"]
    success_callback = ["prometheus"]
    failure_callback = ["prometheus"]
  }
}
