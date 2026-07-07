# =============================================================================
# Milvus Dedicated AKS Node Pool (replaces aws/milvus/node-group.tf)
# =============================================================================
# Azure equivalent of the AWS dedicated EKS node group. Optionally creates a
# user node pool on the existing AKS cluster, labeled `nodeclass = milvus`, so
# Milvus workloads land on dedicated nodes via nodeSelector (set in
# milvus-core.tf, gated on the same toggle).
#
# Default is DISABLED — like azure/keycloak and azure/temporal, Milvus can run
# on the existing (autoscaling) system/default node pool. Enable it for
# production isolation. Creating a node pool requires control-plane access to
# the cluster (the CI service principal holds Contributor).
# =============================================================================

resource "azurerm_kubernetes_cluster_node_pool" "milvus" {
  count = var.enable_dedicated_node_pool ? 1 : 0

  name                  = var.node_pool_name
  kubernetes_cluster_id = data.azurerm_kubernetes_cluster.aks.id
  vm_size               = var.node_pool_vm_size
  os_disk_size_gb       = var.node_pool_os_disk_size_gb
  zones                 = length(var.node_pool_zones) > 0 ? var.node_pool_zones : null

  # Autoscaling (parallels the EKS node group scaling_config).
  auto_scaling_enabled = var.node_pool_enable_auto_scaling
  node_count           = var.node_pool_enable_auto_scaling ? null : var.node_pool_node_count
  min_count            = var.node_pool_enable_auto_scaling ? var.node_pool_min_count : null
  max_count            = var.node_pool_enable_auto_scaling ? var.node_pool_max_count : null

  # Schedule Milvus here via nodeSelector (nodeclass=milvus).
  node_labels = {
    nodeclass = "milvus"
  }

  # Optional subnet override (defaults to the cluster's node subnet when empty).
  vnet_subnet_id = var.node_pool_subnet_id != "" ? var.node_pool_subnet_id : null

  tags = local.common_tags

  lifecycle {
    ignore_changes = [node_count]
  }
}
