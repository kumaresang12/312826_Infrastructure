# =============================================================================
# SSM parameter outputs — non-sensitive deployment metadata
# =============================================================================

locals {
  # Outputs that exist in both modes (network, ECR, DocumentDB, ALB)
  ssm_bootstrap_outputs = {
    "network/vpc_id"               = aws_vpc.this.id
    "network/vpc_cidr"             = aws_vpc.this.cidr_block
    "network/public_subnet_ids"    = join(",", aws_subnet.public[*].id)
    "network/private_subnet_ids"   = join(",", aws_subnet.private[*].id)
    "network/nat_gateway_ids"      = join(",", aws_nat_gateway.this[*].id)
    "network/vpc_endpoint_ids"     = var.enable_vpc_endpoints ? join(",", concat([for endpoint in aws_vpc_endpoint.interface : endpoint.id], aws_vpc_endpoint.s3[*].id)) : "none"
    "ecr/pinkconnect/name"         = aws_ecr_repository.this["pinkconnect"].name
    "ecr/pinkconnect/arn"          = aws_ecr_repository.this["pinkconnect"].arn
    "ecr/pinkconnect/url"          = aws_ecr_repository.this["pinkconnect"].repository_url
    "ecr/mcpfarm/name"             = aws_ecr_repository.this["mcpfarm"].name
    "ecr/mcpfarm/arn"              = aws_ecr_repository.this["mcpfarm"].arn
    "ecr/mcpfarm/url"              = aws_ecr_repository.this["mcpfarm"].repository_url
    "documentdb/cluster_arn"       = aws_docdb_cluster.this.arn
    "documentdb/endpoint"          = aws_docdb_cluster.this.endpoint
    "documentdb/reader_endpoint"   = aws_docdb_cluster.this.reader_endpoint
    "documentdb/port"              = tostring(aws_docdb_cluster.this.port)
    "documentdb/security_group_id" = aws_security_group.documentdb.id
  }

  # ALB outputs exist in both modes since ALBs are always created
  ssm_alb_outputs = {
    "pinkconnect/alb_arn"          = aws_lb.this["pinkconnect"].arn
    "pinkconnect/alb_dns_name"     = aws_lb.this["pinkconnect"].dns_name
    "pinkconnect/listener_arn"     = aws_lb_listener.https["pinkconnect"].arn
    "pinkconnect/target_group_arn" = aws_lb_target_group.this["pinkconnect"].arn
    "pinkconnect/public_url"       = local.pinkconnect_url
    "mcpfarm/alb_arn"              = aws_lb.this["mcpfarm"].arn
    "mcpfarm/alb_dns_name"         = aws_lb.this["mcpfarm"].dns_name
    "mcpfarm/listener_arn"         = aws_lb_listener.https["mcpfarm"].arn
    "mcpfarm/target_group_arn"     = aws_lb_target_group.this["mcpfarm"].arn
    "mcpfarm/public_url"           = local.mcpfarm_url
  }

  # ECS outputs — only in full mode
  ssm_ecs_outputs = local.is_full_mode ? {
    "pinkconnect/cluster_name" = aws_ecs_cluster.this["pinkconnect"].name
    "pinkconnect/cluster_arn"  = aws_ecs_cluster.this["pinkconnect"].arn
    "pinkconnect/service_name" = aws_ecs_service.this["pinkconnect"].name
    "pinkconnect/service_arn"  = aws_ecs_service.this["pinkconnect"].id
    "pinkconnect/task_sg_id"   = aws_security_group.task["pinkconnect"].id
    "pinkconnect/log_group"    = aws_cloudwatch_log_group.service["pinkconnect"].name
    "mcpfarm/cluster_name"     = aws_ecs_cluster.this["mcpfarm"].name
    "mcpfarm/cluster_arn"      = aws_ecs_cluster.this["mcpfarm"].arn
    "mcpfarm/service_name"     = aws_ecs_service.this["mcpfarm"].name
    "mcpfarm/service_arn"      = aws_ecs_service.this["mcpfarm"].id
    "mcpfarm/task_sg_id"       = aws_security_group.task["mcpfarm"].id
    "mcpfarm/log_group"        = aws_cloudwatch_log_group.service["mcpfarm"].name
  } : {}

  # Release outputs — only in full mode
  ssm_release_outputs = local.is_full_mode ? {
    "release/deployed_bundle_version"     = local.bundle_version
    "release/deployed_pinkconnect_digest" = local.pinkconnect_digest
    "release/deployed_mcpfarm_digest"     = local.mcpfarm_digest
  } : {}

  ssm_kms_outputs = var.enable_kms ? {
    "kms/infrastructure_key_arn"   = aws_kms_key.infrastructure[0].arn
    "kms/infrastructure_alias_arn" = aws_kms_alias.infrastructure[0].arn
    "kms/logs_key_arn"             = aws_kms_key.logs[0].arn
    "kms/logs_alias_arn"           = aws_kms_alias.logs[0].arn
  } : {}

  ssm_docdb_secret_output = {}

  ssm_edge_outputs = var.enable_cloudfront ? {
    "edge/cloudfront_distribution_id" = aws_cloudfront_distribution.pinkconnect[0].id
    "edge/cloudfront_domain_name"     = aws_cloudfront_distribution.pinkconnect[0].domain_name
  } : {}

  ssm_access_log_output = var.enable_alb_access_logs ? {
    "edge/access_log_bucket" = var.alb_access_logs_bucket
  } : {}

  ssm_waf_outputs = var.enable_waf ? {
    "edge/pinkconnect_waf_arn" = aws_wafv2_web_acl.regional["pinkconnect"].arn
    "edge/mcpfarm_waf_arn"     = aws_wafv2_web_acl.regional["mcpfarm"].arn
  } : {}

  ssm_cloudfront_waf_output = var.enable_cloudfront && var.enable_cloudfront_waf ? {
    "edge/cloudfront_waf_arn" = aws_wafv2_web_acl.cloudfront[0].arn
  } : {}

  ssm_backup_outputs = var.enable_backup ? {
    "backup/vault_name"            = aws_backup_vault.this[0].name
    "backup/vault_arn"             = aws_backup_vault.this[0].arn
    "backup/plan_id"               = aws_backup_plan.this[0].id
    "backup/role_arn"              = aws_iam_role.backup[0].arn
    "backup/destination_vault_arn" = var.backup_copy_destination_vault_arn
  } : {}

  ssm_admin_app_outputs = local.admin_app_enabled ? {
    "admin/instance_id"    = aws_instance.admin_app[0].id
    "admin/private_ip"     = aws_instance.admin_app[0].private_ip
    "admin/security_group" = aws_security_group.admin_app[0].id
  } : {}

  ssm_outputs = merge(
    local.ssm_bootstrap_outputs,
    local.ssm_alb_outputs,
    local.ssm_ecs_outputs,
    local.ssm_release_outputs,
    local.ssm_kms_outputs,
    local.ssm_docdb_secret_output,
    local.ssm_edge_outputs,
    local.ssm_access_log_output,
    local.ssm_waf_outputs,
    local.ssm_cloudfront_waf_output,
    local.ssm_backup_outputs,
    local.ssm_admin_app_outputs
  )
}

resource "aws_ssm_parameter" "output" {
  for_each = local.ssm_outputs

  name        = "${local.ssm_prefix}/${each.key}"
  description = "Non-sensitive Pinkfish infrastructure output: ${each.key}"
  type        = "String"
  value       = each.value
}

resource "aws_ssm_parameter" "docdb_master_password" {
  name        = "${local.ssm_prefix}/documentdb/master_password"
  description = "DocumentDB master password"
  type        = "SecureString"
  value       = random_password.docdb_master.result
}
