# SecGov Infrastructure Module

This module provisions the Security & Governance (SecGov) infrastructure for the Evidence API. It follows the pattern of a single parent `main.tf` invoking sub-modules with feature flags (same as `aws/products/`).

## Current Sub-Modules

- **`modules/s3/`** — S3 bucket + IRSA role for Evidence API file storage

## Structure

```
aws/secgov/
├── main.tf              # Parent module — providers, EKS data, sub-module invocations
├── locals.tf            # Naming conventions, common tags, SSM-derived values
├── variables.tf         # Feature flags, environment config, tagging variables
├── outputs.tf           # Aggregated outputs from sub-modules
├── versions.tf          # Required providers (aws, kubernetes)
├── rai_specific.tf      # Backend config (S3 backend, configured via CLI)
├── ssm-inputs.tf        # Read upstream SSM params (EKS, OIDC, Keycloak)
├── ssm-outputs.tf       # Write SSM params for downstream consumption
├── tfvars/
│   ├── base.tfvars
│   ├── sandbox.tfvars
│   ├── development.tfvars
│   └── production.tfvars
└── modules/
    └── s3/              # Sub-module: S3 bucket + IRSA for Evidence API
```

## Feature Flags

| Flag | Default | Description |
|------|---------|-------------|
| `enable_s3` | `true` | S3 bucket + IRSA role for Evidence API file storage |
| `enable_keycloak_config` | `false` | Read Keycloak realm config from SSM and re-publish under the secgov prefix. Set `true` for sandbox and development environments running the `tenant_a` testing realm. Requires the `ot_keycloak_aws_deployment` pipeline to have been applied first with `keycloak_realm_name = "tenant_a"`. |

## SSM Parameters Written

| Parameter | Description |
|-----------|-------------|
| `/{env}/riai/secgov/s3_bucket_name` | S3 bucket name |
| `/{env}/riai/secgov/s3_bucket_arn` | S3 bucket ARN |
| `/{env}/riai/secgov/iam_role_arn` | IRSA role ARN for pod access |
| `/{env}/riai/secgov/service_account_name` | Kubernetes ServiceAccount name (written when `enable_s3` is `true`) |
| `/{env}/riai/secgov/namespace` | Kubernetes namespace (written when `enable_s3` is `true`) |
| `/{env}/riai/secgov/keycloak_realm_name` | Active Keycloak realm name for JWT validation (written when `enable_keycloak_config` is `true`) |
| `/{env}/riai/secgov/keycloak_url` | Keycloak external URL (written when `enable_keycloak_config` is `true`) |
| `/{env}/riai/secgov/keycloak_issuer_url` | Keycloak OIDC issuer URL (written when `enable_keycloak_config` is `true`) |

## SSM Parameters Read (Dependencies)

| Parameter | Source |
|-----------|--------|
| `/{env}/riai/eks/cluster_name` | Foundation pipeline |
| `/{env}/riai/eks/oidc_provider_arn` | Foundation pipeline |
| `/{env}/riai/eks/oidc_provider_url` | Foundation pipeline |
| `/{env}/riai/keycloak/realm_name` | Keycloak pipeline (`enable_keycloak_config = true` only) |
| `/{env}/riai/keycloak/external_url` | Keycloak pipeline (`enable_keycloak_config = true` only) |
| `/{env}/riai/keycloak/oidc/issuer_url` | Keycloak pipeline (`enable_keycloak_config = true` only) |

## Pipeline

Deployed via `ot_secgov_aws_deployment.yml`:
```
tofu plan  -var-file=tfvars/base.tfvars -var-file=tfvars/<env>.tfvars -var="environment_name=<env>" -var="client_id=<client>" -var="aws_region=<region>"
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/<env>.tfvars -var="environment_name=<env>" -var="client_id=<client>" -var="aws_region=<region>"
```

For sandbox environments with the `tenant_a` testing realm (e.g., devops17), the Keycloak pipeline **must** be applied before secgov:
```
# 1. Run keycloak pipeline with tenant_a realm
tofu apply -var="keycloak_realm_name=tenant_a" ...

# 2. Create the 6 test users manually (see Bruno collection: 00-SetupKeycloak/Tenant_X)
#    Users: admin, user, manager, viewer, invalid, contributor
#    Each user receives a different set of client roles.

# 3. Run secgov pipeline (sandbox.tfvars has enable_keycloak_config = true)
tofu apply -var-file=tfvars/base.tfvars -var-file=tfvars/sandbox.tfvars ...
```

## Pattern Reference

- S3 + IRSA: `aws/opa/opa-s3.tf`
- Module structure: `aws/products/` (single `main.tf` invoking sub-modules)