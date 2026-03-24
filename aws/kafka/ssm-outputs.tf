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
}
