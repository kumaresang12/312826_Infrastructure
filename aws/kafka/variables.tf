# =============================================================================
# AWS Configuration
# =============================================================================

variable "aws_region" {
  description = "AWS region"
  type        = string
}

variable "environment_name" {
  description = "Environment name used for SSM parameter paths (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, staging, production)"
  type        = string
  default     = "sandbox"
}

variable "eks_cluster_name" {
  description = "EKS Cluster name - if empty, read from SSM"
  type        = string
  default     = ""
}

# =============================================================================
# Kafka Namespace Configuration
# =============================================================================

variable "kafka_namespace" {
  description = "Kubernetes namespace for Kafka"
  type        = string
  default     = "kafka"
}

variable "create_namespace" {
  description = "Create the Kubernetes namespace"
  type        = bool
  default     = true
}

variable "managed_by" {
  description = "Label indicating how the resources are managed"
  type        = string
  default     = "terraform"
}

# =============================================================================
# Strimzi Operator Configuration
# =============================================================================

variable "strimzi_operator_version" {
  description = "Version of the Strimzi Kafka Operator Helm chart"
  type        = string
  default     = "0.51.0"  # Updated for Kubernetes 1.30-1.34 compatibility (March 2026)
}

variable "kafka_cluster_name" {
  description = "Name of the Kafka cluster (Strimzi CR)"
  type        = string
  default     = "kafka-cluster"
}

variable "kafka_version" {
  description = "Kafka version to deploy (e.g., 4.2.0, 4.1.1)"
  type        = string
  default     = "4.2.0"  # Updated for Strimzi 0.51.0
}

variable "kafka_metadata_version" {
  description = "Kafka metadata version for KRaft mode (e.g., 4.2-IV0)"
  type        = string
  default     = "4.2-IV0"  # Updated for Kafka 4.2.0
}

variable "kafka_wait_for_deployment" {
  description = "Wait for Kafka cluster to become ready"
  type        = bool
  default     = true
}

# =============================================================================
# Kafka Broker Configuration
# =============================================================================

variable "kafka_broker_replicas" {
  description = "Number of Kafka broker replicas"
  type        = number
  default     = 3
}

variable "kafka_broker_resources" {
  description = "Resource limits and requests for Kafka brokers"
  type = object({
    requests = object({
      memory = string
      cpu    = string
    })
    limits = object({
      memory = string
      cpu    = string
    })
  })
  default = {
    requests = {
      memory = "8Gi"
      cpu    = "1000m"
    }
    limits = {
      memory = "16Gi"
      cpu    = "2000m"
    }
  }
}

variable "kafka_broker_heap_min" {
  description = "Minimum JVM heap size for Kafka brokers (e.g., 4096m)"
  type        = string
  default     = "4096m"
}

variable "kafka_broker_heap_max" {
  description = "Maximum JVM heap size for Kafka brokers (e.g., 4096m)"
  type        = string
  default     = "4096m"
}

variable "kafka_broker_storage_size" {
  description = "Storage size for each Kafka broker"
  type        = string
  default     = "100Gi"
}

# =============================================================================
# Kafka Storage Configuration
# =============================================================================

variable "kafka_storage_class" {
  description = "Kubernetes StorageClass for Kafka persistent volumes"
  type        = string
  default     = "gp3-encrypted"
}

# =============================================================================
# Kafka Configuration Settings
# =============================================================================

variable "kafka_log_retention_hours" {
  description = "Log retention time in hours"
  type        = number
  default     = 168  # 7 days
}

variable "kafka_num_partitions" {
  description = "Default number of partitions for new topics"
  type        = number
  default     = 6
}

variable "kafka_default_replication_factor" {
  description = "Default replication factor for new topics"
  type        = number
  default     = 3
}

variable "kafka_min_insync_replicas" {
  description = "Minimum number of in-sync replicas"
  type        = number
  default     = 2
}

variable "kafka_offsets_topic_replication_factor" {
  description = "Replication factor for the internal __consumer_offsets topic. Must be <= number of brokers. Set to 1 for single-broker deployments."
  type        = number
  default     = 1
}

variable "kafka_transaction_state_log_replication_factor" {
  description = "Replication factor for the internal transaction state log. Must be <= number of brokers. Set to 1 for single-broker deployments."
  type        = number
  default     = 1
}

variable "kafka_transaction_state_log_min_isr" {
  description = "Minimum in-sync replicas for the transaction state log. Must be <= kafka_transaction_state_log_replication_factor. Set to 1 for single-broker deployments."
  type        = number
  default     = 1
}

variable "kafka_auto_create_topics_enable" {
  description = "Enable auto-creation of topics"
  type        = bool
  default     = true
}

variable "kafka_delete_topic_enable" {
  description = "Enable topic deletion"
  type        = bool
  default     = true
}

# =============================================================================
# Kafka Service Configuration
# =============================================================================

variable "kafka_service_type" {
  description = "Kubernetes service type for Kafka"
  type        = string
  default     = "ClusterIP"
}

variable "kafka_service_port" {
  description = "Kafka service port (plain listener)"
  type        = number
  default     = 9093
}

# =============================================================================
# Kafka Security Configuration
# =============================================================================

variable "kafka_security_protocol" {
  description = "Security protocol for Kafka clients (e.g., SASL_PLAINTEXT, SASL_SSL, SSL)"
  type        = string
  default     = "SASL_SSL"
}

variable "kafka_ssl_ca_location" {
  description = "Path to SSL CA certificate file for Kafka clients (optional, leave empty if not using SSL)"
  type        = string
  default     = "/etc/kafka/ssl/ca.crt"
}

# =============================================================================
# Monitoring Configuration
# =============================================================================

variable "kafka_metrics_enabled" {
  description = "Enable Prometheus metrics export"
  type        = bool
  default     = true
}

# =============================================================================
# Tagging
# =============================================================================

variable "client_id" {
  description = "Client ID for tagging"
  type        = string
  default     = "312826"
}

variable "product" {
  description = "Product name for tagging"
  type        = string
  default     = "riai"
}

variable "owner" {
  description = "Owner for tagging"
  type        = string
  default     = "platform-team"
}

variable "tags" {
  description = "Additional tags to apply to resources"
  type        = map(string)
  default     = {}
}

variable "common_tags" {
  description = "Common tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "store_credentials_in_ssm" {
  description = "Store Kafka connection info in SSM Parameter Store"
  type        = bool
  default     = true
}

# =============================================================================
# Strimzi Operator Resource Configuration
# =============================================================================

variable "strimzi_operator_resources" {
  description = "Resource limits and requests for the Strimzi operator pod"
  type = object({
    requests = object({
      cpu    = string
      memory = string
    })
    limits = object({
      cpu    = string
      memory = string
    })
  })
  default = {
    requests = {
      cpu    = "50m"
      memory = "640Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "704Mi"
    }
  }
}

variable "kafka_topic_operator_resources" {
  description = "Resource limits and requests for the Kafka Topic Operator"
  type = object({
    requests = object({
      cpu    = string
      memory = string
    })
    limits = object({
      cpu    = string
      memory = string
    })
  })
  default = {
    requests = {
      cpu    = "50m"
      memory = "1152Mi"
    }
    limits = {
      cpu    = "100m"
      memory = "1152Mi"
    }
  }
}

variable "kafka_user_operator_resources" {
  description = "Resource limits and requests for the Kafka User Operator"
  type = object({
    requests = object({
      cpu    = string
      memory = string
    })
    limits = object({
      cpu    = string
      memory = string
    })
  })
  default = {
    requests = {
      cpu    = "200m"
      memory = "1152Mi"
    }
    limits = {
      cpu    = "500m"
      memory = "1152Mi"
    }
  }
}