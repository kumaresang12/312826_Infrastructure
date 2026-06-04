# =============================================================================
# Storage Class for Milvus etcd
# =============================================================================
# Milvus uses etcd as meta storage and requires gp3 StorageClass for PVC
# This is based on the official Milvus EKS deployment guide
# =============================================================================

resource "kubernetes_storage_class" "ebs_gp3" {
  count = var.create_storage_class ? 1 : 0

  metadata {
    name = var.storage_class_name
    annotations = var.set_storage_class_default ? {
      "storageclass.kubernetes.io/is-default-class" = "true"
    } : {}
  }

  storage_provisioner    = "ebs.csi.aws.com"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true
  reclaim_policy         = "Delete"

  parameters = {
    type      = "gp3"
    encrypted = "true"
  }
}

# NOTE: The gp2 storage class patching has been removed as modern EKS clusters
# (1.23+) no longer include gp2 by default. If you need to patch gp2, do it manually:
# kubectl annotate storageclass gp2 storageclass.kubernetes.io/is-default-class=false --overwrite
