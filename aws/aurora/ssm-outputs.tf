# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes Aurora configuration to SSM for consumption by:
# - Keycloak deployment pipeline
# - Temporal deployment pipeline
# - Other application deployments that need database connectivity
# =============================================================================

# -----------------------------------------------------------------------------
# Aurora Configuration Outputs
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "aurora_cluster_endpoint" {
  name        = "${local.ssm_prefix}/aurora/cluster_endpoint"
  type        = "String"
  value       = aws_rds_cluster.aurora.endpoint
  description = "Aurora cluster writer endpoint"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_reader_endpoint" {
  name        = "${local.ssm_prefix}/aurora/reader_endpoint"
  type        = "String"
  value       = aws_rds_cluster.aurora.reader_endpoint
  description = "Aurora cluster reader endpoint"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_cluster_name" {
  name        = "${local.ssm_prefix}/aurora/cluster_name"
  type        = "String"
  value       = local.aurora_cluster_name
  description = "Aurora cluster identifier"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_database_name" {
  name        = "${local.ssm_prefix}/aurora/database_name"
  type        = "String"
  value       = var.database_name
  description = "Aurora default database name"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_port" {
  name        = "${local.ssm_prefix}/aurora/port"
  type        = "String"
  value       = tostring(aws_rds_cluster.aurora.port)
  description = "Aurora PostgreSQL port"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_master_username" {
  name        = "${local.ssm_prefix}/aurora/master_username"
  type        = "SecureString"
  value       = var.master_username
  description = "Aurora master username"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_master_password" {
  name        = "${local.ssm_prefix}/aurora/master_password"
  type        = "SecureString"
  value       = var.master_password
  description = "Aurora master password"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_engine_version" {
  name        = "${local.ssm_prefix}/aurora/engine_version"
  type        = "String"
  value       = aws_rds_cluster.aurora.engine_version
  description = "Aurora PostgreSQL engine version"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_cluster_arn" {
  name        = "${local.ssm_prefix}/aurora/cluster_arn"
  type        = "String"
  value       = aws_rds_cluster.aurora.arn
  description = "Aurora cluster ARN"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "aurora_security_group_id" {
  count = length(aws_security_group.aurora) > 0 ? 1 : 0
  
  name        = "${local.ssm_prefix}/aurora/security_group_id"
  type        = "String"
  value       = aws_security_group.aurora[0].id
  description = "Aurora security group ID"
  overwrite   = true
  
  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

