# =============================================================================
# Foundation Module - production profile
# =============================================================================
# Parallels aws/foundation tfvars/production.tfvars (r6i.8xlarge ~ E8s_v5+).
environment_type = "production"

sku_tier                      = "Standard"
private_cluster_enabled       = false
node_pool_vm_size             = "Standard_E8s_v5"
node_pool_enable_auto_scaling = true
node_pool_min_count           = 3
node_pool_max_count           = 25
node_pool_os_disk_size_gb     = 100
node_pool_labels              = { nodeclass = "production" }

# Ingress (WAF in Prevention mode for production)
app_gateway_sku        = "WAF_v2"
app_gateway_enable_waf = true
app_gateway_waf_mode   = "Prevention"

# Azure Files (zone-redundant for production)
file_share_protocol    = "SMB"
file_share_quota_gb    = 256
file_share_replication = "ZRS"
