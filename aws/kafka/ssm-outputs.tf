# =============================================================================
# SSM Parameter Store Outputs
# =============================================================================

# Kafka Bootstrap Servers
resource "aws_ssm_parameter" "kafka_bootstrap_servers" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/kafka/bootstrap_servers"
  description = "Kafka bootstrap servers connection string"
  type        = "String"
  value       = local.kafka_bootstrap_servers
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Kafka Namespace
resource "aws_ssm_parameter" "kafka_namespace" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/kafka/namespace"
  description = "Kubernetes namespace where Kafka is deployed"
  type        = "String"
  value       = var.kafka_namespace
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Kafka Service Port
resource "aws_ssm_parameter" "kafka_service_port" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/kafka/service_port"
  description = "Kafka service port"
  type        = "String"
  value       = tostring(var.kafka_service_port)
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Kafka Security Protocol
resource "aws_ssm_parameter" "kafka_security_protocol" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/kafka/security_protocol"
  description = "Kafka security protocol for client connections (PLAINTEXT, SASL_SSL, SSL)"
  type        = "String"
  value       = var.kafka_security_protocol
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# Kafka SSL CA Location
resource "aws_ssm_parameter" "kafka_ssl_ca_location" {
  count       = var.store_credentials_in_ssm ? 1 : 0
  name        = "${local.ssm_prefix}/kafka/ssl_ca_location"
  description = "Path to SSL CA certificate for Kafka client connections (if applicable)"
  type        = "String"
  value       = var.kafka_ssl_ca_location
  tags        = local.common_tags
  overwrite   = true

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}
