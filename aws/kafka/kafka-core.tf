# =============================================================================
# Kafka Core Deployment using Helm
# =============================================================================
# Deploys Apache Kafka with separate Zookeeper
# Kafka Chart: https://helm-charts.itboon.top/kafka
# Zookeeper Chart: https://charts.bitnami.com/bitnami/zookeeper
# Images pulled from AWS ECR Public to avoid Docker Hub rate limiting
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

# Deploy Zookeeper using Bitnami Helm Chart
resource "helm_release" "zookeeper" {
  name       = "${var.kafka_release_name}-zookeeper"
  repository = "https://charts.bitnami.com/bitnami"
  chart      = "zookeeper"
  namespace  = var.kafka_namespace

  create_namespace = false

  # Wait for deployment
  wait    = true
  timeout = 600

  # Image Configuration - Use AWS ECR Public
  set {
    name  = "image.registry"
    value = "public.ecr.aws"
  }

  set {
    name  = "image.pullPolicy"
    value = "IfNotPresent"
  }

  # Replica Configuration
  set {
    name  = "replicaCount"
    value = var.kafka_zookeeper_replicas
  }

  # Resources
  set {
    name  = "resources.requests.cpu"
    value = var.kafka_zookeeper_resources.requests.cpu
  }

  set {
    name  = "resources.requests.memory"
    value = var.kafka_zookeeper_resources.requests.memory
  }

  set {
    name  = "resources.limits.cpu"
    value = var.kafka_zookeeper_resources.limits.cpu
  }

  set {
    name  = "resources.limits.memory"
    value = var.kafka_zookeeper_resources.limits.memory
  }

  # Persistence
  set {
    name  = "persistence.enabled"
    value = "true"
  }

  set {
    name  = "persistence.size"
    value = var.kafka_zookeeper_storage_size
  }

  set {
    name  = "persistence.storageClass"
    value = var.kafka_storage_class
  }

  depends_on = [kubernetes_namespace.kafka]
}

# Deploy Kafka using Helm
resource "helm_release" "kafka" {
  name       = var.kafka_release_name
  repository = "https://helm-charts.itboon.top/kafka"
  chart      = "kafka"
  version    = var.kafka_chart_version != "" ? var.kafka_chart_version : null
  namespace  = var.kafka_namespace

  create_namespace = false

  # Wait for deployment to complete
  wait    = var.kafka_wait_for_deployment
  timeout = 900  # 15 minutes for Kafka cluster

  # =============================================================================
  # Kafka Broker Configuration
  # =============================================================================
  
  set {
    name  = "replicas"
    value = var.kafka_broker_replicas
  }

  set {
    name  = "image.repository"
    value = "confluentinc/cp-kafka"
  }

  set {
    name  = "image.tag"
    value = var.kafka_image_tag
  }

  set {
    name  = "image.pullPolicy"
    value = "IfNotPresent"
  }

  # =============================================================================
  # Zookeeper Connection
  # =============================================================================

  set {
    name  = "envOverrides.KAFKA_ZOOKEEPER_CONNECT"
    value = "${var.kafka_release_name}-zookeeper:2181"
  }

  # =============================================================================
  # Resource Configuration
  # =============================================================================

  set {
    name  = "resources.requests.cpu"
    value = var.kafka_broker_resources.requests.cpu
  }

  set {
    name  = "resources.requests.memory"
    value = var.kafka_broker_resources.requests.memory
  }

  set {
    name  = "resources.limits.cpu"
    value = var.kafka_broker_resources.limits.cpu
  }

  set {
    name  = "resources.limits.memory"
    value = var.kafka_broker_resources.limits.memory
  }

  # Heap options
  set {
    name  = "kafkaHeapOptions"
    value = var.kafka_broker_heap_opts
  }

  # =============================================================================
  # Persistence Configuration
  # =============================================================================

  set {
    name  = "persistence.enabled"
    value = "true"
  }

  set {
    name  = "persistence.size"
    value = var.kafka_broker_storage_size
  }

  set {
    name  = "persistence.storageClass"
    value = var.kafka_storage_class
  }

  # =============================================================================
  # Kafka Configuration
  # =============================================================================

  # Log retention
  set {
    name  = "configurationOverrides.log\\.retention\\.bytes"
    value = var.kafka_log_retention_bytes
  }

  set {
    name  = "configurationOverrides.log\\.retention\\.hours"
    value = var.kafka_log_retention_hours
  }

  set {
    name  = "configurationOverrides.log\\.segment\\.bytes"
    value = var.kafka_log_segment_bytes
  }

  # Number of partitions
  set {
    name  = "configurationOverrides.num\\.partitions"
    value = var.kafka_num_partitions
  }

  # Default replication factor
  set {
    name  = "configurationOverrides.default\\.replication\\.factor"
    value = var.kafka_default_replication_factor
  }

  # Min in-sync replicas
  set {
    name  = "configurationOverrides.min\\.insync\\.replicas"
    value = "2"
  }

  # Auto create topics
  set {
    name  = "configurationOverrides.auto\\.create\\.topics\\.enable"
    value = "true"
  }

  # =============================================================================
  # Service Configuration
  # =============================================================================

  set {
    name  = "external.enabled"
    value = var.kafka_service_type == "LoadBalancer" ? "true" : "false"
  }

  set {
    name  = "external.type"
    value = var.kafka_service_type
  }

  # Service annotations
  dynamic "set" {
    for_each = var.kafka_service_annotations
    content {
      name  = "external.annotations.${replace(set.key, ".", "\\.")}"
      value = set.value
    }
  }

  # =============================================================================
  # Monitoring Configuration
  # =============================================================================

  set {
    name  = "prometheus.jmx.enabled"
    value = var.kafka_metrics_enabled
  }

  set {
    name  = "prometheus.kafka.enabled"
    value = var.kafka_metrics_enabled
  }

  # =============================================================================
  # Additional Configuration
  # =============================================================================

  # Pod annotations
  dynamic "set" {
    for_each = var.kafka_extra_env
    content {
      name  = "podAnnotations.${set.key}"
      value = set.value
    }
  }

  depends_on = [kubernetes_namespace.kafka, helm_release.zookeeper]
}
