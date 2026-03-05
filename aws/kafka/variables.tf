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

# =============================================================================
# Kafka Helm Chart Configuration
# =============================================================================

variable "kafka_release_name" {
  description = "Helm release name for Kafka"
  type        = string
  default     = "kafka"
}

variable "kafka_chart_version" {
  description = "Kafka Helm chart version (empty = latest)"
  type        = string
  default     = "13.2.0"  # kafka/kafka chart version
}

variable "kafka_wait_for_deployment" {
  description = "Wait for Helm release to become healthy before marking as complete"
  type        = bool
  default     = true
}

variable "kafka_image_tag" {
  description = "Kafka Docker image tag"
  type        = string
  default     = "7.2.1"  # Confluent Platform version
}

# =============================================================================
# Kafka Broker Configuration
# =============================================================================

variable "kafka_broker_replicas" {
  description = "Number of Kafka controller replicas"
  type        = number
  default     = 3
}

variable "kafka_controller_resources" {
  description = "Resource limits and requests for Kafka controllers"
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
      memory = "512Mi"
      cpu    = "250m"
    }
    limits = {
      memory = "2Gi"
      cpu    = "1000m"
    }
  }
}

variable "kafka_controller_storage_size" {
  description = "Storage size for Kafka controller persistent volume"
  type        = string
  default     = "8Gi"
}

# =============================================================================
# Kafka Broker Configuration
# =============================================================================

variable "kafka_broker_replicas" {
  description = "Number of Kafka broker replicas"
  type        = number
  default     = 3
}

variable "kafka_broker_heap_opts" {
  description = "Kafka broker JVM heap options"
  type        = string
  default     = "-Xms4096m -Xmx4096m"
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

variable "kafka_broker_storage_size" {
  description = "Storage size for Kafka broker persistent volume"
  type        = string
  default     = "100Gi"
}

# =============================================================================
# Zookeeper Configuration
# =============================================================================

variable "kafka_zookeeper_replicas" {
  description = "Number of Zookeeper replicas"
  type        = number
  default     = 3
}

variable "kafka_zookeeper_resources" {
  description = "Resource limits and requests for Zookeeper"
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
      memory = "512Mi"
      cpu    = "250m"
    }
    limits = {
      memory = "1Gi"
      cpu    = "500m"
    }
  }
}

variable "kafka_zookeeper_storage_size" {
  description = "Storage size for Zookeeper persistent volume"
  type        = string
  default     = "8Gi"
}

# =============================================================================
# Kafka Configuration Parameters
# =============================================================================

variable "kafka_log_retention_bytes" {
  description = "Maximum size of log before deleting it"
  type        = string
  default     = "1073741824"  # 1GB
}

variable "kafka_log_retention_hours" {
  description = "Number of hours to keep a log file before deleting it"
  type        = number
  default     = 168  # 7 days
}

variable "kafka_log_segment_bytes" {
  description = "Size of a log segment file"
  type        = string
  default     = "1073741824"  # 1GB
}

variable "kafka_num_partitions" {
  description = "Default number of partitions for new topics"
  type        = number
  default     = 3
}

variable "kafka_default_replication_factor" {
  description = "Default replication factor for topics"
  type        = number
  default     = 3
}

# =============================================================================
# Storage Configuration
# =============================================================================

variable "kafka_storage_class" {
  description = "Storage class for Kafka persistent volumes"
  type        = string
  default     = "gp3-encrypted"
}

# =============================================================================
# Service Configuration
# =============================================================================

variable "kafka_service_type" {
  description = "Kubernetes service type for Kafka"
  type        = string
  default     = "ClusterIP"
}

variable "kafka_service_port" {
  description = "Kafka service port"
  type        = number
  default     = 9092
}

variable "kafka_service_annotations" {
  description = "Annotations for the Kafka service"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Security Configuration
# =============================================================================

variable "kafka_enable_sasl" {
  description = "Enable SASL authentication"
  type        = bool
  default     = false
}

variable "kafka_sasl_mechanism" {
  description = "SASL mechanism (PLAIN, SCRAM-SHA-256, SCRAM-SHA-512)"
  type        = string
  default     = "SCRAM-SHA-256"
}

# =============================================================================
# Monitoring Configuration
# =============================================================================

variable "kafka_metrics_enabled" {
  description = "Enable Kafka metrics export (JMX/Prometheus)"
  type        = bool
  default     = true
}

# =============================================================================
# Additional Configuration
# =============================================================================

variable "kafka_extra_env" {
  description = "Additional environment variables for Kafka"
  type        = map(string)
  default     = {}
}

variable "store_credentials_in_ssm" {
  description = "Store Kafka connection details in SSM Parameter Store"
  type        = bool
  default     = true
}

# =============================================================================
# Tagging
# =============================================================================

variable "tags" {
  description = "Additional tags for resources"
  type        = map(string)
  default     = {}
}

variable "client_id" {
  description = "Client identifier for resource tagging"
  type        = string
  default     = ""
}

variable "product" {
  description = "Product name for resource tagging"
  type        = string
  default     = ""
}

variable "owner" {
  description = "Owner for resource tagging"
  type        = string
  default     = ""
}

variable "managed_by" {
  description = "Tool managing this infrastructure"
  type        = string
  default     = "terraform"
}
