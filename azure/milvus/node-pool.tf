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
#
# Subnet wiring: the cluster uses Azure CNI with dynamic pod IP allocation, so
# Azure enforces "all or none" of the node pools setting a pod subnet. The node
# + pod subnet IDs are resolved in kv-inputs.tf from the network handover
# (published by azure/network) or the *_subnet_id overrides.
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

  # Subnet wiring — inherit the cluster's node + pod subnets from the existing
  # default node pool unless overridden. Azure requires "all or none" of the
  # cluster's node pools to set a pod subnet (Azure CNI dynamic IP allocation),
  # so when the default pool has a pod_subnet_id the new pool must set it too.
  vnet_subnet_id = local.node_pool_vnet_subnet_id
  pod_subnet_id  = local.node_pool_pod_subnet_id

  tags = local.common_tags

  lifecycle {
    ignore_changes = [node_count]
  }
}
