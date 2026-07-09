# =============================================================================
# Milvus Deployment using Helm (Azure / AKS)
# =============================================================================
# Azure port of aws/milvus/milvus-core.tf. Deploys the Milvus vector database
# on AKS with the official Zilliz Helm chart, backed by Azure Blob Storage
# (externalS3 with cloudProvider = "azure") instead of S3/IRSA. etcd + Pulsar
# are bundled (same as AWS). Optional scheduling onto the dedicated node pool.
# =============================================================================

# Create Kubernetes namespace for Milvus
resource "kubernetes_namespace" "milvus" {
  metadata {
    name = var.milvus_namespace
    labels = {
      name             = var.milvus_namespace
      environment      = var.environment_name
      environment_type = var.environment_type
    }
  }

  lifecycle {
    ignore_changes = [
      # Dynatrace OneAgent Operator adds these labels dynamically
      metadata[0].labels["dynakube.internal.dynatrace.com/instance"],
      metadata[0].labels["dynatrace.com/inject"],
    ]
  }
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
  # Service Configuration (ClusterIP — Milvus is consumed in-cluster over gRPC)
  # =============================================================================
  set {
    name  = "service.type"
    value = var.milvus_service_type
  }

  set {
    name  = "service.port"
    value = var.milvus_service_port
  }

  # =============================================================================
  # Object Storage — Azure Blob Storage (replaces AWS external S3 + IRSA)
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
    name  = "externalS3.cloudProvider"
    value = "azure"
  }

  # For the Azure provider, Milvus builds the endpoint from the account name
  # (accessKey) + host suffix -> https://<account>.blob.<host>.
  set {
    name  = "externalS3.host"
    value = var.blob_endpoint_suffix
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
    value = local.milvus_storage_container
  }

  # Storage account name as accessKey, account key as secretKey.
  set {
    name  = "externalS3.accessKey"
    value = local.milvus_storage_account_name
  }

  set_sensitive {
    name  = "externalS3.secretKey"
    value = local.milvus_storage_account_key
  }

  set {
    name  = "externalS3.useIAM"
    value = "false"
  }

  # Object-storage root path (prefix inside the container). MUST be non-empty:
  # Milvus 2.6 StorageV2 (arrow filesystem) fails query/streaming node init with
  # "CreateDir requires a non-empty path" when the rootPath is empty. With
  # externalS3.enabled=true the chart renders the config's minio.rootPath from
  # externalS3.rootPath (NOT minio.rootPath — that only applies to bundled MinIO).
  set {
    name  = "externalS3.rootPath"
    value = var.milvus_root_path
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
  # Pulsar Configuration
  # =============================================================================
  set {
    name  = "pulsar.enabled"
    value = tostring(var.pulsar_enabled)
  }
  set {
    name  = "pulsarv3.enabled"
    value = tostring(var.pulsarv3_enabled)
  }

  # Pulsar Bookie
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

  # Pulsar Broker
  set {
    name  = "pulsar.broker.replicaCount"
    value = var.pulsar_broker_replicas
  }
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

  # Pulsar Proxy
  set {
    name  = "pulsar.proxy.replicaCount"
    value = var.pulsar_proxy_replicas
  }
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

  # Pulsar Zookeeper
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

  # Pulsar Autorecovery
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

  # =============================================================================
  # Streaming Node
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
  # Data Node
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
  # Index Node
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
  # MixCoord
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
  # Query Node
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

  # Query Node disk (ephemeral-storage) + mmap — only when mmap is enabled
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
  dynamic "set" {
    for_each = var.querynode_mmap_enabled ? [1] : []
    content {
      name = "extraConfigFiles.user\\.yaml"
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
  # Dedicated Node Pool Scheduling (only when enable_dedicated_node_pool = true)
  # Mirrors the AWS nodeSelector.nodeclass = "milvus" wiring.
  # =============================================================================
  dynamic "set" {
    for_each = var.enable_dedicated_node_pool ? toset([
      "nodeSelector.nodeclass",
      "etcd.nodeSelector.nodeclass",
      "pulsar.bookkeeper.nodeSelector.nodeclass",
      "pulsar.broker.nodeSelector.nodeclass",
      "pulsar.proxy.nodeSelector.nodeclass",
      "pulsar.zookeeper.nodeSelector.nodeclass",
      "pulsar.autorecovery.nodeSelector.nodeclass",
    ]) : []
    content {
      name  = set.value
      value = "milvus"
    }
  }

  depends_on = [
    kubernetes_namespace.milvus,
    kubernetes_storage_class.milvus_disk,
    azurerm_storage_container.milvus,
    azurerm_kubernetes_cluster_node_pool.milvus,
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
