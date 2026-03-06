# =============================================================================
# Local Variables
# =============================================================================

locals {
  # SSM prefix consistent with other modules
  ssm_prefix = "/${var.environment_name}/riai"

  # EKS cluster name from variable or SSM
  eks_cluster_name = var.eks_cluster_name != "" ? var.eks_cluster_name : data.aws_ssm_parameter.eks_cluster_name[0].value

  # Common tags for all resources
  common_tags = merge(
    var.common_tags,
    {
      EnvironmentName = var.environment_name
      EnvironmentType = var.environment_type
      Application     = "kafka"
      ClientId        = var.client_id
      Product         = var.product
      Owner           = var.owner
      ManagedBy       = var.managed_by
    },
    var.tags
  )

  # Kafka connection info (Strimzi service naming: <cluster-name>-kafka-bootstrap)
  kafka_bootstrap_servers = "${var.kafka_cluster_name}-kafka-bootstrap.${var.kafka_namespace}.svc.cluster.local:${var.kafka_service_port}"
}
