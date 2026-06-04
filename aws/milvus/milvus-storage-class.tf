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

# NOTE: Patching the default gp2 storage class is skipped due to Kubernetes API limitations.
# To manually set gp2 as non-default after deployment, run:
# kubectl patch storageclass gp2 -p '{"metadata": {"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
#
# The gp3 storage class will be marked as default, but both can coexist.
# Milvus will explicitly use the gp3 storage class via the storageClass parameter.
