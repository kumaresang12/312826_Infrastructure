# =============================================================================
# OPA Module - Providers & Cluster Access (Azure)
# =============================================================================
# Azure equivalent of aws/opa/main.tf provider wiring. Configures azurerm (Key
# Vault handover, AKS data source, Storage Account for the policy bundle) and
# the kubernetes/kubectl providers against the AKS data plane. AKS auth mirrors
# azure/keycloak + azure/temporal + azure/milvus (kube_admin_config by default).
# =============================================================================

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
  }

  subscription_id = var.subscription_id != "" ? var.subscription_id : null

  # Use the account access key (fetched via the management plane) for Storage
  # data-plane operations (container + bundle blob). The CI service principal
  # holds subscription Contributor but not necessarily a Storage Blob Data role,
  # so AAD-based data-plane access would 403.
  storage_use_azuread = false
}

# -----------------------------------------------------------------------------
# AKS cluster (coordinates resolved from the handover Key Vault in kv-inputs.tf)
# -----------------------------------------------------------------------------
data "azurerm_kubernetes_cluster" "aks" {
  name                = local.aks_cluster_name
  resource_group_name = local.aks_resource_group
}

locals {
  _admin_config = data.azurerm_kubernetes_cluster.aks.kube_admin_config
  _kube = (var.aks_use_admin_config && length(local._admin_config) > 0) ? local._admin_config[0] : data.azurerm_kubernetes_cluster.aks.kube_config[0]

  kube_cert_auth = var.aks_use_admin_config && local._kube.client_certificate != ""

  kube_host        = local._kube.host
  kube_ca          = base64decode(local._kube.cluster_ca_certificate)
  kube_client_cert = local.kube_cert_auth ? base64decode(local._kube.client_certificate) : null
  kube_client_key  = local.kube_cert_auth ? base64decode(local._kube.client_key) : null

  # AAD server application ID for AKS (constant) — used by kubelogin get-token.
  aks_aad_server_id = "6dae42f8-4368-4678-94ff-3960e28e3630"
}

# -----------------------------------------------------------------------------
# Kubernetes / kubectl providers → AKS data plane
# -----------------------------------------------------------------------------
provider "kubernetes" {
  host                   = local.kube_host
  cluster_ca_certificate = local.kube_ca
  client_certificate     = local.kube_client_cert
  client_key             = local.kube_client_key

  dynamic "exec" {
    for_each = local.kube_cert_auth ? [] : [1]
    content {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "kubelogin"
      args        = ["get-token", "--login", "azurecli", "--server-id", local.aks_aad_server_id]
    }
  }
}

provider "kubectl" {
  host                   = local.kube_host
  cluster_ca_certificate = local.kube_ca
  client_certificate     = local.kube_client_cert
  client_key             = local.kube_client_key
  load_config_file       = false

  dynamic "exec" {
    for_each = local.kube_cert_auth ? [] : [1]
    content {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "kubelogin"
      args        = ["get-token", "--login", "azurecli", "--server-id", local.aks_aad_server_id]
    }
  }
}
