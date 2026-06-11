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

# NOTE: Automatic gp2 default-class patching was removed because newer EKS clusters may not have a "gp2" StorageClass.
# If you are upgrading an older cluster that still has gp2 marked as default, remove that annotation manually to avoid multiple defaults:
# kubectl annotate storageclass gp2 storageclass.kubernetes.io/is-default-class="false" --overwrite
