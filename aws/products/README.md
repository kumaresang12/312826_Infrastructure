# Products Module

This OpenTofu module manages application products deployed to the RIAI platform. Each product is implemented as a submodule that can be enabled or disabled via feature flags.

## Overview

The Products module serves as a centralized deployment point for business application products. It maintains a single OpenTofu state and provides feature flags to selectively enable/disable individual products.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                         Products Module                                  │
│                                                                         │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │                     Feature Flags                                │   │
│  │  enable_marketplace = true/false                                 │   │
│  │  enable_analytics   = true/false  (future)                       │   │
│  │  enable_reporting   = true/false  (future)                       │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                                                                         │
│  ┌───────────────┐  ┌───────────────┐  ┌───────────────┐              │
│  │  Marketplace  │  │   Analytics   │  │   Reporting   │              │
│  │   Submodule   │  │   Submodule   │  │   Submodule   │              │
│  │               │  │   (future)    │  │   (future)    │              │
│  │ • KC Client   │  │               │  │               │              │
│  │ • SSM Params  │  │               │  │               │              │
│  └───────────────┘  └───────────────┘  └───────────────┘              │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

## Prerequisites

This module requires the following to be deployed first:

1. **Foundation** - VPC, EKS, networking
2. **Keycloak** - Identity provider with realm created

### Required SSM Parameters

| Parameter Path | Description |
|----------------|-------------|
| `/{env}/riai/keycloak/external_url` | Keycloak external URL |
| `/{env}/riai/keycloak/admin_user` | Keycloak admin username |
| `/{env}/riai/keycloak/admin_password` | Keycloak admin password (encrypted) |
| `/{env}/riai/keycloak/realm_name` | Keycloak realm name |

## Product Submodules

### Marketplace (Available)

Creates a Keycloak public OIDC client for the Marketplace SPA application.

**Resources created:**
- `keycloak_openid_client.marketplace` - Public OIDC client
- Protocol mappers for roles, groups, username, email
- SSM parameters for client configuration

**Enable with:** `enable_marketplace = true`

### Future Products

Additional products can be added as submodules under `modules/`. Each product should:
1. Create a new directory under `modules/<product_name>/`
2. Implement `main.tf`, `variables.tf`, `outputs.tf`
3. Add a feature flag variable in the parent module
4. Add conditional module instantiation in `main.tf`

## Usage

### Running the Workflow

1. Navigate to **Actions** > **OT Products AWS Deployment**
2. Select the target environment
3. Check the products you want to enable/disable
4. Choose the stage (plan, apply, destroy)
5. Run the workflow

### Manual Deployment

```bash
cd aws/products

# Initialize
tofu init -backend-config="key=products/${ENVIRONMENT}/terraform.tfstate"

# Plan with feature flags
tofu plan \
  -var="environment_name=devops01" \
  -var="enable_marketplace=true"

# Apply
tofu apply \
  -var="environment_name=devops01" \
  -var="enable_marketplace=true"
```

## Variables

### Feature Flags

| Variable | Description | Default |
|----------|-------------|---------|
| `enable_marketplace` | Enable Marketplace product | `false` |

### Common Configuration

| Variable | Description | Default |
|----------|-------------|---------|
| `environment_name` | Environment identifier | Required |
| `environment_type` | Environment type | `"development"` |
| `aws_region` | AWS region | `"us-east-1"` |
| `domain_name` | Base domain name | `""` |

### Marketplace Configuration

| Variable | Description | Default |
|----------|-------------|---------|
| `marketplace_path` | URL path for Marketplace | `"/marketplace"` |
| `marketplace_keycloak_client_id` | Keycloak client ID | `"marketplace-public-client"` |

## Outputs

| Output | Description |
|--------|-------------|
| `enabled_products` | List of enabled product names |
| `marketplace_enabled` | Whether Marketplace is enabled |
| `marketplace_keycloak_client_id` | Marketplace Keycloak client ID |
| `marketplace_url` | Marketplace application URL |

## Adding a New Product

1. Create the submodule directory:
   ```
   aws/products/modules/<product_name>/
   ├── main.tf
   ├── variables.tf
   └── outputs.tf
   ```

2. Add feature flag variable in `aws/products/variables.tf`:
   ```hcl
   variable "enable_<product_name>" {
     description = "Enable <Product Name> product deployment"
     type        = bool
     default     = false
   }
   ```

3. Add conditional module call in `aws/products/main.tf`:
   ```hcl
   module "<product_name>" {
     source = "./modules/<product_name>"
     count  = var.enable_<product_name> ? 1 : 0
     # ... configuration
   }
   ```

4. Add outputs in `aws/products/outputs.tf`

5. Update the workflow to include the new product checkbox

## Migration from Standalone Marketplace

If you have an existing standalone `aws/marketplace` deployment:

1. Run the import workflow to import existing resources
2. Destroy the old `aws/marketplace` state
3. Deploy using the new `aws/products` module with `enable_marketplace=true`

The standalone `aws/marketplace` module is kept for backward compatibility but new deployments should use the products module.
