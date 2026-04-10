# =============================================================================
# Kafka Topic Sub-Module Outputs
# =============================================================================

output "topic_name" {
  description = "Kafka topic name"
  value       = var.topic_name
}

output "topic_resource_name" {
  description = "Kubernetes resource name for KafkaTopic"
  value       = var.topic_resource_name
}
