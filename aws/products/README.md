# Products Module

This OpenTofu module manages application products deployed to the RIAI platform. Each product is implemented as a submodule that can be enabled or disabled via feature flags.

## Active Modules

| Module | Feature Flag | Description |
|--------|-------------|-------------|
| `canvas` | `enable_canvas` | Canvas SPA + Backend + ECS Codegen substrate |
| `control-plane` | `enable_control_plane` | Control Plane Super Admin web + backend |
| `enterprise-memory` | `enable_enterprise_memory` | Enterprise Memory + Neptune Analytics |
| `integration-hub` | `enable_integration_hub` | Integration Hub + ECS IH-Agents substrate |
| `tools` | `enable_tools` | Tools backend Keycloak roles/groups |

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           Products Module                                    │
│                                                                             │
│  ┌──────────────────────────────────────────────────────────────────────┐  │
│  │                        Feature Flags                                  │  │
│  │  enable_canvas            = true/false                                │  │
│  │  enable_control_plane     = true/false                                │  │
│  │  enable_enterprise_memory = true/false                                │  │
│  │  enable_integration_hub   = true/false                                │  │
│  │  enable_tools             = true/false                                │  │
│  └──────────────────────────────────────────────────────────────────────┘  │
│                                                                             │
│  ┌───────────┐  ┌───────────────┐  ┌──────────────────┐                   │
│  │  Canvas   │  │ Control Plane │  │ Enterprise Memory │                   │
│  │           │  │               │  │  (+ Neptune)      │                   │
│  └───────────┘  └───────────────┘  └──────────────────┘                   │
│                                                                             │
│  ┌─────────────────┐  ┌───────┐                                            │
│  │ Integration Hub │  │ Tools │                                            │
│  │  (+ IH-Agents)  │  │       │                                            │
│  └─────────────────┘  └───────┘                                            │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Prerequisites

This module requires the following to be deployed first:

1. **Foundation** – VPC, EKS, Aurora, ALB, networking
2. **Keycloak** – Identity provider with realm created

### Required SSM Parameters

| Parameter Path | Description |
|----------------|-------------|
| `/{env}/riai/keycloak/external_url` | Keycloak external URL |
| `/{env}/riai/keycloak/admin_user` | Keycloak admin username |
| `/{env}/riai/keycloak/admin_password` | Keycloak admin password (encrypted) |
| `/{env}/riai/keycloak/realm_name` | Keycloak realm name |
| `/{env}/riai/eks/cluster_name` | EKS cluster name |
| `/{env}/riai/network/vpc_id` | VPC ID |
| `/{env}/riai/network/eks_subnet_ids` | EKS private subnet IDs |
| `/{env}/riai/eks/cluster_security_group_id` | EKS cluster security group ID |

## Usage

### Running the Workflow

1. Navigate to **Actions** > **OT Products AWS Deployment**
2. Select the target environment
3. Enable the desired products via feature flags
4. Choose the stage (plan, apply, destroy)
5. Run the workflow

### Manual Deployment

```bash
cd aws/products

# Initialize
tofu init -backend-config="key=products/${ENVIRONMENT}/terraform.tfstate"

# Plan
tofu plan \
  -var="environment_name=devops01" \
  -var="enable_canvas=true" \
  -var="enable_enterprise_memory=true" \
  -var="enable_integration_hub=true" \
  -var="enable_control_plane=true" \
  -var="enable_tools=true"

# Apply
tofu apply \
  -var="environment_name=devops01" \
  -var="enable_canvas=true" \
  -var="enable_enterprise_memory=true" \
  -var="enable_integration_hub=true" \
  -var="enable_control_plane=true" \
  -var="enable_tools=true"
```

## Key Variables

### Feature Flags

| Variable | Default | Description |
|----------|---------|-------------|
| `enable_canvas` | `false` | Enable Canvas |
| `enable_control_plane` | `false` | Enable Control Plane |
| `enable_enterprise_memory` | `false` | Enable Enterprise Memory + Neptune |
| `enable_integration_hub` | `false` | Enable Integration Hub |
| `enable_tools` | `false` | Enable Tools |
| `enable_secgov` | `false` | Enable SecGov role lookups |

### Common Configuration

| Variable | Default | Description |
|----------|---------|-------------|
| `environment_name` | Required | Environment identifier (e.g., `devops01`) |
| `environment_type` | `"development"` | `sandbox` / `development` / `production` |
| `aws_region` | `"us-east-1"` | AWS region |
| `domain_name` | `""` | Base domain name |

### Canvas-specific

| Variable | Default | Description |
|----------|---------|-------------|
| `canvas_enable_irsa` | `false` | Enable IRSA for Canvas backend |
| `enable_codegen_apps` | `true` | Enable ECS Fargate codegen substrate |
| `codegen_apps_acm_certificate_arn` | `""` | ACM cert ARN for codegen-apps ALB |

### Integration Hub-specific

| Variable | Default | Description |
|----------|---------|-------------|
| `ih_agents_acm_certificate_arn` | `""` | ACM cert ARN for IH-Agents ALB |

### Enterprise Memory-specific

| Variable | Default | Description |
|----------|---------|-------------|
| `neptune_endpoint_recreate_date` | `"2026-07-10"` | Bump to force Neptune endpoint recreation |

## Cross-Product Integrations

The following Keycloak role mappings are automatically created when both modules are enabled:

| Integration | Condition |
|-------------|-----------|
| Canvas Backend → Control Plane Backend roles | `enable_canvas && enable_control_plane` |
| Canvas Backend → Tools Backend roles | `enable_canvas && enable_tools` |
| Canvas Backend → Integration Hub Backend roles | `enable_canvas && enable_integration_hub` |
| Canvas Backend → Enterprise Memory Backend roles | `enable_canvas && enable_enterprise_memory` |
| Integration Hub Backend → Control Plane Backend roles | `enable_integration_hub && enable_control_plane` |
| Enterprise Memory Backend → Integration Hub Backend roles | `enable_integration_hub && enable_enterprise_memory` |

## Outputs

| Output | Description |
|--------|-------------|
| `enabled_products` | List of enabled product names |
| `canvas_url` | Canvas application URL |
| `control_plane_url` | Control Plane web URL |
| `enterprise_memory_url` | Enterprise Memory URL |
| `integration_hub_url` | Integration Hub URL |
| `keycloak_realm` | Keycloak realm name |
| `keycloak_url` | Keycloak external URL |
