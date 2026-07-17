# =============================================================================
# LiteLLM Proxy Deployment via Helm Chart
# =============================================================================
# LiteLLM ist ein Proxy für LLM APIs (OpenAI, Azure, Anthropic, etc.)
# Deployed using official Helm Chart from ghcr.io/berriai/litellm-helm
# https://github.com/BerriAI/litellm/pkgs/container/litellm-helm
# =============================================================================

# Generate random master key if not provided
resource "random_password" "litellm_master_key" {
  count   = var.litellm_master_key == "" ? 1 : 0
  length  = 32
  special = true
}

# Generate random UI username if not provided
resource "random_password" "litellm_ui_username" {
  count   = var.litellm_ui_username == "" ? 1 : 0
  length  = 12
  special = false
  upper   = true
  lower   = true
  numeric = true
}

# Generate random UI password if not provided
resource "random_password" "litellm_ui_password" {
  count   = var.litellm_ui_password == "" ? 1 : 0
  length  = 24
  special = true
}

# Namespace für LiteLLM
resource "kubernetes_namespace" "litellm" {
  count = var.create_namespace ? 1 : 0

  metadata {
    name = var.litellm_namespace
    labels = {
      "app.kubernetes.io/name"       = "litellm"
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
  }
}

# LiteLLM Helm Release
resource "helm_release" "litellm" {
  name       = var.litellm_release_name
  repository = "oci://ghcr.io/berriai"
  chart      = "litellm-helm"
  version    = var.litellm_chart_version != "" ? var.litellm_chart_version : null
  namespace  = var.litellm_namespace

  create_namespace = !var.create_namespace

  # Clean up failed releases automatically so a subsequent apply can succeed
  # without manual helm delete intervention.
  cleanup_on_fail = true
  force_update    = false

  # Wait for deployment to complete
  # Set litellm_wait_for_deployment=false for troubleshooting only
  wait    = var.litellm_wait_for_deployment
  timeout = 600

  # Replicas
  set {
    name  = "replicaCount"
    value = var.litellm_replicas
  }

  # Image configuration
  set {
    name  = "image.repository"
    value = local.litellm_image_repository
  }

  set {
    name  = "image.tag"
    value = var.litellm_image_tag
  }

  set {
    name  = "image.pullPolicy"
    value = var.litellm_image_pull_policy
  }

  # Service configuration
  # When ALB integration is enabled, service must be NodePort for ALB to route traffic
  set {
    name  = "service.type"
    value = var.enable_alb_integration ? "NodePort" : var.litellm_service_type
  }

  set {
    name  = "service.port"
    value = var.litellm_service_port
  }

  # ==========================================================================
  # Values - credentials + model/config
  # Credentials are passed via yamlencode (not --set) to avoid Helm's parser
  # misinterpreting special characters such as {, }, (, ), @, ,
  # ==========================================================================
  values = [
    sensitive(yamlencode(merge(
      {
        masterKey = local.litellm_master_key
        envVars = merge(
          {
            LITELLM_MASTER_KEY               = local.litellm_master_key
            UI_USERNAME                      = local.litellm_ui_username
            UI_PASSWORD                      = local.litellm_ui_password
            MCP_TOOL_PREFIX_SEPARATOR        = "_-_"
            LITELLM_MCP_STDIO_EXTRA_COMMANDS = "skillz"
          },
          local.effective_database_mode == "external" && local.database_url != "" ? merge(
            {
              DATABASE_URL = local.database_url
            },
            # Override Helm Chart's default DATABASE_HOST (which points to PostgreSQL)
            # This ensures migrations/provision jobs connect to Aurora, not PostgreSQL
            # Only set these if we're using Aurora SSM parameters (not custom database_url)
            local.needs_aurora ? {
              DATABASE_HOST = data.aws_ssm_parameter.aurora_endpoint[0].value
              DATABASE_PORT = data.aws_ssm_parameter.aurora_port[0].value
              DATABASE_NAME = var.litellm_database_name
              DATABASE_USER = data.aws_ssm_parameter.aurora_master_username[0].value
            } : {}
          ) : {},
          var.litellm_use_redis ? {
            REDIS_URL = var.litellm_redis_url != "" ? var.litellm_redis_url : data.aws_ssm_parameter.redis_url[0].value
          } : {},
          # MCP server API keys (resolved from AWS Secrets Manager)
          local.resolved_mcp_secrets
        )
      },
      # Model and MCP configuration - must be inside proxy_config for Helm chart
      var.litellm_config_yaml == "" ? {
        proxy_config = merge(
          {
            model_list = var.litellm_model_list
            general_settings = {
              master_key = "os.environ/LITELLM_MASTER_KEY"
            }
          },
          # MCP servers configuration (inside proxy_config so it appears in config.yaml)
          # Split into separate conditionals to avoid type mismatch
          length(var.litellm_mcp_servers) > 0 ? { mcp_servers = local.mcp_servers_config } : {},
          length(var.litellm_mcp_servers) > 0 ? { mcp_aliases = local.mcp_aliases_config } : {}
        )
      } : {}
    ))),
    var.litellm_config_yaml != "" ? var.litellm_config_yaml : ""
  ]

  # ==========================================================================
  # Database Configuration
  # ==========================================================================
  # Three modes supported:
  # - "none"     : No database (in-memory, ephemeral)
  # - "embedded" : Helm chart's built-in PostgreSQL
  # - "external" : External PostgreSQL (Aurora)
  # ==========================================================================

  # PostgreSQL configuration is in values block AND explicit set blocks
  # Some Helm Charts require both to properly disable sub-charts

  # Explicit disable/enable via set blocks with string values
  set {
    name  = "postgresql.enabled"
    value = local.use_embedded_postgresql ? "true" : "false"
    #value = "false"
  }

  set {
    name  = "postgresql.install"
    value = local.use_embedded_postgresql ? "true" : "false"
    #value = "false"
  }

  # Controls whether the chart emits its own DATABASE_* env vars pointing at the
  # bundled Bitnami PostgreSQL. When embedded mode is off (external Aurora / none)
  # this MUST be false, otherwise the chart renders DATABASE_HOST/DATABASE_NAME
  # (=<release>-postgresql) in addition to the ones we inject via envVars. The
  # duplicate env entries break the Deployment's strategic-merge $setElementOrder
  # ("cannot patch litellm with kind Deployment: the order in patch list ... doesn't
  # match $setElementOrder list").
  set {
    name  = "db.deployStandalone"
    value = local.use_embedded_postgresql ? "true" : "false"
  }

  # We inject external database connection details via envVars (DATABASE_URL, etc.),
  # not through the chart's db.useExisting secret path. Keep it disabled so the chart
  # does not emit a second set of DATABASE_* env vars.
  set {
    name  = "db.useExisting"
    value = "false"
  }

  # PostgreSQL resources (only when embedded mode is enabled)
  dynamic "set" {
    for_each = local.use_embedded_postgresql ? [1] : []
    content {
      name  = "postgresql.primary.resources.requests.cpu"
      value = var.litellm_pg_resources.requests.cpu
    }
  }

  dynamic "set" {
    for_each = local.use_embedded_postgresql ? [1] : []
    content {
      name  = "postgresql.primary.resources.requests.memory"
      value = var.litellm_pg_resources.requests.memory
    }
  }

  dynamic "set" {
    for_each = local.use_embedded_postgresql ? [1] : []
    content {
      name  = "postgresql.primary.resources.limits.cpu"
      value = var.litellm_pg_resources.limits.cpu
    }
  }

  dynamic "set" {
    for_each = local.use_embedded_postgresql ? [1] : []
    content {
      name  = "postgresql.primary.resources.limits.memory"
      value = var.litellm_pg_resources.limits.memory
    }
  }


  # Root path for reverse proxy deployments (e.g., /litellm)
  # This allows LiteLLM UI and API to work correctly under a sub-path
  dynamic "set" {
    for_each = var.litellm_root_path != "" ? [1] : []
    content {
      name  = "envVars.SERVER_ROOT_PATH"
      value = var.litellm_root_path
    }
  }

  # Additional environment variables
  dynamic "set" {
    for_each = var.litellm_extra_env
    content {
      name  = "envVars.${set.key}"
      value = set.value
    }
  }

  # Model API keys from AWS Secrets Manager
  # Secrets are read at Terraform apply time and injected as env vars.
  # Models in config reference them via os.environ/VAR_NAME.
  dynamic "set_sensitive" {
    for_each = local.resolved_model_secrets
    content {
      name  = "envVars.${set_sensitive.key}"
      value = set_sensitive.value
    }
  }

  # Resource limits and requests
  set {
    name  = "resources.requests.cpu"
    value = var.litellm_resources.requests.cpu
  }

  set {
    name  = "resources.requests.memory"
    value = var.litellm_resources.requests.memory
  }

  set {
    name  = "resources.limits.cpu"
    value = var.litellm_resources.limits.cpu
  }

  set {
    name  = "resources.limits.memory"
    value = var.litellm_resources.limits.memory
  }

  # Service Account
  # When IRSA is enabled, Terraform creates the SA externally (litellm-irsa.tf)
  # so the Helm chart must NOT create its own
  set {
    name  = "serviceAccount.create"
    value = local.litellm_helm_sa_create
  }

  dynamic "set" {
    for_each = local.litellm_sa_name != "" ? [1] : []
    content {
      name  = "serviceAccount.name"
      value = local.litellm_sa_name
    }
  }

  # Ingress configuration
  set {
    name  = "ingress.enabled"
    value = var.litellm_ingress_enabled
  }

  dynamic "set" {
    for_each = var.litellm_ingress_enabled ? [1] : []
    content {
      name  = "ingress.className"
      value = var.litellm_ingress_class
    }
  }

  dynamic "set" {
    for_each = var.litellm_ingress_enabled && var.litellm_ingress_host != "" ? [1] : []
    content {
      name  = "ingress.hosts[0].host"
      value = var.litellm_ingress_host
    }
  }

  dynamic "set" {
    for_each = var.litellm_ingress_enabled ? [1] : []
    content {
      name  = "ingress.hosts[0].paths[0].path"
      value = var.litellm_ingress_path
    }
  }

  dynamic "set" {
    for_each = var.litellm_ingress_enabled ? [1] : []
    content {
      name  = "ingress.hosts[0].paths[0].pathType"
      value = "Prefix"
    }
  }

  # TLS configuration
  # Both blocks require a non-empty host; Kubernetes rejects spec.tls[0].hosts[0]=""
  dynamic "set" {
    for_each = var.litellm_ingress_enabled && var.litellm_ingress_tls_enabled && var.litellm_ingress_host != "" ? [1] : []
    content {
      name  = "ingress.tls[0].secretName"
      value = var.litellm_ingress_tls_secret
    }
  }

  dynamic "set" {
    for_each = var.litellm_ingress_enabled && var.litellm_ingress_tls_enabled && var.litellm_ingress_host != "" ? [1] : []
    content {
      name  = "ingress.tls[0].hosts[0]"
      value = var.litellm_ingress_host
    }
  }

  # HPA configuration
  set {
    name  = "autoscaling.enabled"
    value = var.litellm_hpa_enabled
  }

  dynamic "set" {
    for_each = var.litellm_hpa_enabled ? [1] : []
    content {
      name  = "autoscaling.minReplicas"
      value = var.litellm_hpa_min_replicas
    }
  }

  dynamic "set" {
    for_each = var.litellm_hpa_enabled ? [1] : []
    content {
      name  = "autoscaling.maxReplicas"
      value = var.litellm_hpa_max_replicas
    }
  }

  dynamic "set" {
    for_each = var.litellm_hpa_enabled ? [1] : []
    content {
      name  = "autoscaling.targetCPUUtilizationPercentage"
      value = var.litellm_hpa_target_cpu
    }
  }

  dynamic "set" {
    for_each = var.litellm_hpa_enabled ? [1] : []
    content {
      name  = "autoscaling.targetMemoryUtilizationPercentage"
      value = var.litellm_hpa_target_memory
    }
  }

  # PodDisruptionBudget
  dynamic "set" {
    for_each = var.litellm_pdb_enabled ? [1] : []
    content {
      name  = "podDisruptionBudget.enabled"
      value = true
    }
  }

  dynamic "set" {
    for_each = var.litellm_pdb_enabled ? [1] : []
    content {
      name  = "podDisruptionBudget.minAvailable"
      value = var.litellm_pdb_min_available
    }
  }

  # Tolerations
  dynamic "set" {
    for_each = { for idx, t in var.litellm_tolerations : idx => t }
    content {
      name  = "tolerations[${set.key}].key"
      value = set.value.key
    }
  }

  dynamic "set" {
    for_each = { for idx, t in var.litellm_tolerations : idx => t }
    content {
      name  = "tolerations[${set.key}].operator"
      value = set.value.operator
    }
  }

  dynamic "set" {
    for_each = { for idx, t in var.litellm_tolerations : idx => t if lookup(t, "value", null) != null }
    content {
      name  = "tolerations[${set.key}].value"
      value = set.value.value
    }
  }

  dynamic "set" {
    for_each = { for idx, t in var.litellm_tolerations : idx => t }
    content {
      name  = "tolerations[${set.key}].effect"
      value = set.value.effect
    }
  }

  depends_on = [
    kubernetes_namespace.litellm,
    kubernetes_service_account.litellm,
    kubectl_manifest.litellm_db_init_job
  ]
}

# =============================================================================
# ALB Integration Resources (Direct Mode Only)
# =============================================================================
# These resources enable external access to LiteLLM UI via the shared ALB.
# IMPORTANT: Only created when use_nginx_ingress = false.
# For sub-path deployments, use nginx-ingress mode (see litellm-ingress.tf).
#
# Direct mode: ALB -> LiteLLM NodePort (no path rewriting)
# Nginx mode:  ALB -> nginx-ingress -> LiteLLM (with path rewriting)
# =============================================================================

# Data source to read the LiteLLM service and get its NodePort
data "kubernetes_service" "litellm" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  metadata {
    name      = var.litellm_release_name
    namespace = var.litellm_namespace
  }

  depends_on = [helm_release.litellm]
}

# Target Group for LiteLLM NodePort (Direct Mode Only)
resource "aws_lb_target_group" "litellm" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  name     = "${var.environment_name}-litellm-tg"
  port     = data.kubernetes_service.litellm[0].spec[0].port[0].node_port
  protocol = "HTTP"
  vpc_id   = local.vpc_id

  target_type = "instance"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = var.litellm_health_check_timeout
    interval            = var.litellm_health_check_interval
    path                = local.effective_health_check_path
    port                = "traffic-port"
    protocol            = "HTTP"
    matcher             = "200"
  }

  tags = merge(local.common_tags, {
    Name = "${var.environment_name}-litellm-tg"
  })

  lifecycle {
    create_before_destroy = true
    # Ignore port changes during plan when the data source value is computed
    # The NodePort doesn't change unless the Kubernetes service is recreated
    ignore_changes = [port]
  }
}

# ALB Listener Rule for LiteLLM path (Direct Mode Only)
resource "aws_lb_listener_rule" "litellm" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  listener_arn = local.alb_https_listener_arn
  priority     = var.alb_listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.litellm[0].arn
  }

  condition {
    path_pattern {
      values = [var.litellm_alb_path_pattern, "${var.litellm_alb_path_pattern}/*"]
    }
  }

  tags = merge(local.common_tags, {
    Name = "${var.environment_name}-litellm-rule"
  })
}

# Auto-register EKS nodes to the LiteLLM target group (Direct Mode Only)
resource "aws_autoscaling_attachment" "litellm" {
  count = var.enable_alb_integration && !var.use_nginx_ingress ? 1 : 0

  autoscaling_group_name = local.autoscaling_group_name
  lb_target_group_arn    = aws_lb_target_group.litellm[0].arn
}
