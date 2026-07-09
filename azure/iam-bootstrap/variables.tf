# =============================================================================
# IAM Bootstrap Module - Variables (Azure)
# =============================================================================
# Configuration variables for GitHub Actions OIDC authentication on Azure.
# This module is SUBSCRIPTION-SPECIFIC and environment-independent.
#
# Account-type to environment mapping (mirrors the AWS module):
#
#   Account Type    | Branches Allowed             | Environments
#   ----------------|------------------------------|---------------------------
#   production      | main only                    | prod01
#   staging         | main, release/*              | uat, demo, performance
#   engineering     | main, release/*, dev         | dev01, test
#   sandbox         | all branches                 | devops*
#
# NOTE on Azure Federated Identity Credentials:
# Azure FIC subjects are EXACT match (no wildcards like AWS IAM's StringLike).
# Therefore, environment lists and repo lists must be explicit. One FIC is
# created per (repo, environment) pair, and per (repo, build_only_branch) pair.
# =============================================================================

# =============================================================================
# Account Configuration
# =============================================================================

variable "account_type" {
  description = <<-EOT
    Type of Azure subscription, determines branch and environment restrictions.

    Values:
    - production:  Branch 'main' only, deploys to prod01
    - staging:     Branches 'main' and 'release/*', deploys to uat/demo/performance
    - engineering: Branches 'main', 'release/*', and 'dev', deploys to dev01/test
    - sandbox:     All branches allowed, deploys to devops* environments
  EOT
  type        = string

  validation {
    condition     = contains(["production", "staging", "engineering", "sandbox"], var.account_type)
    error_message = "Account type must be one of: production, staging, engineering, sandbox."
  }
}

variable "subscription_id" {
  description = "Azure Subscription ID where role assignments will be scoped (defaults to provider subscription if empty)."
  type        = string
  default     = ""
}

# =============================================================================
# Identity (App Registration / Service Principal) Configuration
# =============================================================================

variable "sp_display_name" {
  description = "Display name for the Entra ID Application / Service Principal used by GitHub Actions. Equivalent to the AWS role_name."
  type        = string
  default     = "github-actions-deploy"
}

variable "sp_description" {
  description = "Description for the App Registration."
  type        = string
  default     = "GitHub Actions OIDC identity for infrastructure deployments."
}

# =============================================================================
# GitHub Repository Configuration
# =============================================================================

variable "github_org" {
  description = "GitHub organization name (e.g., 'my-org')."
  type        = string

  validation {
    condition     = length(var.github_org) > 0
    error_message = "GitHub organization name is required."
  }
}

variable "github_repos" {
  description = <<-EOT
    Explicit list of GitHub repository names (without org prefix) that may
    federate to this Service Principal.

    Unlike the AWS module (which accepts a wildcard repo_pattern), Azure
    Federated Identity Credentials require exact-match subjects, so each
    repo must be listed explicitly.

    Example: ["312826_Infrastructure", "312826_Reinvention"]
  EOT
  type        = list(string)

  validation {
    condition     = length(var.github_repos) > 0
    error_message = "At least one repository must be specified."
  }
}

variable "extra_environments" {
  description = <<-EOT
    Additional environment names to add on top of the account_type defaults.
    Useful when an environment is hosted in a non-standard subscription.
  EOT
  type        = list(string)
  default     = []
}

variable "build_only_repos" {
  description = <<-EOT
    Subset of github_repos that should also be allowed to authenticate from
    branches WITHOUT a GitHub Environment binding (build / CI workflows).
  EOT
  type        = list(string)
  default     = []
}

variable "build_only_branches" {
  description = <<-EOT
    Branch names allowed for build-only workflows (used together with
    build_only_repos). Wildcards are NOT supported by Azure FIC — provide
    explicit branch names.
  EOT
  type        = list(string)
  default     = ["main", "dev"]
}

variable "release_tags" {
  description = <<-EOT
    Explicit list of tag references allowed for release workflows.
    Example: ["refs/tags/v1.0.0", "refs/tags/v1.1.0"]

    Azure FIC does NOT support wildcards in subjects (unlike AWS IAM
    StringLike with 'refs/tags/v*'). Leave empty to skip tag-based access,
    or enumerate the tags you want to authorize.
  EOT
  type        = list(string)
  default     = []
}

# =============================================================================
# Permission Configuration - Simplified Mode
# =============================================================================

variable "use_simplified_owner_mode" {
  description = <<-EOT
    If true, skip all granular role assignments and instead assign
    'Contributor' + 'User Access Administrator' at subscription scope.

    Equivalent to giving the Service Principal broad rights, similar to a
    workload that needs to manage almost every Azure service. Recommended
    for sandbox/engineering accounts to keep things simple.

    Set to false for production to use the per-service toggles below.
  EOT
  type        = bool
  default     = false
}

# =============================================================================
# Permission Configuration - Terraform State
# =============================================================================
# In AWS: S3 bucket + DynamoDB lock table.
# In Azure: Storage Account + Blob container (lock is native to Azure Blob).

variable "enable_terraform_state_access" {
  description = "Enable permissions for the Terraform state backend (Storage Account / Blob container)."
  type        = bool
  default     = true
}

variable "terraform_state_storage_account_ids" {
  description = "List of Storage Account resource IDs used for Terraform/OpenTofu remote state."
  type        = list(string)
  default     = []
}

# =============================================================================
# Permission Configuration - Azure Services
# =============================================================================
# Toggle names mirror the AWS module 1:1. Each toggle maps to one or more
# built-in Azure RBAC roles assigned at the subscription scope (unless an
# explicit scope override is provided).

variable "enable_aks_access" {
  description = "Enable permissions for AKS cluster management (parallels enable_eks_access in AWS)."
  type        = bool
  default     = true
}

variable "enable_appconfig_access" {
  description = "Enable permissions for Azure App Configuration access (parallels enable_ssm_access in AWS — SSM Parameter Store equivalent)."
  type        = bool
  default     = true
}

variable "appconfig_scope_ids" {
  description = "Optional list of specific App Configuration resource IDs to scope access to (empty = subscription-wide)."
  type        = list(string)
  default     = []
}

variable "enable_acr_access" {
  description = "Enable permissions for Azure Container Registry (parallels enable_ecr_access in AWS)."
  type        = bool
  default     = true
}

variable "enable_storage_access" {
  description = "Enable permissions for Storage Account / Blob access for artifacts and backups (parallels enable_s3_access in AWS)."
  type        = bool
  default     = false
}

variable "storage_account_ids" {
  description = "List of Storage Account resource IDs to grant data access (required if enable_storage_access is true)."
  type        = list(string)
  default     = []
}

variable "enable_rbac_management" {
  description = "Enable User Access Administrator role for managing role assignments and Workload Identity Federation (parallels enable_iam_access in AWS — required for AKS Workload Identity, the IRSA equivalent)."
  type        = bool
  default     = true
}

variable "enable_network_access" {
  description = "Enable permissions for VNet, Subnets, NSGs, VWAN/Hub-Spoke (parallels enable_vpc_access + enable_network_access in AWS)."
  type        = bool
  default     = true
}

variable "enable_postgres_access" {
  description = "Enable permissions for Azure Database for PostgreSQL Flexible Server (parallels enable_rds_access in AWS)."
  type        = bool
  default     = true
}

variable "enable_files_access" {
  description = "Enable permissions for Azure Files / NetApp Files (parallels enable_efs_access in AWS)."
  type        = bool
  default     = true
}

variable "enable_keyvault_access" {
  description = "Enable permissions for Azure Key Vault, used for secrets and certificates (parallels enable_secrets_manager_access + enable_kms_access + enable_acm_access in AWS)."
  type        = bool
  default     = true
}

variable "keyvault_ids" {
  description = "Optional list of specific Key Vault resource IDs to scope data plane access to (empty = subscription-wide)."
  type        = list(string)
  default     = []
}

variable "enable_monitor_access" {
  description = "Enable permissions for Azure Monitor / Log Analytics / Application Insights (parallels enable_cloudwatch_logs_access + enable_cloudwatch_alarms_access in AWS)."
  type        = bool
  default     = true
}

variable "enable_dns_access" {
  description = "Enable permissions for Azure DNS / Private DNS Zones (parallels enable_route53_access in AWS)."
  type        = bool
  default     = true
}

variable "enable_appgw_access" {
  description = "Enable permissions for Application Gateway / Front Door (parallels enable_elb_access in AWS — ALB equivalent). Note: covered by enable_network_access in many cases; this flag is for explicit scoping."
  type        = bool
  default     = true
}

variable "enable_servicebus_access" {
  description = "Enable permissions for Azure Service Bus / Event Grid (parallels enable_sns_access in AWS for notifications and the serverless_access SQS/EventBridge bundle)."
  type        = bool
  default     = false
}

variable "enable_functions_access" {
  description = "Enable permissions for Azure Functions (parallels Lambda in the AWS serverless_access bundle)."
  type        = bool
  default     = false
}

# =============================================================================
# Custom Role Assignments
# =============================================================================

variable "additional_role_assignments" {
  description = <<-EOT
    Map of additional built-in or custom role assignments. Useful when a
    specific built-in role is needed outside the standard set.

    Each entry:
      role_definition_name = "Built-in role name" (e.g., "Reader")
      scope                = Resource ID at which to apply the role
      description          = Optional documentation

    Example:
      {
        "extra-reader" = {
          role_definition_name = "Reader"
          scope                = "/subscriptions/00000000-0000-0000-0000-000000000000"
          description          = "Read-only audit access"
        }
      }
  EOT
  type = map(object({
    role_definition_name = string
    scope                = string
    description          = optional(string, "")
  }))
  default = {}
}

# =============================================================================
# Tags
# =============================================================================

variable "tags" {
  description = "Tags to apply to all Azure resources created by this module (App Registration tags are stored as 'tags' attributes; only Azure resources, not Entra ID objects, accept arbitrary tags)."
  type        = map(string)
  default     = {}
}
