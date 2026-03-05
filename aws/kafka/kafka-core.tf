# =============================================================================
# Kafka Core Deployment using Helm
# =============================================================================
# Deploys Apache Kafka using official Helm Chart from artifact hub
# Chart: https://artifacthub.io/packages/helm/kafka/kafka
# =============================================================================

# Create namespace
resource "kubernetes_namespace" "kafka" {
  count = var.create_namespace ? 1 : 0

  metadata {
    name = var.kafka_namespace
    labels = {
      "app.kubernetes.io/name"       = "kafka"
      "app.kubernetes.io/managed-by" = var.managed_by
    }
  }
}

# Deploy Kafka using Helm
resource "helm_release" "kafka" {
  name       = var.kafka_release_name
  repository = "https://charts.bitnami.com/bitnami"
  chart      = "kafka"
  version    = var.kafka_chart_version != "" ? var.kafka_chart_version : null
  namespace  = var.kafka_namespace

  create_namespace = !var.create_namespace

  # Wait for deployment to complete
  wait    = var.kafka_wait_for_deployment
  timeout = 900  # 15 minutes for Kafka cluster

  # =============================================================================
  # Controller Configuration (KRaft mode)
  # =============================================================================
  
  set {
    name  = "controller.replicaCount"
    value = var.kafka_controller_replicas
  }

  set {
    name  = "controller.resources.requests.cpu"
    value = var.kafka_controller_resources.requests.cpu
  }

  set {
    name  = "controller.resources.requests.memory"
    value = var.kafka_controller_resources.requests.memory
  }

  set {
    name  = "controller.resources.limits.cpu"
    value = var.kafka_controller_resources.limits.cpu
  }

  set {
    name  = "controller.resources.limits.memory"
    value = var.kafka_controller_resources.limits.memory
  }

  # Controller persistence
  set {
    name  = "controller.persistence.enabled"
    value = "true"
  }

  set {
    name  = "controller.persistence.size"
    value = var.kafka_controller_storage_size
  }

  set {
    name  = "controller.persistence.storageClass"
    value = var.kafka_storage_class
  }

  # =============================================================================
  # Broker Configuration
  # =============================================================================
  
  set {
    name  = "broker.replicaCount"
    value = var.kafka_broker_replicas
  }

  set {
    name  = "broker.heapOpts"
    value = var.kafka_broker_heap_opts
  }

  set {
    name  = "broker.resources.requests.cpu"
    value = var.kafka_broker_resources.requests.cpu
  }

  set {
    name  = "broker.resources.requests.memory"
    value = var.kafka_broker_resources.requests.memory
  }

  set {
    name  = "broker.resources.limits.cpu"
    value = var.kafka_broker_resources.limits.cpu
  }

  set {
    name  = "broker.resources.limits.memory"
    value = var.kafka_broker_resources.limits.memory
  }

  # Broker persistence
  set {
    name  = "broker.persistence.enabled"
    value = "true"
  }

  set {
    name  = "broker.persistence.size"
    value = var.kafka_broker_storage_size
  }

  set {
    name  = "broker.persistence.storageClass"
    value = var.kafka_storage_class
  }

  # =============================================================================
  # Image Configuration
  # =============================================================================

  # Use AWS ECR Public to avoid Docker Hub rate limiting
  set {
    name  = "image.registry"
    value = "public.ecr.aws"
  }

  # Image pull policy - use IfNotPresent to reduce registry calls
  set {
    name  = "image.pullPolicy"
    value = "IfNotPresent"
  }

  # =============================================================================
  # Kafka Configuration
  # =============================================================================

  # Log retention
  set {
    name  = "logRetentionBytes"
    value = var.kafka_log_retention_bytes
  }

  set {
    name  = "logRetentionHours"
    value = var.kafka_log_retention_hours
  }

  set {
    name  = "logSegmentBytes"
    value = var.kafka_log_segment_bytes
  }

  # Number of partitions
  set {
    name  = "numPartitions"
    value = var.kafka_num_partitions
  }

  # Default replication factor
  set {
    name  = "defaultReplicationFactor"
    value = var.kafka_default_replication_factor
  }

  # =============================================================================
  # Service Configuration
  # =============================================================================

  set {
    name  = "service.type"
    value = var.kafka_service_type
  }

  set {
    name  = "service.ports.client"
    value = var.kafka_service_port
  }

  # Service annotations
  dynamic "set" {
    for_each = var.kafka_service_annotations
    content {
      name  = "service.annotations.${replace(set.key, ".", "\\.")}"
      value = set.value
    }
  }

  # =============================================================================
  # Security Configuration
  # =============================================================================

  # Enable SASL authentication
  dynamic "set" {
    for_each = var.kafka_enable_sasl ? [1] : []
    content {
      name  = "auth.client.enabled"
      value = "true"
    }
  }

  # SASL mechanism
  dynamic "set" {
    for_each = var.kafka_enable_sasl ? [1] : []
    content {
      name  = "auth.sasl.mechanism"
      value = var.kafka_sasl_mechanism
    }
  }

  # =============================================================================
  # Metrics & Monitoring
  # =============================================================================

  set {
    name  = "metrics.jmx.enabled"
    value = var.kafka_metrics_enabled
  }

  # JMX Exporter image configuration - use AWS ECR Public
  dynamic "set" {
    for_each = var.kafka_metrics_enabled ? [1] : []
    content {
      name  = "metrics.jmx.image.registry"
      value = "public.ecr.aws"
    }
  }

  dynamic "set" {
    for_each = var.kafka_metrics_enabled ? [1] : []
    content {
      name  = "metrics.jmx.image.pullPolicy"
      value = "IfNotPresent"
    }
  }

  dynamic "set" {
    for_each = var.kafka_metrics_enabled ? [1] : []
    content {
      name  = "metrics.kafka.enabled"
      value = "true"
    }
  }

  # =============================================================================
  # Additional Configuration
  # =============================================================================

  # Custom environment variables
  dynamic "set" {
    for_each = var.kafka_extra_env
    content {
      name  = "extraEnvVars[${set.key}].name"
      value = set.key
    }
  }

  dynamic "set" {
    for_each = var.kafka_extra_env
    content {
      name  = "extraEnvVars[${set.key}].value"
      value = set.value
    }
  }

  depends_on = [kubernetes_namespace.kafka]
}
