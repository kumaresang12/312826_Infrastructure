# =============================================================================
# Kafka Topic Sub-Module Variables
# =============================================================================

variable "kafka_namespace" {
  description = "Kubernetes namespace where Kafka is deployed"
  type        = string
}

variable "kafka_cluster_name" {
  description = "Strimzi Kafka cluster name"
  type        = string
}

variable "topic_resource_name" {
  description = "Kubernetes resource name for KafkaTopic"
  type        = string
}

variable "topic_name" {
  description = "Kafka topic name"
  type        = string
}

variable "topic_partitions" {
  description = "Kafka topic partition count"
  type        = number
}

variable "topic_replicas" {
  description = "Kafka topic replication factor"
  type        = number
}

variable "topic_min_insync" {
  description = "Kafka topic min.insync.replicas"
  type        = number
}

variable "topic_retention_ms" {
  description = "Kafka topic retention in milliseconds"
  type        = number
}

variable "topic_segment_bytes" {
  description = "Kafka topic segment size in bytes"
  type        = number
}
