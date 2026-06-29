# =============================================================================
# Foundation / AKS submodule - Main
# =============================================================================
# Parallels aws/foundation/modules/eks. Provisions the AKS cluster with the
# default node pool, OIDC issuer + Workload Identity, and the native managed
# add-ons (Container Insights, Key Vault Secrets Provider, Azure Policy, AGIC).
#
# Azure differences vs EKS:
#   - The cluster identity is a SystemAssigned managed identity (no IAM role).
#   - "IRSA" = oidc_issuer_enabled + workload_identity_enabled; downstream
#     services federate User-Assigned Managed Identities to K8s ServiceAccounts.
#   - kubelet_identity (exported) replaces the EKS node IAM role.
# =============================================================================

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.0.0"
    }
  }
}

resource "azurerm_kubernetes_cluster" "main" {
  name                = var.cluster_name
  location            = var.location
  resource_group_name = var.resource_group_name
  dns_prefix          = var.dns_prefix

  kubernetes_version        = var.kubernetes_version != "" ? var.kubernetes_version : null
  sku_tier                  = var.sku_tier
  automatic_upgrade_channel = var.automatic_channel_upgrade
  node_resource_group       = "${var.cluster_name}-nodes-rg"

  # Workload Identity (parallels the EKS OIDC provider used by IRSA).
  oidc_issuer_enabled       = var.enable_workload_identity
  workload_identity_enabled = var.enable_workload_identity

  local_account_disabled = var.local_account_disabled

  private_cluster_enabled = var.private_cluster_enabled

  # Public API allow-list (parallels EKS public_access_cidrs). Only valid when
  # the cluster is public.
  dynamic "api_server_access_profile" {
    for_each = (!var.private_cluster_enabled && length(var.api_server_authorized_ip_ranges) > 0) ? [1] : []
    content {
      authorized_ip_ranges = var.api_server_authorized_ip_ranges
    }
  }

  default_node_pool {
    name                 = "system"
    vm_size              = var.node_pool_vm_size
    vnet_subnet_id       = var.node_subnet_id
    pod_subnet_id        = var.pod_subnet_id
    os_disk_size_gb      = var.node_pool_os_disk_size_gb
    zones                = var.node_pool_zones
    orchestrator_version = var.kubernetes_version != "" ? var.kubernetes_version : null
    node_labels          = var.node_pool_labels
    auto_scaling_enabled = var.node_pool_enable_auto_scaling
    node_count           = var.node_pool_enable_auto_scaling ? null : var.node_pool_node_count
    min_count            = var.node_pool_enable_auto_scaling ? var.node_pool_min_count : null
    max_count            = var.node_pool_enable_auto_scaling ? var.node_pool_max_count : null

    upgrade_settings {
      max_surge = "33%"
    }

    tags = var.tags
  }

  identity {
    type = "SystemAssigned"
  }

  network_profile {
    network_plugin    = "azure"
    network_policy    = var.network_policy != "" ? var.network_policy : null
    service_cidr      = var.service_cidr
    dns_service_ip    = var.dns_service_ip
    load_balancer_sku = "standard"
    outbound_type     = "userAssignedNATGateway" # egress via the NAT Gateway created in azure/network
  }

  # Container Insights (parallels EKS CloudWatch Observability add-on).
  dynamic "oms_agent" {
    for_each = (var.enable_container_insights && var.log_analytics_workspace_id != "") ? [1] : []
    content {
      log_analytics_workspace_id = var.log_analytics_workspace_id
    }
  }

  # Key Vault Secrets Provider CSI add-on.
  dynamic "key_vault_secrets_provider" {
    for_each = var.enable_key_vault_secrets_provider ? [1] : []
    content {
      secret_rotation_enabled = true
    }
  }

  azure_policy_enabled = var.enable_azure_policy

  # AGIC add-on bound to the BYO Application Gateway (parallels the AWS Load
  # Balancer Controller managing the ALB).
  dynamic "ingress_application_gateway" {
    for_each = (var.enable_application_gateway && var.application_gateway_id != "") ? [1] : []
    content {
      gateway_id = var.application_gateway_id
    }
  }

  tags = var.tags

  lifecycle {
    ignore_changes = [
      # AKS bumps the patch version automatically when the upgrade channel is set.
      kubernetes_version,
    ]
  }
}
