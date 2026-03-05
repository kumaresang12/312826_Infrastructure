# =============================================================================
# Outputs
# =============================================================================

output "kafka_namespace" {
  description = "Kubernetes namespace where Kafka is deployed"
  value       = var.kafka_namespace
}

output "kafka_release_name" {
  description = "Helm release name for Kafka"
  value       = helm_release.kafka.name
}

output "kafka_bootstrap_servers" {
  description = "Kafka bootstrap servers connection string"
  value       = local.kafka_bootstrap_servers
}

output "kafka_service_port" {
  description = "Kafka service port"
  value       = var.kafka_service_port
}

output "kafka_helm_release" {
  description = "Kafka Helm release information"
  value = {
    name      = helm_release.kafka.name
    namespace = helm_release.kafka.namespace
    version   = helm_release.kafka.version
    status    = helm_release.kafka.status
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
