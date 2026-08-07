# =============================================================================
# Foundation Module - Root (Azure)
# =============================================================================
# Azure equivalent of aws/foundation. Wires the submodules (aks, app_gateway,
# file_share) together with their supporting resources (resource group, Log
# Analytics workspace, RBAC role assignments, optional sample Workload
# Identity) and the network inputs resolved in kv-inputs.tf.
# =============================================================================

data "azurerm_subscription" "current" {}
data "azurerm_client_config" "current" {}

locals {
  name_prefix = "${var.environment_name}-${lower(var.client_id)}"

  rg_name = var.resource_group_name != "" ? var.resource_group_name : "${local.name_prefix}-foundation-rg"

  aks_cluster_name = "${local.name_prefix}-aks"
  dns_prefix       = "${local.name_prefix}-aks"
  app_gateway_name = "${local.name_prefix}-agw"
  agw_pip_name     = "${local.name_prefix}-agw-pip"
  law_name         = "${local.name_prefix}-law"

  # Storage account names: 3-24 chars, lowercase alphanumeric only.
  storage_account_name = substr(replace(lower("${var.client_id}${var.environment_name}fs"), "-", ""), 0, 24)
  file_share_name      = "shared"

  common_tags = merge({
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Project         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
  }, var.tags)
}

# -----------------------------------------------------------------------------
# Resource group
# -----------------------------------------------------------------------------
resource "azurerm_resource_group" "main" {
  count    = var.create_resource_group ? 1 : 0
  name     = local.rg_name
  location = var.location
  tags     = local.common_tags
}

data "azurerm_resource_group" "main" {
  count = var.create_resource_group ? 0 : 1
  name  = local.rg_name
}

locals {
  rg_location = var.create_resource_group ? azurerm_resource_group.main[0].location : data.azurerm_resource_group.main[0].location
  rg_id       = var.create_resource_group ? azurerm_resource_group.main[0].id : data.azurerm_resource_group.main[0].id
}

# -----------------------------------------------------------------------------
# Log Analytics workspace (Container Insights) — parallels CloudWatch
# -----------------------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "main" {
  count               = (var.enable_container_insights && var.log_analytics_workspace_id == "") ? 1 : 0
  name                = local.law_name
  location            = local.rg_location
  resource_group_name = local.rg_name
  sku                 = "PerGB2018"
  retention_in_days   = var.log_analytics_retention_days
  tags                = local.common_tags

  depends_on = [azurerm_resource_group.main]
}

locals {
  effective_log_analytics_workspace_id = var.enable_container_insights ? (
    var.log_analytics_workspace_id != "" ? var.log_analytics_workspace_id : azurerm_log_analytics_workspace.main[0].id
  ) : ""
}

# -----------------------------------------------------------------------------
# Application Gateway (BYO, driven by AGIC) — parallels ALB
# -----------------------------------------------------------------------------
module "app_gateway" {
  source = "./modules/app_gateway"
  count  = var.enable_application_gateway ? 1 : 0

  name                = local.app_gateway_name
  location            = local.rg_location
  resource_group_name = local.rg_name
  subnet_id           = local.resolved_gateway_subnet_id
  public_ip_name      = local.agw_pip_name

  sku          = var.app_gateway_sku
  min_capacity = var.app_gateway_min_capacity
  max_capacity = var.app_gateway_max_capacity
  zones        = var.app_gateway_zones
  enable_waf   = var.app_gateway_enable_waf
  waf_mode     = var.app_gateway_waf_mode

  rewrite_rule_set_name = var.app_gateway_rewrite_rule_set_name
  hsts_header_value     = var.app_gateway_hsts_header_value

  enable_backend_https           = var.app_gateway_enable_backend_https
  backend_trusted_root_cert_name = var.app_gateway_backend_trusted_root_cert_name
  backend_cert_common_name       = var.app_gateway_backend_cert_common_name

  tags = local.common_tags

  depends_on = [azurerm_resource_group.main]
}

# -----------------------------------------------------------------------------
# AKS cluster — parallels EKS
# -----------------------------------------------------------------------------
module "aks" {
  source = "./modules/aks"

  cluster_name        = local.aks_cluster_name
  location            = local.rg_location
  resource_group_name = local.rg_name
  dns_prefix          = local.dns_prefix

  kubernetes_version        = var.kubernetes_version
  sku_tier                  = var.sku_tier
  automatic_channel_upgrade = var.automatic_channel_upgrade
  private_cluster_enabled   = var.private_cluster_enabled
  local_account_disabled    = var.local_account_disabled

  api_server_authorized_ip_ranges = var.api_server_authorized_ip_ranges

  node_subnet_id = local.resolved_aks_subnet_id
  pod_subnet_id  = local.resolved_pods_subnet_id
  network_policy = var.network_policy
  service_cidr   = var.service_cidr
  dns_service_ip = var.dns_service_ip

  node_pool_vm_size             = var.node_pool_vm_size
  node_pool_node_count          = var.node_pool_node_count
  node_pool_enable_auto_scaling = var.node_pool_enable_auto_scaling
  node_pool_min_count           = var.node_pool_min_count
  node_pool_max_count           = var.node_pool_max_count
  node_pool_os_disk_size_gb     = var.node_pool_os_disk_size_gb
  node_pool_zones               = var.node_pool_zones
  node_pool_labels              = var.node_pool_labels

  enable_workload_identity          = var.enable_workload_identity
  enable_container_insights         = var.enable_container_insights
  log_analytics_workspace_id        = local.effective_log_analytics_workspace_id
  enable_key_vault_secrets_provider = var.enable_key_vault_secrets_provider
  enable_azure_policy               = var.enable_azure_policy

  enable_application_gateway = var.enable_application_gateway
  application_gateway_id     = var.enable_application_gateway ? module.app_gateway[0].id : ""

  tags = local.common_tags

  depends_on = [azurerm_resource_group.main]
}

# -----------------------------------------------------------------------------
# Azure Files (Storage Account + File Share) — parallels EFS
# -----------------------------------------------------------------------------
module "file_share" {
  source = "./modules/file_share"
  count  = var.enable_file_share ? 1 : 0

  storage_account_name = local.storage_account_name
  share_name           = local.file_share_name
  location             = local.rg_location
  resource_group_name  = local.rg_name

  protocol           = var.file_share_protocol
  quota_gb           = var.file_share_quota_gb
  replication        = var.file_share_replication
  allowed_subnet_ids = var.file_share_allowed_subnet_ids

  tags = local.common_tags

  depends_on = [azurerm_resource_group.main]
}

# -----------------------------------------------------------------------------
# RBAC — AGIC add-on identity needs to manage the Application Gateway
# (parallels the IAM policy attached to the AWS Load Balancer Controller).
# -----------------------------------------------------------------------------
resource "azurerm_role_assignment" "agic_appgw_contributor" {
  count                = (var.enable_application_gateway && var.enable_workload_identity) ? 1 : 0
  scope                = module.app_gateway[0].id
  role_definition_name = "Contributor"
  principal_id         = module.aks.agic_identity_object_id
}

resource "azurerm_role_assignment" "agic_rg_reader" {
  count                = (var.enable_application_gateway && var.enable_workload_identity) ? 1 : 0
  scope                = local.rg_id
  role_definition_name = "Reader"
  principal_id         = module.aks.agic_identity_object_id
}

resource "azurerm_role_assignment" "agic_subnet_network_contributor" {
  count                = var.enable_application_gateway ? 1 : 0
  scope                = local.resolved_gateway_subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = module.aks.agic_identity_object_id
}

# AKS control-plane identity needs Network Contributor on the BYO subnets it
# manages (load balancers, private endpoints, pod IPs).
resource "azurerm_role_assignment" "aks_aks_subnet_network_contributor" {
  scope                = local.resolved_aks_subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = module.aks.cluster_identity_principal_id
}

resource "azurerm_role_assignment" "aks_pods_subnet_network_contributor" {
  scope                = local.resolved_pods_subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = module.aks.cluster_identity_principal_id
}

# kubelet identity -> AcrPull (parallels AmazonEC2ContainerRegistryReadOnly).
resource "azurerm_role_assignment" "kubelet_acr_pull" {
  count                = (var.enable_acr_pull && var.acr_id != "") ? 1 : 0
  scope                = var.acr_id
  role_definition_name = "AcrPull"
  principal_id         = module.aks.kubelet_identity_object_id
}

# -----------------------------------------------------------------------------
# Optional sample Workload Identity (UAMI + federated credential)
# Demonstrates the IRSA replacement: a User-Assigned Managed Identity federated
# to a Kubernetes ServiceAccount via the AKS OIDC issuer.
# -----------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "sample" {
  count               = (var.create_sample_workload_identity && var.enable_workload_identity) ? 1 : 0
  name                = "${local.name_prefix}-wi-sample"
  location            = local.rg_location
  resource_group_name = local.rg_name
  tags                = local.common_tags

  depends_on = [azurerm_resource_group.main]
}

resource "azurerm_federated_identity_credential" "sample" {
  count               = (var.create_sample_workload_identity && var.enable_workload_identity) ? 1 : 0
  name                = "${local.name_prefix}-wi-sample-fic"
  resource_group_name = local.rg_name
  parent_id           = azurerm_user_assigned_identity.sample[0].id
  audience            = ["api://AzureADTokenExchange"]
  issuer              = module.aks.oidc_issuer_url
  subject             = "system:serviceaccount:${var.sample_workload_identity_namespace}:${var.sample_workload_identity_service_account}"
}
