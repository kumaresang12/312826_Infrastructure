# =============================================================================
# IAM Bootstrap Module - Outputs (Azure)
# =============================================================================
# Outputs for configuring GitHub Actions and downstream infrastructure.
# These values are used to set up GitHub repository / environment variables.
# =============================================================================

# =============================================================================
# Service Principal Information
# =============================================================================

output "client_id" {
  description = "Application (client) ID of the Entra ID App Registration. Use this as AZURE_CLIENT_ID in GitHub Actions (azure/login@v2)."
  value       = azuread_application.github_actions.client_id
}

output "service_principal_object_id" {
  description = "Object ID of the Service Principal (the principal that role assignments target)."
  value       = azuread_service_principal.github_actions.object_id
}

output "application_object_id" {
  description = "Object ID of the App Registration."
  value       = azuread_application.github_actions.object_id
}

output "sp_display_name" {
  description = "Display name of the Entra ID Application / Service Principal."
  value       = azuread_application.github_actions.display_name
}

# =============================================================================
# Azure Tenant / Subscription Information (for derivation)
# =============================================================================

output "tenant_id" {
  description = "Azure AD Tenant ID. Use this as AZURE_TENANT_ID in GitHub Actions."
  value       = local.tenant_id
}

output "subscription_id" {
  description = "Azure Subscription ID. Use this as AZURE_SUBSCRIPTION_ID in GitHub Actions."
  value       = local.subscription_id
}

# =============================================================================
# OIDC Configuration
# =============================================================================

output "oidc_issuer" {
  description = "GitHub Actions OIDC issuer URL configured on every Federated Identity Credential."
  value       = local.github_oidc_issuer
}

output "oidc_audiences" {
  description = "Audience values accepted by the Federated Identity Credentials."
  value       = local.github_oidc_audiences
}

output "federated_credential_subjects" {
  description = "Map of FIC name to subject — the full set of GitHub OIDC subjects authorized to obtain a token for this Service Principal."
  value       = local.all_federated_subjects
}

# =============================================================================
# GitHub Actions Configuration Block
# =============================================================================

output "github_actions_config" {
  description = "Complete configuration for GitHub Actions — copy these values to your repository / environment variables."
  value = {
    azure_client_id       = azuread_application.github_actions.client_id
    azure_tenant_id       = local.tenant_id
    azure_subscription_id = local.subscription_id

    account_type         = var.account_type
    github_org           = var.github_org
    github_repos         = var.github_repos
    allowed_environments = local.allowed_environments
  }
}

# =============================================================================
# Enabled Policies Summary
# =============================================================================

output "enabled_policies" {
  description = "Summary of which permission groups are enabled (mirrors the AWS module output)."
  value = {
    simplified_owner_mode  = var.use_simplified_owner_mode
    terraform_state_access = var.enable_terraform_state_access
    aks_access             = var.enable_aks_access
    appconfig_access       = var.enable_appconfig_access
    acr_access             = var.enable_acr_access
    storage_access         = var.enable_storage_access
    rbac_management        = var.enable_rbac_management
    network_access         = var.enable_network_access
    postgres_access        = var.enable_postgres_access
    files_access           = var.enable_files_access
    keyvault_access        = var.enable_keyvault_access
    monitor_access         = var.enable_monitor_access
    dns_access             = var.enable_dns_access
    appgw_access           = var.enable_appgw_access
    servicebus_access      = var.enable_servicebus_access
    functions_access       = var.enable_functions_access
  }
}

# =============================================================================
# Next Steps Output
# =============================================================================

output "next_steps" {
  description = "Instructions for completing the setup."
  value       = <<-EOT

    ============================================================================
    Azure IAM Bootstrap Complete!
    ============================================================================

    Account Type:        ${var.account_type}
    Service Principal:   ${azuread_application.github_actions.display_name}
    Client ID:           ${azuread_application.github_actions.client_id}
    Tenant ID:           ${local.tenant_id}
    Subscription ID:     ${local.subscription_id}

    Allowed Environments: ${join(", ", local.allowed_environments)}
    Allowed Repos:        ${join(", ", var.github_repos)}

    NEXT STEPS:

    1. Configure GitHub Environment branch restrictions:

       Settings → Environments → [env] → Deployment branches

       Recommended branch patterns per account type:
       - production:  main, hotfix/*
       - staging:     main, release/*, hotfix/*
       - engineering: main, release/*, dev, feat/*, bugfix/*
       - sandbox:     All branches

    2. Configure GitHub Repository / Environment Variables:

       For EACH environment, set:

         AZURE_CLIENT_ID       = ${azuread_application.github_actions.client_id}
         AZURE_TENANT_ID       = ${local.tenant_id}
         AZURE_SUBSCRIPTION_ID = ${local.subscription_id}

    3. In your workflows, authenticate with:

         - uses: azure/login@v2
           with:
             client-id:       $${{ vars.AZURE_CLIENT_ID }}
             tenant-id:       $${{ vars.AZURE_TENANT_ID }}
             subscription-id: $${{ vars.AZURE_SUBSCRIPTION_ID }}

    4. You can now run infrastructure deployments using OIDC authentication!

    ============================================================================
  EOT
}
