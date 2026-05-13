# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes TimescaleDB configuration to SSM for consumption by:
# - Application deployments needing TimescaleDB connectivity
# - ConfigMap generation pipelines
# =============================================================================

# -----------------------------------------------------------------------------
# TimescaleDB Service Outputs
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "timescaledb_namespace" {
  name        = "${local.ssm_prefix}/timescaledb/namespace"
  type        = "String"
  value       = kubernetes_namespace.timescaledb.metadata[0].name
  description = "Kubernetes namespace where TimescaleDB is deployed"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "timescaledb_endpoint" {
  name        = "${local.ssm_prefix}/timescaledb/endpoint"
  type        = "String"
  value       = "timescaledb.${kubernetes_namespace.timescaledb.metadata[0].name}.svc.cluster.local:${var.timescaledb_service_port}"
  description = "TimescaleDB internal service endpoint (host:port)"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "timescaledb_host" {
  name        = "${local.ssm_prefix}/timescaledb/host"
  type        = "String"
  value       = "timescaledb.${kubernetes_namespace.timescaledb.metadata[0].name}.svc.cluster.local"
  description = "TimescaleDB internal service host"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "timescaledb_port" {
  name        = "${local.ssm_prefix}/timescaledb/port"
  type        = "String"
  value       = tostring(var.timescaledb_service_port)
  description = "TimescaleDB service port"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "timescaledb_database_name" {
  name        = "${local.ssm_prefix}/timescaledb/database_name"
  type        = "String"
  value       = var.timescaledb_database_name
  description = "TimescaleDB default database name"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# TimescaleDB Credentials (SecureString for sensitive data)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "timescaledb_username" {
  name        = "${local.ssm_prefix}/timescaledb/username"
  type        = "SecureString"
  value       = random_pet.timescaledb_username.id
  description = "TimescaleDB admin username"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

resource "aws_ssm_parameter" "timescaledb_password" {
  name        = "${local.ssm_prefix}/timescaledb/password"
  type        = "SecureString"
  value       = random_password.timescaledb_password.result
  description = "TimescaleDB admin password"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# -----------------------------------------------------------------------------
# TimescaleDB Connection String (for convenience)
# -----------------------------------------------------------------------------
resource "aws_ssm_parameter" "timescaledb_connection_string" {
  name        = "${local.ssm_prefix}/timescaledb/connection_string"
  type        = "SecureString"
  value       = "postgresql://${urlencode(random_pet.timescaledb_username.id)}:${urlencode(random_password.timescaledb_password.result)}@timescaledb.${kubernetes_namespace.timescaledb.metadata[0].name}.svc.cluster.local:${var.timescaledb_service_port}/${var.timescaledb_database_name}"
  description = "TimescaleDB full connection string"

  tags = local.common_tags

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}
