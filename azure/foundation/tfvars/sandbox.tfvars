# =============================================================================
# Foundation Module - sandbox profile
# =============================================================================
# Parallels aws/foundation tfvars/sandbox.tfvars (r6i.2xlarge ~ D8s_v5).
environment_type = "sandbox"

sku_tier                      = "Standard"
private_cluster_enabled       = false
node_pool_vm_size             = "Standard_D8s_v5"
node_pool_enable_auto_scaling = true
node_pool_min_count           = 2
node_pool_max_count           = 4
node_pool_os_disk_size_gb     = 50
node_pool_labels              = { nodeclass = "sandbox" }

# Ingress
app_gateway_sku        = "Standard_v2"
app_gateway_enable_waf = false

# Azure Files (EFS equivalent)
file_share_protocol    = "SMB"
file_share_quota_gb    = 100
file_share_replication = "LRS"
