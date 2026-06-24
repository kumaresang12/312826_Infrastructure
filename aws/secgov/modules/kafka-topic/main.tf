# =============================================================================
# Kafka Topic Sub-Module (SecGov)
# =============================================================================

resource "kubernetes_manifest" "topic" {
  manifest = {
    apiVersion = "kafka.strimzi.io/v1"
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

  # Strimzi sets a finalizer on every KafkaTopic that prevents Kubernetes from
  # deleting the CRD object until the topic operator has removed the underlying
  # Kafka topic. If the operator or Kafka cluster is unavailable at deletion
  # time the finalizer never clears and OpenTofu hangs indefinitely.
  #
  # This destroy-time provisioner strips the finalizer before OpenTofu sends
  # the DELETE request so the Kubernetes API can remove the object immediately.
  # Using "|| true" so a resource that was already deleted or never had a
  # finalizer does not fail the destroy plan.
  provisioner "local-exec" {
    when    = destroy
    command = <<-EOT
      kubectl patch kafkatopic "${self.manifest.metadata.name}" \
        -n "${self.manifest.metadata.namespace}" \
        --type=json \
        -p='[{"op":"remove","path":"/metadata/finalizers"}]' \
        2>/dev/null || true
    EOT
  }

  # Hard cap on the delete wait so a stuck finalizer cannot block the pipeline
  # beyond this window even if the patch above is skipped for any reason.
  timeouts {
    delete = "3m"
  }
}
