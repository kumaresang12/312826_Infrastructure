# IAM Bootstrap Module (Azure)

Azure equivalent of [aws/iam-bootstrap](../../aws/iam-bootstrap/README.md). It creates the GitHub Actions OIDC authentication infrastructure required before deploying any other resources in an Azure subscription, solving the chicken-and-egg problem where OIDC is needed to deploy infrastructure but the OIDC identity itself is part of the infrastructure.

## AWS ↔ Azure mapping

| AWS concept (this module's AWS twin) | Azure concept used here |
|---|---|
| IAM OIDC Provider | Federated Identity Credential (FIC) on an App Registration (no separate provider object — issuer is configured per-FIC) |
| IAM Role (`github-actions-deploy`) | Entra ID **App Registration** + **Service Principal** |
| IAM Trust Policy (`StringLike` on `sub`) | One **Federated Identity Credential** per exact subject (Azure FIC does not support wildcards) |
| Managed/Inline IAM policies | **RBAC role assignments** at subscription scope (built-in roles like `Contributor`, `Network Contributor`, `AcrPush`, `Storage Blob Data Contributor`, …) |
| `aws-actions/configure-aws-credentials@v6` | `azure/login@v2` with `client-id`, `tenant-id`, `subscription-id` |
| S3 backend | `azurerm` backend (Storage Account + Blob container) |
| IRSA (IAM roles for service accounts on EKS) | **AKS Workload Identity** (Managed Identity ↔ Service Account via FIC on the MI). This module grants the bootstrap SP the rights it needs to set those up. |

## Key design principles (unchanged from AWS)

1. **Account-Type based configuration** — same `production / staging / engineering / sandbox` taxonomy, same environment lists.
2. **One-time manual setup** — run once per subscription with `az login` credentials.
3. **Zero infrastructure dependencies** — no VNet, AKS, or anything else required.

## Important differences vs. the AWS module

1. **No wildcards in FIC subjects.** Where AWS uses `repo:org/312826_*:environment:*`, Azure requires exact-match subjects. This module therefore creates one FIC per `(repo, environment)` pair — list your repositories explicitly via `github_repos`.
2. **Tag-based access (`refs/tags/v*`)** must be enumerated explicitly in `release_tags` (e.g. `refs/tags/v1.0.0`). For wildcard tag matching, you would need the preview "flexible federated identity credentials with claims matching expressions" feature, which this module does not use.
3. **No per-API verb policies.** Azure permissions are role-based. Toggles like `enable_aks_access` assign Azure built-in roles (`Azure Kubernetes Service Contributor Role`, `Azure Kubernetes Service RBAC Cluster Admin`) rather than enumerating individual API actions. To grant something more granular, define a custom role and pass it via `additional_role_assignments`.
4. **Simplified mode available.** Set `use_simplified_owner_mode = true` to skip the granular toggles and assign just `Contributor` + `User Access Administrator` at subscription scope. Recommended for sandbox/engineering; not recommended for production.

## Account type to environment mapping

Identical to the AWS module:

| Account Type  | Environments            | Recommended Branch Restrictions (GitHub) |
|---------------|-------------------------|------------------------------------------|
| `production`  | `prod01`                | `main`, `hotfix/*` |
| `staging`     | `uat01`, `demo01-03`, `perf01`, `sec01`, `train`, `umpdemo` | `main`, `release/*`, `hotfix/*` |
| `engineering` | `dev01`, `test01`       | `main`, `release/*`, `dev`, `feat/*`, `bugfix/*` |
| `sandbox`     | `devops01`–`devops18`   | All branches |

Branch restrictions are enforced via **GitHub Environment protection rules**, not via the FIC subject.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        Azure Subscription                                   │
│                                                                             │
│  ┌─────────────────────────────────────────────────────────────────────┐    │
│  │  Entra ID App Registration: github-actions-deploy                   │    │
│  │  └── Service Principal (object_id used in role assignments)         │    │
│  │       │                                                             │    │
│  │       ├── FIC #1: repo:org/repo:environment:prod01                  │    │
│  │       ├── FIC #2: repo:org/repo:environment:dev01                   │    │
│  │       ├── FIC #N: repo:org/repo:ref:refs/heads/main  (build-only)   │    │
│  │       └── FIC #N+1: repo:org/repo:ref:refs/tags/v1.0.0 (release)    │    │
│  │                                                                     │    │
│  │  RBAC role assignments at subscription scope:                       │    │
│  │   ✓ Azure Kubernetes Service Contributor Role                       │    │
│  │   ✓ Network Contributor                                             │    │
│  │   ✓ Storage Blob Data Contributor (on tfstate SA)                   │    │
│  │   ✓ Key Vault Secrets Officer                                       │    │
│  │   ✓ User Access Administrator   ← Required for Workload Identity    │    │
│  │   …                                                                 │    │
│  └─────────────────────────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│                       GitHub Repository Settings                            │
│  Environment: prod01                                                        │
│  ├── Deployment branches: main, hotfix/*        ← branch restrictions       │
│  └── Required reviewers: 2                      ← approval workflow         │
│                                                                             │
│  Environment vars (per env):                                                │
│   AZURE_CLIENT_ID, AZURE_TENANT_ID, AZURE_SUBSCRIPTION_ID                   │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Quick Start

### Option A: GitHub Actions Pipeline (to be added)

A workflow `ot_iam_bootstrap_azure.yml` will run this module with a long-lived bootstrap Service Principal (client-secret stored as a repo secret) until OIDC is in place. Until that workflow is created, use Option B.

### Option B: Manual CLI execution

#### Prerequisites
1. `az login` with a user that has at minimum **Owner** (or `Contributor` + `User Access Administrator`) on the target subscription, and **Application Administrator** (or `Cloud Application Administrator`) in Entra ID — needed to create the App Registration.
2. OpenTofu installed.
3. A pre-existing Storage Account + Blob container for state (cannot be created by this module since it manages the SP that would normally create it).

#### Step 1: Configure variables

```hcl
account_type = "sandbox"

subscription_id = "00000000-0000-0000-0000-000000000000"

github_org = "your-organization"
github_repos = [
  "312826_Infrastructure",
]

build_only_repos    = ["312826_Infrastructure"]
build_only_branches = ["main", "dev"]

terraform_state_storage_account_ids = [
  "/subscriptions/.../resourceGroups/rg-tfstate/providers/Microsoft.Storage/storageAccounts/riaitfstatesandbox",
]

use_simplified_owner_mode = false  # set true for fast sandbox setup

tags = {
  Project   = "RIAI"
  ManagedBy = "OpenTofu"
}
```

#### Step 2: Initialize and apply

```bash
cd azure/iam-bootstrap

az login

tofu init \
  -backend-config="resource_group_name=rg-tfstate" \
  -backend-config="storage_account_name=riaitfstatesandbox" \
  -backend-config="container_name=tfstate" \
  -backend-config="key=oidc.tfstate" \
  -backend-config="use_azuread_auth=true"

tofu plan  -var-file=terraform.tfvars
tofu apply -var-file=terraform.tfvars
```

### Post-bootstrap: configure GitHub

Per GitHub Environment (or as repo-level variables if shared):

| Variable | Value |
|---|---|
| `AZURE_CLIENT_ID` | App Registration client ID (output `client_id`) |
| `AZURE_TENANT_ID` | Entra ID tenant ID (output `tenant_id`) |
| `AZURE_SUBSCRIPTION_ID` | Target subscription (output `subscription_id`) |

In every workflow:

```yaml
permissions:
  id-token: write
  contents: read

steps:
  - uses: azure/login@v2
    with:
      client-id:       ${{ vars.AZURE_CLIENT_ID }}
      tenant-id:       ${{ vars.AZURE_TENANT_ID }}
      subscription-id: ${{ vars.AZURE_SUBSCRIPTION_ID }}
```

## Inputs

| Name | Description | Type | Default | Required |
|---|---|---|---|:---:|
| `account_type` | `production` / `staging` / `engineering` / `sandbox` | `string` | n/a | **yes** |
| `github_org` | GitHub organization name | `string` | n/a | **yes** |
| `github_repos` | Explicit list of repo names (no wildcards) | `list(string)` | n/a | **yes** |
| `subscription_id` | Target subscription (defaults to provider) | `string` | `""` | no |
| `sp_display_name` | Display name of the App Registration | `string` | `"github-actions-deploy"` | no |
| `sp_description` | Description of the App Registration | `string` | `"GitHub Actions OIDC identity for infrastructure deployments."` | no |
| `extra_environments` | Extra environments to add on top of account_type defaults | `list(string)` | `[]` | no |
| `build_only_repos` | Repos allowed to use branch-based FIC (no environment) | `list(string)` | `[]` | no |
| `build_only_branches` | Branches for build-only FICs (exact names, no wildcards) | `list(string)` | `["main","dev"]` | no |
| `release_tags` | Explicit tag refs to authorize (no wildcards) | `list(string)` | `[]` | no |
| `use_simplified_owner_mode` | Skip granular toggles, assign Contributor + User Access Administrator | `bool` | `false` | no |
| `enable_terraform_state_access` | Grant data access on the tfstate Storage Accounts | `bool` | `true` | no |
| `terraform_state_storage_account_ids` | Storage Account IDs hosting tfstate | `list(string)` | `[]` | no |
| `enable_aks_access` | EKS equivalent | `bool` | `true` | no |
| `enable_appconfig_access` | SSM equivalent (App Configuration) | `bool` | `true` | no |
| `appconfig_scope_ids` | Scope App Configuration access to specific resources | `list(string)` | `[]` | no |
| `enable_acr_access` | ECR equivalent | `bool` | `true` | no |
| `enable_storage_access` | S3 equivalent (artifact/backup buckets) | `bool` | `false` | no |
| `storage_account_ids` | Storage Account IDs for the above | `list(string)` | `[]` | no |
| `enable_rbac_management` | IAM equivalent (required for Workload Identity) | `bool` | `true` | no |
| `enable_network_access` | VPC + network_access equivalent | `bool` | `true` | no |
| `enable_postgres_access` | RDS/Aurora equivalent | `bool` | `true` | no |
| `enable_files_access` | EFS equivalent | `bool` | `true` | no |
| `enable_keyvault_access` | Secrets Manager + KMS + ACM equivalent | `bool` | `true` | no |
| `keyvault_ids` | Scope Key Vault access to specific resources | `list(string)` | `[]` | no |
| `enable_monitor_access` | CloudWatch Logs + Alarms equivalent | `bool` | `true` | no |
| `enable_dns_access` | Route 53 equivalent | `bool` | `true` | no |
| `enable_appgw_access` | ALB equivalent (no-op if `enable_network_access` is true) | `bool` | `true` | no |
| `enable_servicebus_access` | SNS / SQS / EventBridge equivalent | `bool` | `false` | no |
| `enable_functions_access` | Lambda equivalent | `bool` | `false` | no |
| `additional_role_assignments` | Map of extra `(role, scope)` assignments | `map(object)` | `{}` | no |
| `tags` | Tags / metadata | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|---|---|
| `client_id` | App Registration client ID — set as `AZURE_CLIENT_ID` |
| `tenant_id` | Entra ID tenant — set as `AZURE_TENANT_ID` |
| `subscription_id` | Target subscription — set as `AZURE_SUBSCRIPTION_ID` |
| `service_principal_object_id` | Object ID of the Service Principal |
| `application_object_id` | Object ID of the App Registration |
| `sp_display_name` | Display name of the App Registration |
| `oidc_issuer` | GitHub OIDC issuer URL configured on every FIC |
| `oidc_audiences` | Audience configured on every FIC (`api://AzureADTokenExchange`) |
| `federated_credential_subjects` | Map of every FIC subject created |
| `github_actions_config` | Bundle of all values for GitHub setup |
| `enabled_policies` | Summary of toggles |
| `next_steps` | Step-by-step post-bootstrap guidance |

## State Management

The state of this module manages the SP that will own all other states. Store it in a Storage Account that exists **before** this module runs, in a dedicated container (e.g. `tfstate/oidc.tfstate`), and ensure RBAC on that Storage Account is managed independently (otherwise you create a cycle).

## Troubleshooting

### `AADSTS70021: No matching federated identity record found`
- The GitHub Actions job is running with a `sub` claim that no FIC matches.
- Check the workflow log for the line `Federated identity request subject:` and confirm it appears in `federated_credential_subjects`.
- Common causes: wrong `github_repos` value, environment not in `allowed_environments`, branch-based job from a repo not in `build_only_repos`.

### `Authorization failed` when assigning roles
- The principal running `tofu apply` needs `User Access Administrator` (or `Owner`) on the subscription scope.

### `Insufficient privileges to complete the operation` on App Registration
- The principal running `tofu apply` needs the Entra ID role **Application Administrator** or **Cloud Application Administrator**.

### `Status=409 ... RoleAssignmentExists`
- The assignment was created out-of-band. Import it with `tofu import` or delete it in Azure first.

## Security considerations

1. **Least privilege**: prefer the granular toggles over `use_simplified_owner_mode` for staging/production.
2. **Subscription separation**: one subscription per `account_type` is the safest model.
3. **Branch restrictions live in GitHub**, not Azure — keep Environment protection rules tight.
4. **Audit trail**: role assignments and token exchanges are logged in **Azure Activity Log** and **Microsoft Entra sign-in logs**.
5. **No client secrets**: the App Registration intentionally has none. Do not add password credentials.
