# =============================================================================
# Outputs
# =============================================================================

output "kafka_namespace" {
  description = "Kubernetes namespace where Kafka is deployed"
  value       = var.kafka_namespace
}

output "kafka_cluster_name" {
  description = "Strimzi Kafka cluster name"
  value       = var.kafka_cluster_name
}

output "strimzi_operator_release" {
  description = "Strimzi Operator Helm release name"
  value       = helm_release.strimzi_operator.name
}

output "kafka_bootstrap_servers" {
  description = "Kafka bootstrap servers connection string"
  value       = local.kafka_bootstrap_servers
}

output "kafka_service_port" {
  description = "Kafka service port"
  value       = var.kafka_service_port
}

output "kafka_deployment_info" {
  description = "Kafka deployment information"
  value = {
    cluster_name      = var.kafka_cluster_name
    namespace         = var.kafka_namespace
    kafka_version     = var.kafka_version
    operator_version  = var.strimzi_operator_version
    broker_replicas   = var.kafka_broker_replicas
  }
}

output "kafka_ssm_parameters" {
  description = "SSM parameter paths (if store_credentials_in_ssm = true)"
  value = var.store_credentials_in_ssm ? {
    bootstrap_servers = try(aws_ssm_parameter.kafka_bootstrap_servers[0].name, null)
    namespace         = try(aws_ssm_parameter.kafka_namespace[0].name, null)
    service_port      = try(aws_ssm_parameter.kafka_service_port[0].name, null)
  } : null
}
