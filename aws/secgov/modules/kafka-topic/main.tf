# =============================================================================
# Kafka Topic Sub-Module (SecGov)
# =============================================================================

resource "kubernetes_manifest" "topic" {
  manifest = {
    apiVersion = "kafka.strimzi.io/v1beta2"
    kind       = "KafkaTopic"
    metadata = {
      name      = var.topic_resource_name
      namespace = var.kafka_namespace
      labels = {
        "strimzi.io/cluster" = var.kafka_cluster_name
        "app"                = "secgov"
        "component"          = "evidence-api"
      }
    }
    spec = {
      topicName  = var.topic_name
      partitions = var.topic_partitions
      replicas   = var.topic_replicas
      config = {
        "compression.type"                = "producer"
        "min.insync.replicas"             = tostring(var.topic_min_insync)
        "retention.ms"                    = tostring(var.topic_retention_ms)
        "segment.bytes"                   = tostring(var.topic_segment_bytes)
        "unclean.leader.election.enable"  = "false"
      }
    }
  }
}
