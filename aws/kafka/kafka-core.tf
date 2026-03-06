# =============================================================================
# Kafka Deployment using Strimzi Operator
# =============================================================================
# This file deploys Kafka using the Strimzi Kafka Operator
# - Uses KRaft mode (no Zookeeper required)
# - Strimzi provides production-ready Kafka on Kubernetes with CRDs
# - Chart: https://strimzi.io/charts/
# =============================================================================

# Create Kafka namespace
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

# -----------------------------------------------------------------------------
# Delete orphaned RoleBindings from failed installations
# -----------------------------------------------------------------------------
resource "kubernetes_manifest" "delete_strimzi_rb_operator" {
  manifest = {
    apiVersion = "rbac.authorization.k8s.io/v1"
    kind       = "RoleBinding"
    metadata = {
      name      = "strimzi-cluster-operator"
      namespace = var.kafka_namespace
    }
  }

  lifecycle {
    ignore_changes = all
  }

  depends_on = [
    kubernetes_namespace.kafka
  ]
}

resource "kubernetes_manifest" "delete_strimzi_rb_watched" {
  manifest = {
    apiVersion = "rbac.authorization.k8s.io/v1"
    kind       = "RoleBinding"
    metadata = {
      name      = "strimzi-cluster-operator-watched"
      namespace = var.kafka_namespace
    }
  }

  lifecycle {
    ignore_changes = all
  }

  depends_on = [
    kubernetes_namespace.kafka
  ]
}

resource "kubernetes_manifest" "delete_strimzi_rb_entity" {
  manifest = {
    apiVersion = "rbac.authorization.k8s.io/v1"
    kind       = "RoleBinding"
    metadata = {
      name      = "strimzi-cluster-operator-entity-operator-delegation"
      namespace = var.kafka_namespace
    }
  }

  lifecycle {
    ignore_changes = all
  }

  depends_on = [
    kubernetes_namespace.kafka
  ]
}

# Wait for deletions to complete
resource "time_sleep" "wait_for_rb_deletion" {
  destroy_duration = "10s"

  depends_on = [
    kubernetes_manifest.delete_strimzi_rb_operator,
    kubernetes_manifest.delete_strimzi_rb_watched,
    kubernetes_manifest.delete_strimzi_rb_entity
  ]
}
ime_sleep.wait_for_rb_deletion
# -----------------------------------------------------------------------------
# Strimzi Kafka Operator Helm Release
# -----------------------------------------------------------------------------
resource "helm_release" "strimzi_operator" {
  name       = "strimzi-kafka-operator"
  repository = "https://strimzi.io/charts/"
  chart      = "strimzi-kafka-operator"
  version    = var.strimzi_operator_version
  namespace  = var.kafka_namespace

  create_namespace = !var.create_namespace

  # Force recreation to clean up orphaned resources
  force_update = true
  cleanup_on_fail = true
  
  # Wait for operator to be ready
  wait          = true
  wait_for_jobs = true
  timeout       = 600

  # Watch only this namespace (array format)
  set {
    name  = "watchNamespaces[0]"
    value = var.kafka_namespace
  }

  # Resource limits for operator pods
  set {
    name  = "resources.requests.cpu"
    value = "200m"
  }

  set {
    name  = "resources.requests.memory"
    value = "256Mi"
  }

  set {
    name  = "resources.limits.cpu"
    value = "500m"
  }

  set {
    name  = "resources.limits.memory"
    value = "512Mi"
  }

  # Logging level
  set {
    name  = "logLevel"
    value = "INFO"
  }

  depends_on = [
    kubernetes_namespace.kafka,
    terraform_data.cleanup_strimzi_rolebindings
  ]
}

# -----------------------------------------------------------------------------
# Kafka Metrics ConfigMap (JMX Prometheus Exporter)
# -----------------------------------------------------------------------------
resource "kubernetes_config_map" "kafka_metrics" {
  metadata {
    name      = "kafka-metrics"
    namespace = var.kafka_namespace
  }

  data = {
    "kafka-metrics-config.yml" = file("${path.module}/metrics-config.yml")
  }

  depends_on = [
    kubernetes_namespace.kafka,
    helm_release.strimzi_operator
  ]
}

# -----------------------------------------------------------------------------
# Strimzi Kafka Cluster (KRaft Mode)
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "kafka_cluster" {
  yaml_body = <<-YAML
    apiVersion: kafka.strimzi.io/v1beta2
    kind: Kafka
    metadata:
      name: ${var.kafka_cluster_name}
      namespace: ${var.kafka_namespace}
      annotations:
        strimzi.io/kraft: "enabled"
    spec:
      kafka:
        version: "${var.kafka_version}"
        replicas: ${var.kafka_broker_replicas}
        
        # KRaft metadata version
        metadataVersion: ${var.kafka_metadata_version}
        
        # Listeners configuration
        listeners:
          - name: plain
            port: 9092
            type: internal
            tls: false
          - name: tls
            port: 9093
            type: internal
            tls: true
        
        # Kafka broker configuration
        config:
          # Log retention
          log.retention.hours: ${var.kafka_log_retention_hours}
          log.segment.bytes: 1073741824
          log.retention.check.interval.ms: 300000
          
          # Partition and replication defaults
          num.partitions: ${var.kafka_num_partitions}
          default.replication.factor: ${var.kafka_default_replication_factor}
          min.insync.replicas: ${var.kafka_min_insync_replicas}
          
          # Topic management
          auto.create.topics.enable: ${var.kafka_auto_create_topics_enable}
          delete.topic.enable: ${var.kafka_delete_topic_enable}
          
          # Performance tuning
          compression.type: producer
          num.network.threads: 3
          num.io.threads: 8
          socket.send.buffer.bytes: 102400
          socket.receive.buffer.bytes: 102400
          socket.request.max.bytes: 104857600
          
          # Leader election
          unclean.leader.election.enable: false
          leader.imbalance.check.interval.seconds: 300
          leader.imbalance.per.broker.percentage: 10
        
        # Storage configuration
        storage:
          type: persistent-claim
          size: ${var.kafka_broker_storage_size}
          storageClass: ${var.kafka_storage_class}
          deleteClaim: false
        
        # Resource allocation
        resources:
          requests:
            memory: ${var.kafka_broker_resources.requests.memory}
            cpu: ${var.kafka_broker_resources.requests.cpu}
          limits:
            memory: ${var.kafka_broker_resources.limits.memory}
            cpu: ${var.kafka_broker_resources.limits.cpu}
        
        # JVM options
        jvmOptions:
          -Xms: ${var.kafka_broker_heap_min}
          -Xmx: ${var.kafka_broker_heap_max}
          -XX:
            +UseG1GC: true
            MaxGCPauseMillis: 20
            InitiatingHeapOccupancyPercent: 35
            G1HeapRegionSize: 16M
        
        # Metrics configuration (Prometheus JMX Exporter)
        metricsConfig:
          type: jmxPrometheusExporter
          valueFrom:
            configMapKeyRef:
              name: kafka-metrics
              key: kafka-metrics-config.yml
      
      # Entity Operator (manages topics and users via CRDs)
      entityOperator:
        topicOperator:
          resources:
            requests:
              memory: 256Mi
              cpu: 100m
            limits:
              memory: 512Mi
              cpu: 500m
        userOperator:
          resources:
            requests:
              memory: 256Mi
              cpu: 100m
            limits:
              memory: 512Mi
              cpu: 500m
  YAML

  depends_on = [
    helm_release.strimzi_operator,
    kubernetes_config_map.kafka_metrics
  ]
}

# -----------------------------------------------------------------------------
# Wait for Kafka cluster to be ready
# -----------------------------------------------------------------------------
resource "time_sleep" "wait_for_kafka" {
  count = var.kafka_wait_for_deployment ? 1 : 0

  create_duration = "180s"

  depends_on = [
    kubectl_manifest.kafka_cluster
  ]

  triggers = {
    kafka_cluster = kubectl_manifest.kafka_cluster.yaml_body_parsed
  }
}
