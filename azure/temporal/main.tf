# =============================================================================
# Temporal Module - Providers & Cluster Access (Azure)
# =============================================================================
# Azure equivalent of the AWS aws/temporal/main.tf provider wiring. Configures:
#   - azurerm    : Key Vault handover reads/writes + AKS cluster data source
#   - kubernetes / helm / kubectl : connect to the AKS data plane
#   - keycloak   : create the Temporal OIDC client against the external Keycloak URL
#
# AKS data-plane authentication (decision: kube_admin_config by default):
#   The azure/foundation AKS cluster runs with local accounts ENABLED and no
#   AAD-integrated RBAC block, so the admin client certificate from
#   kube_admin_config authenticates directly. Set aks_use_admin_config = false
#   to switch to kubelogin (azurecli login), required once local accounts are
#   disabled on the cluster. This mirrors azure/keycloak.
# =============================================================================

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
  }

  subscription_id     = var.subscription_id != "" ? var.subscription_id : null
  storage_use_azuread = true
}

# -----------------------------------------------------------------------------
# AKS cluster (coordinates resolved from the handover Key Vault in kv-inputs.tf)
# -----------------------------------------------------------------------------
data "azurerm_kubernetes_cluster" "aks" {
  name                = local.aks_cluster_name
  resource_group_name = local.aks_resource_group
}

locals {
  # kube_admin_config is only populated on AAD-enabled clusters (the local-admin
  # client-cert that bypasses AAD). On a non-AAD / local-accounts cluster it is an
  # empty list and kube_config itself carries the admin client certificate.
  # Prefer the admin config when requested and present; otherwise fall back to
  # kube_config (cert-based on non-AAD clusters, exec/kubelogin on AAD clusters).
  _admin_config = data.azurerm_kubernetes_cluster.aks.kube_admin_config
  _kube = (var.aks_use_admin_config && length(local._admin_config) > 0) ? local._admin_config[0] : data.azurerm_kubernetes_cluster.aks.kube_config[0]

  # Use certificate auth whenever the selected config carries a client cert (admin
  # config always does; kube_config does on non-AAD clusters). Otherwise fall back
  # to the kubelogin exec plugin (AAD auth path).
  kube_cert_auth = var.aks_use_admin_config && local._kube.client_certificate != ""

  kube_host        = local._kube.host
  kube_ca          = base64decode(local._kube.cluster_ca_certificate)
  kube_client_cert = local.kube_cert_auth ? base64decode(local._kube.client_certificate) : null
  kube_client_key  = local.kube_cert_auth ? base64decode(local._kube.client_key) : null

  # AAD server application ID for AKS (constant) — used by kubelogin get-token.
  aks_aad_server_id = "6dae42f8-4368-4678-94ff-3960e28e3630"
}

# -----------------------------------------------------------------------------
# Kubernetes / Helm / kubectl providers → AKS data plane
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

provider "helm" {
  kubernetes {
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

# -----------------------------------------------------------------------------
# Keycloak provider — creates the Temporal OIDC client (unchanged from AWS)
# Credentials/URL come from the handover Key Vault (published by azure/keycloak);
# the admin password is passed via variable from workflow secrets.
# -----------------------------------------------------------------------------
provider "keycloak" {
  client_id = "admin-cli"
  username  = local.keycloak_admin_user
  password  = local.keycloak_admin_password
  url       = local.keycloak_external_url
}
