# =============================================================================
# Storage Class for Milvus etcd / Pulsar (Azure)
# =============================================================================
# Azure equivalent of aws/milvus/milvus-storage-class.tf (which created a gp3
# EBS StorageClass). Milvus's etcd, Pulsar bookkeeper and Zookeeper need a
# block-storage StorageClass for their PVCs. This creates an Azure Managed Disk
# StorageClass (disk.csi.azure.com) with WaitForFirstConsumer binding.
#
# Set create_storage_class = false to reuse an existing StorageClass (e.g. the
# AKS built-in "managed-csi") by setting storage_class_name to it.
# =============================================================================

resource "kubernetes_storage_class" "milvus_disk" {
  count = var.create_storage_class ? 1 : 0

  metadata {
    name = var.storage_class_name
    annotations = var.set_storage_class_default ? {
      "storageclass.kubernetes.io/is-default-class" = "true"
    } : {}
  }

  storage_provisioner    = "disk.csi.azure.com"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true
  reclaim_policy         = "Delete"

  parameters = {
    skuName = var.storage_class_sku
  }
}
