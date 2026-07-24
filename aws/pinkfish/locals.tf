locals {
  ssm_prefix      = "/${var.environment_name}/riai/pinkfish"
  release_prefix  = "${local.ssm_prefix}/releases"
  resource_prefix = var.name_prefix == "" ? "" : "${trimsuffix(var.name_prefix, "-")}-"
  is_full_mode    = var.deployment_mode == "full"

  # Release values — safe placeholders for bootstrap mode
  bundle_version        = local.is_full_mode ? nonsensitive(data.aws_ssm_parameter.bundle_version[0].value) : "bootstrap"
  pinkconnect_image_uri = local.is_full_mode ? nonsensitive(data.aws_ssm_parameter.pinkconnect_image_uri[0].value) : "placeholder"
  mcpfarm_image_uri     = local.is_full_mode ? nonsensitive(data.aws_ssm_parameter.mcpfarm_image_uri[0].value) : "placeholder"

  pinkconnect_digest_value = local.is_full_mode ? nonsensitive(data.aws_ssm_parameter.pinkconnect_image_digest[0].value) : "sha256:0000000000000000000000000000000000000000000000000000000000000000"
  mcpfarm_digest_value     = local.is_full_mode ? nonsensitive(data.aws_ssm_parameter.mcpfarm_image_digest[0].value) : "sha256:0000000000000000000000000000000000000000000000000000000000000000"
  pinkconnect_digest       = startswith(local.pinkconnect_digest_value, "sha256:") ? local.pinkconnect_digest_value : "sha256:${local.pinkconnect_digest_value}"
  mcpfarm_digest           = startswith(local.mcpfarm_digest_value, "sha256:") ? local.mcpfarm_digest_value : "sha256:${local.mcpfarm_digest_value}"

  common_tags = merge({
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    Application     = "pinkfish"
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
  }, var.tags)

  service_names = {
    pinkconnect = "${local.resource_prefix}pinkconnect"
    mcpfarm     = "${local.resource_prefix}mcpfarm"
  }

  # Full services map — used by ECS, ALB, SG, monitoring in full mode
  services = local.is_full_mode ? {
    pinkconnect = merge(var.pinkconnect, {
      name  = local.service_names.pinkconnect
      image = local.pinkconnect_image_uri
    })
    mcpfarm = merge(var.mcpfarm, {
      name  = local.service_names.mcpfarm
      image = local.mcpfarm_image_uri
    })
  } : {}

  # Service definitions for resources that exist in both modes (ALB, SG, target groups)
  service_definitions = {
    pinkconnect = merge(var.pinkconnect, {
      name = local.service_names.pinkconnect
    })
    mcpfarm = merge(var.mcpfarm, {
      name = local.service_names.mcpfarm
    })
  }

  canonical_runtime_parameter_names = {
    mongodb_uri                   = "${local.ssm_prefix}/runtime/mongodb-uri"
    admin_token                   = "${local.ssm_prefix}/runtime/admin-token"
    oauth_encryption_key          = "${local.ssm_prefix}/runtime/oauth-encryption-key"
    token_encryption_key          = "${local.ssm_prefix}/runtime/token-encryption-key"
    jwt_public_key                = "${local.ssm_prefix}/runtime/jwt-public-key"
    upstash_ratelimit_redis_url   = "${local.ssm_prefix}/runtime/upstash-ratelimit-redis-url"
    upstash_ratelimit_redis_token = "${local.ssm_prefix}/runtime/upstash-ratelimit-redis-token"
  }

  runtime_parameter_names = {
    for key, canonical in local.canonical_runtime_parameter_names :
    key => coalesce(try(var.runtime_ssm_parameter_names[key], null), canonical)
  }

  runtime_parameter_arns = {
    for key, name in local.runtime_parameter_names :
    key => "arn:${data.aws_partition.current.partition}:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${name}"
  }

  pinkconnect_url = "https://${var.pinkconnect_hostname}"
  mcpfarm_url     = "https://${var.mcpfarm_hostname}"

  admin_app_enabled = local.is_full_mode && var.enable_admin_app

  fargate_sizes = {
    256   = [512, 1024, 2048]
    512   = [1024, 2048, 3072, 4096]
    1024  = [2048, 3072, 4096, 5120, 6144, 7168, 8192]
    2048  = [4096, 5120, 6144, 7168, 8192, 9216, 10240, 11264, 12288, 13312, 14336, 15360, 16384]
    4096  = [8192, 16384, 30720]
    8192  = [16384, 32768, 61440]
    16384 = [32768, 65536, 122880]
  }
}
