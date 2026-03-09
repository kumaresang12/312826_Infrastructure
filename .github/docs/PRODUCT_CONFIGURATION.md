# Product Configuration Guide

## Overview

The product-based deployment workflow uses the `PRODUCTS_INSTALLED` environment variable to determine which products (and their corresponding infrastructure modules) should be deployed to each environment.

## Configuration Location

Configure products for each environment in GitHub:

```
Repository Settings → Environments → [environment-name] → Variables → Add Variable
```

## Variable Details

### Variable Name
```
PRODUCTS_INSTALLED
```

### Variable Format
Comma-separated list of product keys (no spaces required)

**Example:**
```
tools,connectors,canvas
```

Or with spaces for readability:
```
tools, connectors, canvas, ent_memory
```

## Available Products

| Product Key | Display Name | Description | Required Modules |
|-------------|--------------|-------------|------------------|
| `tools` | Tools | Basic Tools | foundation, aurora, redis, minio |
| `connectors` | Connectors | Connectors | foundation, aurora, keycloak, opa, kafka, redis |
| `control_tower` | Control Tower | Central management and monitoring platform | foundation, aurora, redis |
| `integration_hub` | Integration Hub | Integration Hub | foundation, aurora, keycloak, opa, temporal, kafka, redis, minio |
| `canvas` | Canvas | AI Canvas application for visual workflow design | foundation, aurora, keycloak, milvus, litellm, redis |
| `ent_memory` | Ent. Memory | Enterprise Memory | foundation, aurora, milvus, redis, minio |
| `marketplace` | Marketplace | Service Marketplace | foundation, aurora, keycloak, redis, minio |
| `full_platform` | Full Platform | Complete RIAI platform with all Products | network, foundation, aurora, keycloak, temporal, milvus, opa, minio, redis, litellm, kafka |

## Module Definitions

The following infrastructure modules are available:

| Module | Description |
|--------|-------------|
| `network` | VPC, Subnets, Transit Gateway |
| `foundation` | EKS, ALB, EFS, Autoscaling |
| `aurora` | PostgreSQL database cluster |
| `keycloak` | Identity Provider (SSO) |
| `temporal` | Workflow Engine |
| `milvus` | Vector Database |
| `opa` | Open Policy Agent |
| `minio` | Object Storage (S3-compatible) |
| `redis` | In-Memory Cache and Data Store |
| `litellm` | LLM Proxy Gateway |
| `kafka` | Event Streaming Platform |

## Configuration Examples

### Development Environment (devops03)
For a development environment with basic tools and connector testing:
```
tools,connectors
```

### Staging Environment (uat)
For a staging environment with Canvas and Integration Hub:
```
canvas,integration_hub
```

### Production Environment (prod01)
For a complete production deployment:
```
full_platform
```

Or specify individual products:
```
tools,connectors,control_tower,canvas,ent_memory,marketplace
```

## How It Works

1. **Workflow Trigger**: When you run the `all_aws_deploy_via_product` workflow and select an environment
2. **Variable Read**: The workflow reads `PRODUCTS_INSTALLED` from the environment's variables
3. **Module Resolution**: Each product is mapped to its required modules via `.github/config/product-matrix.json`
4. **Deduplication**: If multiple products require the same module, it's deployed only once
5. **Sequential Deployment**: Modules are deployed in the correct dependency order

## Module Deployment Order

```
Phase 0: Network
         ↓
Phase 1: Foundation + Aurora (parallel)
         ↓
Phase 2: Keycloak → Temporal → Milvus → OPA → MinIO → Redis → LiteLLM → Kafka
```

## Setting Up a New Environment

1. Go to **Repository Settings** → **Environments**
2. Click **New environment** or select existing environment
3. Add a new **Variable**:
   - Name: `PRODUCTS_INSTALLED`
   - Value: Comma-separated list of products (e.g., `tools,canvas`)
4. Save the variable
5. Run the workflow targeting this environment

## Validation

The workflow will:
- ✅ Validate that `PRODUCTS_INSTALLED` is set
- ✅ Check that each product exists in the product matrix
- ⚠️ Skip unknown products with a warning
- ❌ Fail if no products are configured

## Error Messages

### Missing Variable
```
❌ Error: PRODUCTS_INSTALLED variable not set for environment devops03

Please configure PRODUCTS_INSTALLED in:
Settings → Environments → devops03 → Variables

Format: Comma-separated list of product keys
Example: tools,connectors,canvas
```

### Unknown Product
```
⚠️ Warning: Product 'unknown-product' not found in matrix, skipping
```

## Advanced: Custom Product Definitions

To add new products or modify existing ones, edit:
```
.github/config/product-matrix.json
```

See the product matrix documentation for details on the JSON schema.

## Troubleshooting

### Workflow fails with "PRODUCTS_INSTALLED variable not set"
- Ensure the variable is set in the correct environment (not repository or organization variables)
- Variable name must be exactly `PRODUCTS_INSTALLED` (case-sensitive)

### Some modules are not deploying
- Check the product matrix to verify which modules are included in your selected products
- Review workflow logs to see the resolved module list

### Want to deploy a single module?
- This workflow is designed for product-based deployments
- For single module deployments, use the individual module workflows (e.g., `ot_keycloak_aws_deployment.yml`)

## Benefits of Environment-Based Configuration

✅ **Centralized Configuration**: Products are defined per environment, not per workflow run
✅ **Version Control**: Changes to product configuration are tracked in environment settings
✅ **Consistency**: Same products are deployed every time for a given environment
✅ **Simplified Workflow**: No need to select checkboxes manually each time
✅ **Environment Protection**: Combine with environment protection rules for production safety
