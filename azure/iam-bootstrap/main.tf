# =============================================================================
# IAM Bootstrap Module - Main (Azure)
# =============================================================================
# Standalone module to create GitHub Actions OIDC authentication
# infrastructure on Azure. This module MUST be deployed BEFORE any other
# infrastructure that uses OIDC.
#
# IMPORTANT: This module is SUBSCRIPTION-SPECIFIC, not environment-specific.
# A single App Registration / Service Principal is created per subscription
# based on the account_type. Branch restrictions are enforced via:
#   1. GitHub Environment protection rules (deployment branches)
#   2. The set of Federated Identity Credentials created here
#
# Bootstrap Process:
# 1. Run this module manually with az CLI credentials (one-time setup), OR
#    run it through the ot_iam_bootstrap.yml workflow with a bootstrap SP.
# 2. All subsequent infrastructure deployments use OIDC authentication.
# =============================================================================

# =============================================================================
# Data Sources
# =============================================================================

data "azurerm_client_config" "current" {}

data "azurerm_subscription" "current" {}

locals {
  # GitHub OIDC issuer
  github_oidc_issuer    = "https://token.actions.githubusercontent.com"
  github_oidc_audiences = ["api://AzureADTokenExchange"]

  # Subscription scope (used by most role assignments)
  subscription_id    = coalesce(var.subscription_id, data.azurerm_subscription.current.subscription_id)
  subscription_scope = "/subscriptions/${local.subscription_id}"
  tenant_id          = data.azurerm_client_config.current.tenant_id

  # =============================================================================
  # Environment Mapping by Account Type
  # =============================================================================
  # Mirrors aws/iam-bootstrap/main.tf. Branch restrictions are enforced via
  # GitHub Environment protection rules, not via the FIC subject.

  environment_patterns = {
    production  = ["azprod01"]
    staging     = ["azuat01", "azdemo01", "azdemo02"]
    engineering = ["azdev01", "aztest01"]
    sandbox     = ["azdevops01", "azdevops02", "azdevops03"]
  }

  base_environments    = local.environment_patterns[var.account_type]
  allowed_environments = distinct(concat(local.base_environments, var.extra_environments))

  # =============================================================================
  # Federated Identity Credential subjects
  # =============================================================================
  # Azure FIC subjects must be EXACT match. Build the full cartesian product
  # of (repo x environment), (repo x build-only branch) and explicit release
  # tags, then create one FIC per entry.

  env_subjects = flatten([
    for repo in var.github_repos : [
      for env in local.allowed_environments : {
        name    = "env-${replace(repo, "/[^A-Za-z0-9-]/", "-")}-${env}"
        subject = "repo:${var.github_org}/${repo}:environment:${env}"
      }
    ]
  ])

  branch_subjects = flatten([
    for repo in var.build_only_repos : [
      for branch in var.build_only_branches : {
        name    = "branch-${replace(repo, "/[^A-Za-z0-9-]/", "-")}-${replace(branch, "/[^A-Za-z0-9-]/", "-")}"
        subject = "repo:${var.github_org}/${repo}:ref:refs/heads/${branch}"
      }
    ]
  ])

  tag_subjects = flatten([
    for repo in var.github_repos : [
      for tag_ref in var.release_tags : {
        name    = "tag-${replace(repo, "/[^A-Za-z0-9-]/", "-")}-${replace(tag_ref, "/[^A-Za-z0-9-]/", "-")}"
        subject = "repo:${var.github_org}/${repo}:ref:${tag_ref}"
      }
    ]
  ])

  all_federated_subjects = {
    for entry in concat(local.env_subjects, local.branch_subjects, local.tag_subjects) :
    entry.name => entry.subject
  }

  # Common tags applied to Azure resources (note: Entra ID objects do not
  # accept arbitrary tags the way Azure resources do).
  common_tags = merge(var.tags, {
    Module         = "iam-bootstrap"
    ManagedBy      = "OpenTofu"
    Purpose        = "GitHub Actions OIDC Authentication"
    SubscriptionId = local.subscription_id
    AccountType    = var.account_type
    GitHubOrg      = var.github_org
  })
}

# =============================================================================
# Entra ID Application + Service Principal
# =============================================================================
# Equivalent of the AWS IAM Role. The App Registration holds the identity
# and the federated credentials; the Service Principal is what receives
# RBAC role assignments.

resource "azuread_application" "github_actions" {
  display_name     = var.sp_display_name
  description      = var.sp_description
  sign_in_audience = "AzureADMyOrg"

  # Entra ID App Registration "tags" are free-form strings, not key/value
  # pairs. Encode our metadata so it shows up in the portal.
  tags = [
    for k, v in local.common_tags : "${k}:${v}"
  ]

  lifecycle {
    # Azure enforces a HARD limit of 20 Federated Identity Credentials per
    # application. Because FIC subjects are exact-match, the total grows as
    # (repos x environments) + (build_only_repos x build_only_branches) +
    # (repos x release_tags). Fail fast with a clear message rather than
    # surfacing an opaque Microsoft Graph error mid-apply.
    precondition {
      condition     = length(local.all_federated_subjects) <= 20
      error_message = "This configuration produces ${length(local.all_federated_subjects)} Federated Identity Credentials, exceeding Azure's hard limit of 20 per App Registration. Reduce the number of repos/environments/branches/tags, or split across multiple App Registrations."
    }
  }
}

resource "azuread_service_principal" "github_actions" {
  client_id                    = azuread_application.github_actions.client_id
  app_role_assignment_required = false
  description                  = var.sp_description

  tags = [
    for k, v in local.common_tags : "${k}:${v}"
  ]
}

# =============================================================================
# Federated Identity Credentials (one per environment / branch / tag subject)
# =============================================================================
# Equivalent of the AWS IAM trust policy "StringLike" conditions on the
# GitHub OIDC sub claim. Each FIC authorizes a single exact subject.

resource "azuread_application_federated_identity_credential" "github" {
  for_each = local.all_federated_subjects

  application_id = azuread_application.github_actions.id
  display_name   = each.key
  description    = "GitHub Actions OIDC for ${each.value}"
  audiences      = local.github_oidc_audiences
  issuer         = local.github_oidc_issuer
  subject        = each.value
}

# =============================================================================
# RBAC Role Assignments
# =============================================================================
# In Azure, "permissions" are granted by assigning built-in (or custom) role
# definitions to a principal at a scope. The AWS module's per-service
# enable_* toggles each map to one or more built-in Azure roles below.

# -----------------------------------------------------------------------------
# Simplified Owner Mode (Contributor + User Access Administrator)
# -----------------------------------------------------------------------------
# When use_simplified_owner_mode = true, the SP is granted broad rights and
# all granular toggles below are ignored.

resource "azurerm_role_assignment" "simplified_contributor" {
  count = var.use_simplified_owner_mode ? 1 : 0

  scope                            = local.subscription_scope
  role_definition_name             = "Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Simplified bootstrap mode — broad Contributor rights at subscription scope."
}

resource "azurerm_role_assignment" "simplified_uaa" {
  count = var.use_simplified_owner_mode ? 1 : 0

  scope                            = local.subscription_scope
  role_definition_name             = "User Access Administrator"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Simplified bootstrap mode — required for AKS Workload Identity federation and role assignment management."
}

# -----------------------------------------------------------------------------
# Terraform / OpenTofu state backend (Storage Account)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "tf_state_blob_contributor" {
  for_each = (
    var.use_simplified_owner_mode || !var.enable_terraform_state_access
    ? toset([])
    : toset(var.terraform_state_storage_account_ids)
  )

  scope                            = each.value
  role_definition_name             = "Storage Blob Data Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Read/write OpenTofu remote state blobs."
}

# -----------------------------------------------------------------------------
# AKS (parallels EKS access in AWS)
# -----------------------------------------------------------------------------

locals {
  aks_roles = (var.use_simplified_owner_mode || !var.enable_aks_access) ? [] : [
    "Azure Kubernetes Service Contributor Role",   # cluster management
    "Azure Kubernetes Service RBAC Cluster Admin", # in-cluster admin via AAD (Azure RBAC clusters)
    "Azure Kubernetes Service Cluster Admin Role", # listClusterAdminCredential — admin kubeconfig on local-accounts clusters
  ]
}

resource "azurerm_role_assignment" "aks" {
  for_each = toset(local.aks_roles)

  scope                            = local.subscription_scope
  role_definition_name             = each.value
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# App Configuration (parallels SSM Parameter Store in AWS)
# -----------------------------------------------------------------------------

locals {
  appconfig_scopes = (
    var.use_simplified_owner_mode || !var.enable_appconfig_access
    ? []
    : (length(var.appconfig_scope_ids) > 0 ? var.appconfig_scope_ids : [local.subscription_scope])
  )
}

resource "azurerm_role_assignment" "appconfig_data_owner" {
  for_each = toset(local.appconfig_scopes)

  scope                            = each.value
  role_definition_name             = "App Configuration Data Owner"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Read/write App Configuration keys (SSM Parameter Store equivalent)."
}

# -----------------------------------------------------------------------------
# Container Registry (parallels ECR)
# -----------------------------------------------------------------------------

locals {
  acr_roles = (var.use_simplified_owner_mode || !var.enable_acr_access) ? [] : [
    "AcrPush",
    "AcrPull",
  ]
}

resource "azurerm_role_assignment" "acr" {
  for_each = toset(local.acr_roles)

  scope                            = local.subscription_scope
  role_definition_name             = each.value
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# Storage (artifacts/backups — parallels S3 access)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "storage_data_contributor" {
  for_each = (
    var.use_simplified_owner_mode || !var.enable_storage_access
    ? toset([])
    : toset(var.storage_account_ids)
  )

  scope                            = each.value
  role_definition_name             = "Storage Blob Data Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# Control-plane permissions to create/delete storage accounts themselves
# (matches the AWS s3_access scope which covers CreateBucket/DeleteBucket).
resource "azurerm_role_assignment" "storage_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_storage_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Storage Account Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Manage Storage Account lifecycle (create/delete/configure)."
}

# -----------------------------------------------------------------------------
# RBAC management (parallels IAM access in AWS — required for AKS Workload
# Identity, the IRSA equivalent, and for assigning roles to managed identities)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "user_access_admin" {
  count = (var.use_simplified_owner_mode || !var.enable_rbac_management) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "User Access Administrator"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Create role assignments and federated credentials for Managed Identities (AKS Workload Identity)."
}

# Managed Identity Operator is needed to assign user-assigned managed
# identities to AKS, App Service, etc.
resource "azurerm_role_assignment" "managed_identity_operator" {
  count = (var.use_simplified_owner_mode || !var.enable_rbac_management) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Managed Identity Operator"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# Network (parallels VPC + network_access in AWS — VNet, NSG, Route Tables,
# NAT Gateway, Application Gateway, VWAN, Private DNS, etc.)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "network_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_network_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Network Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# PostgreSQL Flexible Server (parallels RDS/Aurora)
# -----------------------------------------------------------------------------
# No built-in fine-grained PG role exists; "Contributor" scoped to the RG is
# the usual pattern. For least-privilege, assign at RG scope instead via
# additional_role_assignments. Here we grant a focused control-plane role.

resource "azurerm_role_assignment" "postgres_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_postgres_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Manage Azure Database for PostgreSQL Flexible Server. Consider scoping to RG."
}

# -----------------------------------------------------------------------------
# Azure Files / NetApp (parallels EFS)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "files_smb_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_files_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Storage File Data SMB Share Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# Key Vault (parallels Secrets Manager + KMS + ACM)
# -----------------------------------------------------------------------------

locals {
  keyvault_scopes = (
    var.use_simplified_owner_mode || !var.enable_keyvault_access
    ? []
    : (length(var.keyvault_ids) > 0 ? var.keyvault_ids : [local.subscription_scope])
  )

  keyvault_roles = [
    "Key Vault Secrets Officer",
    "Key Vault Certificates Officer",
    "Key Vault Crypto Officer",
  ]
}

resource "azurerm_role_assignment" "keyvault" {
  for_each = {
    for pair in flatten([
      for scope in local.keyvault_scopes : [
        for role in local.keyvault_roles : {
          key   = "${scope}|${role}"
          scope = scope
          role  = role
        }
      ]
    ]) : pair.key => pair
  }

  scope                            = each.value.scope
  role_definition_name             = each.value.role
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# Azure Monitor / Log Analytics / Application Insights
# (parallels CloudWatch Logs + CloudWatch Alarms)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "monitor_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_monitor_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Monitoring Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "log_analytics_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_monitor_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Log Analytics Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# DNS / Private DNS Zone (parallels Route 53)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "dns_zone_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_dns_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "DNS Zone Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "private_dns_zone_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_dns_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Private DNS Zone Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# Application Gateway (parallels ALB)
# -----------------------------------------------------------------------------
# App Gateway management is covered by Network Contributor, but if
# enable_network_access is false this provides a separate path.

resource "azurerm_role_assignment" "appgw_contributor" {
  count = (
    var.use_simplified_owner_mode || !var.enable_appgw_access || var.enable_network_access
  ) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Network Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Application Gateway / Front Door management (ALB equivalent)."
}

# -----------------------------------------------------------------------------
# Service Bus / Event Grid (parallels SQS + EventBridge + SNS)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "servicebus_data_owner" {
  count = (var.use_simplified_owner_mode || !var.enable_servicebus_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Azure Service Bus Data Owner"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "eventgrid_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_servicebus_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "EventGrid Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
}

# -----------------------------------------------------------------------------
# Functions (parallels Lambda)
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "functions_contributor" {
  count = (var.use_simplified_owner_mode || !var.enable_functions_access) ? 0 : 1

  scope                            = local.subscription_scope
  role_definition_name             = "Website Contributor"
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = "Manage Azure Functions / App Service (Lambda equivalent)."
}

# -----------------------------------------------------------------------------
# Caller-supplied additional role assignments
# -----------------------------------------------------------------------------

resource "azurerm_role_assignment" "additional" {
  for_each = var.additional_role_assignments

  scope                            = each.value.scope
  role_definition_name             = each.value.role_definition_name
  principal_id                     = azuread_service_principal.github_actions.object_id
  skip_service_principal_aad_check = true
  description                      = each.value.description
}
