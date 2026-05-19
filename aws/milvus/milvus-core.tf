# =============================================================================
# Milvus Deployment using Helm
# =============================================================================
# Deploys Milvus vector database on EKS using the official Helm chart
# Reference: https://milvus.io/docs/eks.md
# =============================================================================

# Create Kubernetes namespace for Milvus
resource "kubernetes_namespace" "milvus" {
  metadata {
    name = "${var.milvus_namespace}"
    labels = {
      name             = var.milvus_namespace
      environment      = var.environment_name
      environment_type = var.environment_type
    }
  }

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds this label dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
    ]
  }
}

# Create service account with IAM role annotation (for IRSA)
resource "kubernetes_service_account" "milvus" {
  count = var.s3_use_iam_role ? 1 : 0

  metadata {
    name      = "milvus"
    namespace = kubernetes_namespace.milvus.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = aws_iam_role.milvus[0].arn
    }
  }

  depends_on = [kubernetes_namespace.milvus]
}

# =============================================================================
# Milvus Helm Release
# =============================================================================

resource "helm_release" "milvus" {
  name       = var.milvus_release_name
  repository = "https://zilliztech.github.io/milvus-helm/"
  chart      = "milvus"
  version    = var.milvus_chart_version != "" ? var.milvus_chart_version : null
  namespace  = kubernetes_namespace.milvus.metadata[0].name
  timeout    = 900 # 15 minutes

  # Cluster mode
  set {
    name  = "cluster.enabled"
    value = tostring(var.milvus_cluster_enabled)
  }

  # =============================================================================
  # Service Configuration
  # =============================================================================

  set {
    name  = "service.type"
    value = var.milvus_service_type
  }

  set {
    name  = "service.port"
    value = var.milvus_service_port
  }

  # AWS Load Balancer annotations (if using LoadBalancer type)
  dynamic "set" {
    for_each = var.milvus_service_type == "LoadBalancer" ? [1] : []
    content {
      name  = "service.annotations.service\\.beta\\.kubernetes\\.io/aws-load-balancer-type"
      value = "external"
    }
  }

  dynamic "set" {
    for_each = var.milvus_service_type == "LoadBalancer" ? [1] : []
    content {
      name  = "service.annotations.service\\.beta\\.kubernetes\\.io/aws-load-balancer-scheme"
      value = "internal"
    }
  }

  dynamic "set" {
    for_each = var.milvus_service_type == "LoadBalancer" ? [1] : []
    content {
      name  = "service.annotations.service\\.beta\\.kubernetes\\.io/aws-load-balancer-nlb-target-type"
      value = "ip"
    }
  }

  # =============================================================================
  # Disable MinIO and use external S3
  # =============================================================================

  set {
    name  = "minio.enabled"
    value = "false"
  }

  set {
    name  = "externalS3.enabled"
    value = "true"
  }

  set {
    name  = "externalS3.host"
    value = "s3.${var.aws_region}.amazonaws.com"
  }

  set {
    name  = "externalS3.port"
    value = "443"
  }

  set {
    name  = "externalS3.useSSL"
    value = "true"
  }

  set {
    name  = "externalS3.bucketName"
    value = var.create_s3_bucket ? aws_s3_bucket.milvus[0].id : var.s3_bucket_name
  }

  set {
    name  = "externalS3.cloudProvider"
    value = "aws"
  }

  set {
    name  = "externalS3.region"
    value = var.aws_region
  }

  # Use IAM role (IRSA) for S3 access
  set {
    name  = "externalS3.useIAM"
    value = tostring(var.s3_use_iam_role)
  }

  # Access key configuration (only when not using IAM role)
  dynamic "set" {
    for_each = var.s3_use_iam_role ? [] : [1]
    content {
      name  = "externalS3.accessKey"
      value = var.s3_access_key
    }
  }

  dynamic "set" {
    for_each = var.s3_use_iam_role ? [] : [1]
    content {
      name  = "externalS3.secretKey"
      value = var.s3_secret_key
    }
  }

  # =============================================================================
  # Service Account Configuration (for IRSA)
  # =============================================================================

  dynamic "set" {
    for_each = var.s3_use_iam_role ? [1] : []
    content {
      name  = "serviceAccount.create"
      value = "false"
    }
  }

  dynamic "set" {
    for_each = var.s3_use_iam_role ? [1] : []
    content {
      name  = "serviceAccount.name"
      value = "milvus"
    }
  }

  # =============================================================================
  # HA Configurations - Root Coordinator
  # =============================================================================

  set {
    name  = "rootCoordinator.replicas"
    value = var.root_coordinator_replicas
  }

  set {
    name  = "rootCoordinator.activeStandby.enabled"
    value = tostring(var.coordinator_active_standby)
  }

  set {
    name  = "rootCoordinator.resources.limits.cpu"
    value = var.root_coordinator_cpu_limit
  }

  set {
    name  = "rootCoordinator.resources.limits.memory"
    value = var.root_coordinator_memory_limit
  }

  # =============================================================================
  # HA Configurations - Index Coordinator
  # =============================================================================

  set {
    name  = "indexCoordinator.replicas"
    value = var.index_coordinator_replicas
  }

  set {
    name  = "indexCoordinator.activeStandby.enabled"
    value = tostring(var.coordinator_active_standby)
  }

  set {
    name  = "indexCoordinator.resources.limits.cpu"
    value = var.index_coordinator_cpu_limit
  }

  set {
    name  = "indexCoordinator.resources.limits.memory"
    value = var.index_coordinator_memory_limit
  }

  # =============================================================================
  # HA Configurations - Query Coordinator
  # =============================================================================

  set {
    name  = "queryCoordinator.replicas"
    value = var.query_coordinator_replicas
  }

  set {
    name  = "queryCoordinator.activeStandby.enabled"
    value = tostring(var.coordinator_active_standby)
  }

  set {
    name  = "queryCoordinator.resources.limits.cpu"
    value = var.query_coordinator_cpu_limit
  }

  set {
    name  = "queryCoordinator.resources.limits.memory"
    value = var.query_coordinator_memory_limit
  }

  # =============================================================================
  # HA Configurations - Data Coordinator
  # =============================================================================

  set {
    name  = "dataCoordinator.replicas"
    value = var.data_coordinator_replicas
  }

  set {
    name  = "dataCoordinator.activeStandby.enabled"
    value = tostring(var.coordinator_active_standby)
  }

  set {
    name  = "dataCoordinator.resources.limits.cpu"
    value = var.data_coordinator_cpu_limit
  }

  set {
    name  = "dataCoordinator.resources.limits.memory"
    value = var.data_coordinator_memory_limit
  }

  # =============================================================================
  # Proxy Configuration
  # =============================================================================

  set {
    name  = "proxy.replicas"
    value = var.proxy_replicas
  }

  set {
    name  = "proxy.resources.limits.cpu"
    value = var.proxy_cpu_limit
  }

  set {
    name  = "proxy.resources.limits.memory"
    value = var.proxy_memory_limit
  }

  set {
    name  = "proxy.resources.requests.cpu"
    value = var.proxy_cpu_request
  }

  set {
    name  = "proxy.resources.requests.memory"
    value = var.proxy_memory_request
  }

  # =============================================================================
  # etcd Configuration
  # =============================================================================

  set {
    name  = "etcd.replicaCount"
    value = var.etcd_replicas
  }

  set {
    name  = "etcd.persistence.storageClass"
    value = var.storage_class_name
  }

  set {
    name  = "etcd.persistence.size"
    value = var.etcd_storage_size
  }

  # =============================================================================
  # Pulsar Configuration
  # =============================================================================

  set {
    name  = "pulsar.enabled"
    value = tostring(var.pulsar_enabled)
  }

  # Pulsar Bookie resources
  set {
    name  = "pulsar.bookkeeper.replicaCount"
    value = var.pulsar_bookie_replicas
  }

  set {
    name  = "pulsar.bookkeeper.resources.requests.cpu"
    value = var.pulsar_bookie_cpu_request
  }

  set {
    name  = "pulsar.bookkeeper.resources.limits.cpu"
    value = var.pulsar_bookie_cpu_limit
  }

  set {
    name  = "pulsar.bookkeeper.resources.requests.memory"
    value = var.pulsar_bookie_memory_request
  }

  set {
    name  = "pulsar.bookkeeper.resources.limits.memory"
    value = var.pulsar_bookie_memory_limit
  }

  # Pulsar Broker resources
  set {
    name  = "pulsar.broker.resources.requests.cpu"
    value = var.pulsar_broker_cpu_request
  }

  set {
    name  = "pulsar.broker.resources.limits.cpu"
    value = var.pulsar_broker_cpu_limit
  }

  set {
    name  = "pulsar.broker.resources.requests.memory"
    value = var.pulsar_broker_memory_request
  }

  set {
    name  = "pulsar.broker.resources.limits.memory"
    value = var.pulsar_broker_memory_limit
  }

  # Pulsar Proxy resources
  set {
    name  = "pulsar.proxy.resources.requests.cpu"
    value = var.pulsar_proxy_cpu_request
  }

  set {
    name  = "pulsar.proxy.resources.limits.cpu"
    value = var.pulsar_proxy_cpu_limit
  }

  set {
    name  = "pulsar.proxy.resources.requests.memory"
    value = var.pulsar_proxy_memory_request
  }

  set {
    name  = "pulsar.proxy.resources.limits.memory"
    value = var.pulsar_proxy_memory_limit
  }

  # Pulsar Zookeeper resources
  set {
    name  = "pulsar.zookeeper.replicaCount"
    value = var.pulsar_zookeeper_replicas
  }

  set {
    name  = "pulsar.zookeeper.resources.requests.cpu"
    value = var.pulsar_zookeeper_cpu_request
  }

  set {
    name  = "pulsar.zookeeper.resources.requests.memory"
    value = var.pulsar_zookeeper_memory_request
  }

  set {
    name  = "pulsar.zookeeper.resources.limits.cpu"
    value = var.pulsar_zookeeper_cpu_limit
  }

  set {
    name  = "pulsar.zookeeper.resources.limits.memory"
    value = var.pulsar_zookeeper_memory_limit
  }

  # Pulsar Autorecovery resources
  set {
    name  = "pulsar.autorecovery.resources.requests.cpu"
    value = var.pulsar_autorecovery_cpu_request
  }

  set {
    name  = "pulsar.autorecovery.resources.requests.memory"
    value = var.pulsar_autorecovery_memory_request
  }

  set {
    name  = "pulsar.autorecovery.resources.limits.cpu"
    value = var.pulsar_autorecovery_cpu_limit
  }

  set {
    name  = "pulsar.autorecovery.resources.limits.memory"
    value = var.pulsar_autorecovery_memory_limit
  }

  # Pulsar Broker replicas
  set {
    name  = "pulsar.broker.replicaCount"
    value = var.pulsar_broker_replicas
  }

  # Pulsar Proxy replicas
  set {
    name  = "pulsar.proxy.replicaCount"
    value = var.pulsar_proxy_replicas
  }

  # =============================================================================
  # Pulsar v3 Configuration (disable when using legacy pulsar)
  # =============================================================================

  set {
    name  = "pulsarv3.enabled"
    value = tostring(var.pulsarv3_enabled)
  }

  # =============================================================================
  # Streaming Node Configuration
  # =============================================================================

  set {
    name  = "streamingNode.replicas"
    value = var.streaming_node_replicas
  }

  set {
    name  = "streamingNode.resources.requests.cpu"
    value = var.streaming_node_cpu_request
  }

  set {
    name  = "streamingNode.resources.requests.memory"
    value = var.streaming_node_memory_request
  }

  set {
    name  = "streamingNode.resources.limits.cpu"
    value = var.streaming_node_cpu_limit
  }

  set {
    name  = "streamingNode.resources.limits.memory"
    value = var.streaming_node_memory_limit
  }

  # =============================================================================
  # Data Node Configuration
  # =============================================================================

  set {
    name  = "dataNode.replicas"
    value = var.datanode_replicas
  }

  set {
    name  = "dataNode.resources.requests.cpu"
    value = var.datanode_cpu_request
  }

  set {
    name  = "dataNode.resources.requests.memory"
    value = var.datanode_memory_request
  }

  set {
    name  = "dataNode.resources.limits.cpu"
    value = var.datanode_cpu_limit
  }

  set {
    name  = "dataNode.resources.limits.memory"
    value = var.datanode_memory_limit
  }

  # =============================================================================
  # Index Node Configuration
  # =============================================================================

  set {
    name  = "indexNode.replicas"
    value = var.indexnode_replicas
  }

  set {
    name  = "indexNode.resources.requests.cpu"
    value = var.indexnode_cpu_request
  }

  set {
    name  = "indexNode.resources.requests.memory"
    value = var.indexnode_memory_request
  }

  set {
    name  = "indexNode.resources.limits.cpu"
    value = var.indexnode_cpu_limit
  }

  set {
    name  = "indexNode.resources.limits.memory"
    value = var.indexnode_memory_limit
  }

  # =============================================================================
  # etcd Resource Configuration
  # =============================================================================

  set {
    name  = "etcd.resources.requests.cpu"
    value = var.etcd_cpu_request
  }

  set {
    name  = "etcd.resources.requests.memory"
    value = var.etcd_memory_request
  }

  set {
    name  = "etcd.resources.limits.cpu"
    value = var.etcd_cpu_limit
  }

  set {
    name  = "etcd.resources.limits.memory"
    value = var.etcd_memory_limit
  }

  # =============================================================================
  # MixCoord Configuration
  # =============================================================================

  set {
    name  = "mixCoordinator.resources.requests.cpu"
    value = var.mixcoord_cpu_request
  }

  set {
    name  = "mixCoordinator.resources.requests.memory"
    value = var.mixcoord_memory_request
  }

  set {
    name  = "mixCoordinator.resources.limits.cpu"
    value = var.mixcoord_cpu_limit
  }

  set {
    name  = "mixCoordinator.resources.limits.memory"
    value = var.mixcoord_memory_limit
  }

  # =============================================================================
  # Query Node Configuration
  # =============================================================================

  set {
    name  = "queryNode.replicas"
    value = var.querynode_replicas
  }

  set {
    name  = "queryNode.resources.requests.cpu"
    value = var.querynode_cpu_request
  }

  set {
    name  = "queryNode.resources.requests.memory"
    value = var.querynode_memory_request
  }

  set {
    name  = "queryNode.resources.limits.cpu"
    value = var.querynode_cpu_limit
  }

  set {
    name  = "queryNode.resources.limits.memory"
    value = var.querynode_memory_limit
  }

  # =============================================================================
  # Query Node Disk Configuration - only when mmap is enabled
  # Sets ephemeral-storage limit to prevent unbounded node disk usage.
  # =============================================================================

  dynamic "set" {
    for_each = var.querynode_mmap_enabled ? [1] : []
    content {
      name  = "queryNode.disk.enabled"
      value = "true"
    }
  }

  dynamic "set" {
    for_each = var.querynode_mmap_enabled ? [1] : []
    content {
      name  = "queryNode.disk.size.enabled"
      value = "true"
    }
  }

  dynamic "set" {
    for_each = var.querynode_mmap_enabled ? [1] : []
    content {
      name  = "queryNode.resources.limits.ephemeral-storage"
      value = var.querynode_disk_size
    }
  }

  dynamic "set" {
    for_each = var.querynode_mmap_enabled ? [1] : []
    content {
      name  = "queryNode.resources.requests.ephemeral-storage"
      value = var.querynode_disk_size
    }
  }

  # =============================================================================
  # Query Node MMap Configuration
  # =============================================================================

  dynamic "set" {
    for_each = var.querynode_mmap_enabled ? [1] : []
    content {
      name  = "extraConfigFiles.user\\.yaml"
      value = yamlencode({
        queryNode = {
          mmap = {
            mmapEnabled = true
          }
          lazyload = {
            enabled = true
          }
          tieredStorage = {
            evictionEnabled           = true
            backgroundEvictionEnabled = true
            diskHighWatermarkRatio    = 0.8
            diskLowWatermarkRatio     = 0.75
          }
        }
      })
    }
  }

  # =============================================================================
  # Dedicated Node Group Scheduling
  # =============================================================================

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "nodeSelector.dedicated"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "tolerations[0].key"
      value = "dedicated"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "tolerations[0].value"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "tolerations[0].effect"
      value = "NoSchedule"
    }
  }

  # etcd scheduling
  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "etcd.nodeSelector.dedicated"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "etcd.tolerations[0].key"
      value = "dedicated"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "etcd.tolerations[0].value"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "etcd.tolerations[0].effect"
      value = "NoSchedule"
    }
  }

  # Pulsar scheduling
  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.bookkeeper.nodeSelector.dedicated"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.bookkeeper.tolerations[0].key"
      value = "dedicated"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.bookkeeper.tolerations[0].value"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.bookkeeper.tolerations[0].effect"
      value = "NoSchedule"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.broker.nodeSelector.dedicated"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.broker.tolerations[0].key"
      value = "dedicated"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.broker.tolerations[0].value"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.broker.tolerations[0].effect"
      value = "NoSchedule"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.proxy.nodeSelector.dedicated"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.proxy.tolerations[0].key"
      value = "dedicated"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.proxy.tolerations[0].value"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.proxy.tolerations[0].effect"
      value = "NoSchedule"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.zookeeper.nodeSelector.dedicated"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.zookeeper.tolerations[0].key"
      value = "dedicated"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.zookeeper.tolerations[0].value"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.zookeeper.tolerations[0].effect"
      value = "NoSchedule"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.autorecovery.nodeSelector.dedicated"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.autorecovery.tolerations[0].key"
      value = "dedicated"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.autorecovery.tolerations[0].value"
      value = "milvus"
    }
  }

  dynamic "set" {
    for_each = var.milvus_dedicated_node_group ? [1] : []
    content {
      name  = "pulsar.autorecovery.tolerations[0].effect"
      value = "NoSchedule"
    }
  }

  depends_on = [
    kubernetes_namespace.milvus,
    kubernetes_service_account.milvus,
    kubernetes_storage_class.ebs_gp3,
    aws_s3_bucket.milvus
  ]
}

# =============================================================================
# Get Milvus Service Information
# =============================================================================

data "kubernetes_service" "milvus" {
  metadata {
    name      = var.milvus_release_name
    namespace = kubernetes_namespace.milvus.metadata[0].name
  }

  depends_on = [helm_release.milvus]
}
