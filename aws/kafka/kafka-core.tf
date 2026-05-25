# =============================================================================
# Kafka Deployment using Strimzi Operator
# =============================================================================
# This file deploys Kafka using the Strimzi Kafka Operator
# - Uses KRaft mode (no Zookeeper required)
# - Strimzi provides production-ready Kafka on Kubernetes with CRDs
# - Chart: https://strimzi.io/charts/
# NOTE: Orphaned RoleBindings are cleaned up in the workflow before apply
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

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
  }
}

# -----------------------------------------------------------------------------
# Strimzi Kafka Operator Helm Release
# -----------------------------------------------------------------------------
resource "helm_release" "strimzi_operator" {
  name             = "strimzi-kafka-operator"
  repository       = "https://strimzi.io/charts/"
  chart            = "strimzi-kafka-operator"
  version          = var.strimzi_operator_version
  namespace        = var.kafka_namespace

  create_namespace = false  # We create the namespace ourselves

  # Installation options - be permissive
  atomic          = false
  force_update    = true
  cleanup_on_fail = true
  replace         = true
  
  # Wait for operator to be ready
  wait          = true
  wait_for_jobs = true
  # Was: 300
  timeout = 900 # 15 minutes (adjust to 600–1200 depending on cluster speed)

  # Do not watch other namespaces, only this one
  set {
    name  = "watchAnyNamespace"
    value = "false"
  }

  # Resource limits for operator pods
  set {
    name  = "resources.requests.cpu"
    value = var.strimzi_operator_resources.requests.cpu
  }

  set {
    name  = "resources.requests.memory"
    value = var.strimzi_operator_resources.requests.memory
  }

  set {
    name  = "resources.limits.cpu"
    value = var.strimzi_operator_resources.limits.cpu
  }

  set {
    name  = "resources.limits.memory"
    value = var.strimzi_operator_resources.limits.memory
  }

  # Logging level
  set {
    name  = "logLevel"
    value = "INFO"
  }

  depends_on = [
    kubernetes_namespace.kafka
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
# Strimzi KafkaNodePool (required for Strimzi 0.49+)
# -----------------------------------------------------------------------------
resource "kubectl_manifest" "kafka_nodepool" {
  yaml_body = <<-YAML
    apiVersion: kafka.strimzi.io/v1beta2
    kind: KafkaNodePool
    metadata:
      name: kafka-brokers
      namespace: ${var.kafka_namespace}
      labels:
        strimzi.io/cluster: ${var.kafka_cluster_name}
    spec:
      replicas: ${var.kafka_broker_replicas}
      roles:
        - controller
        - broker
      storage:
        type: persistent-claim
        size: ${var.kafka_broker_storage_size}
        class: ${var.kafka_storage_class}
        deleteClaim: false
      resources:
        requests:
          memory: ${var.kafka_broker_resources.requests.memory}
          cpu: ${var.kafka_broker_resources.requests.cpu}
        limits:
          memory: ${var.kafka_broker_resources.limits.memory}
          cpu: ${var.kafka_broker_resources.limits.cpu}
      jvmOptions:
        -Xms: ${var.kafka_broker_heap_min}
        -Xmx: ${var.kafka_broker_heap_max}
        -XX:
          UseG1GC: "true"
          MaxGCPauseMillis: "20"
          InitiatingHeapOccupancyPercent: "35"
          G1HeapRegionSize: "16M"
  YAML

  depends_on = [
    helm_release.strimzi_operator,
    kubernetes_config_map.kafka_metrics
  ]
}

# -----------------------------------------------------------------------------
# Strimzi Kafka Cluster (KRaft Mode with NodePools)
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
        strimzi.io/node-pools: "enabled"
    spec:
      kafka:
        version: "${var.kafka_version}"
        metadataVersion: "${var.kafka_metadata_version}"
        
        # Listeners configuration
        listeners:
          - name: plain
            port: 9092
            type: internal
            tls: false
            authentication:
              type: scram-sha-512
          - name: tls
            port: 9093
            type: internal
            tls: true
            authentication:
              type: scram-sha-512
        authorization:
          type: simple
        
        # Kafka broker configuration
        # NOTE: Security-related properties (sasl.*, security.*, listener.*, listeners,
        # inter.broker.listener.name, authorizer.*) are FORBIDDEN in spec.kafka.config
        # per Strimzi docs. Strimzi manages all of these automatically from:
        #   - spec.kafka.listeners (authentication.type: scram-sha-512)
        #   - spec.kafka.authorization (type: simple)
        config:
          
          # Log retention
          log.retention.hours: ${var.kafka_log_retention_hours}
          log.segment.bytes: 1073741824
          log.retention.check.interval.ms: 300000
          
          # Partition and replication defaults
          num.partitions: ${var.kafka_num_partitions}
          default.replication.factor: ${var.kafka_default_replication_factor}
          min.insync.replicas: ${var.kafka_min_insync_replicas}
          
          # Internal topic replication (must be <= number of brokers)
          # Set to 1 for single-broker dev/demo environments
          offsets.topic.replication.factor: ${var.kafka_offsets_topic_replication_factor}
          transaction.state.log.replication.factor: ${var.kafka_transaction_state_log_replication_factor}
          transaction.state.log.min.isr: ${var.kafka_transaction_state_log_min_isr}
          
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
        
        # Metrics configuration (Prometheus JMX Exporter)
        metricsConfig:
          type: jmxPrometheusExporter
          valueFrom:
            configMapKeyRef:
              name: kafka-metrics
              key: kafka-metrics-config.yml

      entityOperator:
        topicOperator:
          resources:
            requests:
              cpu: ${var.kafka_topic_operator_resources.requests.cpu}
              memory: ${var.kafka_topic_operator_resources.requests.memory}
            limits:
              cpu: ${var.kafka_topic_operator_resources.limits.cpu}
              memory: ${var.kafka_topic_operator_resources.limits.memory}
        userOperator:
          resources:
            requests:
              cpu: ${var.kafka_user_operator_resources.requests.cpu}
              memory: ${var.kafka_user_operator_resources.requests.memory}
            limits:
              cpu: ${var.kafka_user_operator_resources.limits.cpu}
              memory: ${var.kafka_user_operator_resources.limits.memory}

      # ------------------------------------------------------------------
      # Strimzi built-in Kafka Exporter — exposes consumer group lag
      # metrics on port 9404 as a Prometheus /metrics endpoint.
      # Service: kafka-cluster-kafka-exporter.kafka.svc.cluster.local:9404
      # Scraped by ADOT prometheus receiver in the otel-monitoring module.
      # ------------------------------------------------------------------
      kafkaExporter:
        topicRegex: ".*"
        groupRegex: ".*"
        resources:
          requests:
            cpu: "200m"
            memory: "64Mi"
          limits:
            cpu: "500m"
            memory: "128Mi"
  YAML

  depends_on = [
    helm_release.strimzi_operator,
    kubernetes_config_map.kafka_metrics,
    kubectl_manifest.kafka_nodepool
  ]
}

# -----------------------------------------------------------------------------
# Kafka Exporter Service
# Strimzi 0.49+ creates the kafka-exporter Deployment but does NOT create its
# Service automatically. We create it explicitly so the ADOT prometheus
# receiver can scrape consumer-group lag metrics at port 9404.
# Selector matches the labels Strimzi applies to the kafka-exporter pods.
# -----------------------------------------------------------------------------
resource "kubernetes_service" "kafka_exporter" {
  count = var.kafka_metrics_enabled ? 1 : 0

  metadata {
    name      = "${var.kafka_cluster_name}-kafka-exporter"
    namespace = var.kafka_namespace
    labels = {
      "strimzi.io/cluster" = var.kafka_cluster_name
      "app"                = "kafka-exporter"
      "managed-by"         = var.managed_by
    }
  }

  spec {
    selector = {
      "strimzi.io/cluster" = var.kafka_cluster_name
      "strimzi.io/name"    = "${var.kafka_cluster_name}-kafka-exporter"
    }

    port {
      name        = "metrics"
      port        = 9404
      target_port = 9404
      protocol    = "TCP"
    }

    type = "ClusterIP"
  }

  depends_on = [kubectl_manifest.kafka_cluster]
}

# -----------------------------------------------------------------------------
# Broker pod restart after Strimzi operator upgrade
# Fixes certificate mismatch when the operator regenerates CA secrets.
# Only triggered when the Strimzi version changes.
# -----------------------------------------------------------------------------
resource "null_resource" "restart_kafka_broker_on_operator_upgrade" {
  triggers = {
    strimzi_version = var.strimzi_operator_version
  }

  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      echo "Strimzi upgrade detected (${var.strimzi_operator_version}): checking for broker pods..."
      BROKER_COUNT=$(kubectl get pods -n ${var.kafka_namespace} \
        -l strimzi.io/cluster=${var.kafka_cluster_name},strimzi.io/kind=KafkaNodePool \
        --no-headers 2>/dev/null | wc -l | tr -d ' ')
      if [ "$BROKER_COUNT" -eq "0" ]; then
        echo "No broker pods found - skipping restart (fresh install or pods not yet scheduled)."
        exit 0
      fi
      echo "Found $BROKER_COUNT broker pod(s) - restarting..."
      kubectl delete pods -n ${var.kafka_namespace} \
        -l strimzi.io/cluster=${var.kafka_cluster_name},strimzi.io/kind=KafkaNodePool \
        --ignore-not-found=true
      kubectl wait pods -n ${var.kafka_namespace} \
        -l strimzi.io/cluster=${var.kafka_cluster_name},strimzi.io/kind=KafkaNodePool \
        --for=condition=Ready --timeout=180s
      echo "Broker pods ready."
    EOT
  }

  depends_on = [
    helm_release.strimzi_operator,
    kubectl_manifest.kafka_cluster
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
    kafka_cluster = md5(kubectl_manifest.kafka_cluster.yaml_body)
  }
}
