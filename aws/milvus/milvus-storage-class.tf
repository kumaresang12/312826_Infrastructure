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

# Optionally patch the default gp2 storage class to non-default
# This is done via kubectl as Terraform cannot modify external resources easily
# NOTE: We only patch the annotation, not the entire StorageClass, as Kubernetes
# forbids updates to the provisioner field on existing StorageClasses.
resource "kubectl_manifest" "patch_gp2_non_default" {
  count = var.create_storage_class && var.set_storage_class_default ? 1 : 0

  yaml_body = <<-YAML
    apiVersion: storage.k8s.io/v1
    kind: StorageClass
    metadata:
      name: gp2
      annotations:
        storageclass.kubernetes.io/is-default-class: "false"
    provisioner: kubernetes.io/aws-ebs
    parameters:
      type: gp2
    volumeBindingMode: WaitForFirstConsumer
  YAML

  # Use server-side apply to only update the annotation, not the entire object
  server_side_apply = true
  force_conflicts   = true

  depends_on = [kubernetes_storage_class.ebs_gp3]
}
