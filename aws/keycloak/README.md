# Keycloak Deployment for Responsible.AI

This OpenTofu/Terraform module deploys Keycloak configuration files to a Kubernetes (EKS) cluster.

## Overview

This module deploys the following Kubernetes resources:
- **keycloak-config**: ConfigMap with Keycloak environment configuration
- **keycloak-secret**: Secret containing database and admin credentials
- **keycloak-deployment-aurora**: Full Keycloak deployment with realm configuration

## Prerequisites

- AWS CLI configured with appropriate credentials
- kubectl configured to access the EKS cluster
- OpenTofu/Terraform >= 1.0.0
- An existing EKS cluster
- Aurora PostgreSQL database for Keycloak

## Usage

### 1. Initialize the module

```bash
tofu init
# or
terraform init
```

### 2. Configure variables

Copy the example tfvars file and modify it with your values:

```bash
cp terraform.tfvars.example environments/terraform.tfvars
```

Edit `environments/terraform.tfvars` with your specific configuration.

### 3. Set sensitive variables

Set sensitive variables via environment variables:

```bash
# PowerShell
$env:TF_VAR_postgresql_password = "your-db-password"
$env:TF_VAR_keycloak_admin_password = "your-keycloak-admin-password"

# Bash
export TF_VAR_postgresql_password="your-db-password"
export TF_VAR_keycloak_admin_password="your-keycloak-admin-password"
```

### 4. Plan and apply

```bash
# With state file key for backend
tofu plan -var-file="environments/terraform.tfvars" -backend-config="key=keycloak/terraform.tfstate"
tofu apply -var-file="environments/terraform.tfvars" -backend-config="key=keycloak/terraform.tfstate"

# or using terraform
terraform plan -var-file="environments/terraform.tfvars" -backend-config="key=keycloak/terraform.tfstate"
terraform apply -var-file="environments/terraform.tfvars" -backend-config="key=keycloak/terraform.tfstate"
```

## Variables

| Name | Description | Type | Required |
|------|-------------|------|----------|
| `aws_region` | AWS region | string | Yes |
| `environment` | Environment name (dev, staging, prod) | string | Yes |
| `eks_cluster_name` | EKS Cluster name | string | Yes |
| `keycloak_namespace` | Kubernetes namespace for Keycloak | string | No (default: keycloak) |
| `aurora_endpoint` | Aurora PostgreSQL endpoint | string | Yes |
| `postgresql_user` | PostgreSQL admin user | string | Yes |
| `postgresql_password` | PostgreSQL admin password | string | Yes (sensitive) |
| `keycloak_admin_user` | Keycloak admin username | string | No (default: admin) |
| `keycloak_admin_password` | Keycloak admin password | string | Yes (sensitive) |
| `client_alias` | Client alias for Keycloak realm | string | Yes |
| `smtp_host` | SMTP server host | string | No |
| `smtp_port` | SMTP server port | string | No (default: 587) |
| `smtp_user` | SMTP user | string | No |

## Outputs

| Name | Description |
|------|-------------|
| `namespace` | Kubernetes namespace where Keycloak is deployed |
| `keycloak_config_name` | Name of the Keycloak ConfigMap |
| `keycloak_secret_name` | Name of the Keycloak Secret |
| `keycloak_realm_config_name` | Name of the Keycloak Realm ConfigMap |

## Realm Management

This module creates and manages the Keycloak realm (`riai-sec`) using the `keycloak/keycloak` OpenTofu provider. The realm is created automatically during the `apply` stage with:

- **Security Settings**: Brute force protection, password policies
- **OIDC Configuration**: Token lifespans, session settings
- **Realm Roles**: admin, developer, viewer, temporal-admin, temporal-developer, temporal-read
- **Groups**: platform-admins, developers, viewers (with role assignments)

### OIDC Client Management

OIDC clients are **not** created by this pipeline. Instead, downstream services (like Temporal) use the `keycloak/keycloak` OpenTofu provider to create their own clients. This allows:

- Each service to manage its own Keycloak client independently
- Services to be deployed optionally without requiring placeholder clients
- Better separation of concerns between services

### SSM Parameters for Downstream Services

The Keycloak pipeline stores credentials in SSM for downstream services to use with the `keycloak/keycloak` provider:

| Parameter | Description |
|-----------|-------------|
| `/{environment}/riai/keycloak/admin_user` | Admin username |
| `/{environment}/riai/keycloak/admin_password` | Admin password (SecureString) |
| `/{environment}/riai/keycloak/external_url` | Keycloak external URL |
| `/{environment}/riai/keycloak/realm_name` | Realm name |

## Admin Credential Rotation

The initial admin credentials (`keycloak_admin_user`/`keycloak_admin_password`) are used only for the first Keycloak deployment. After initial setup, credentials can be rotated without modifying Terraform state.

### Rotation Procedure

1. **Create new admin user in Keycloak console:**
   - Login to Keycloak admin console with current credentials
   - Navigate to Users → Add user
   - Create new admin user with desired username
   - Assign the `admin` realm role to the new user
   - Set a secure password

2. **Update SSM Parameters:**
   ```bash
   aws ssm put-parameter --name "/{environment}/riai/keycloak/admin_user" \
       --value "new-admin-username" --type SecureString --overwrite
   ```

3. **Update GitHub Environment Secrets:**
   - Update the `KEYCLOAK_ADMIN_PASSWORD` secret (the workflows export this to `TF_VAR_keycloak_admin_password` for Terraform/Keycloak provider authentication)

4. **Optional: Disable old admin user** in Keycloak console

### Why This Works

The Terraform resources for admin credentials use `lifecycle { ignore_changes }`:

- `aws_ssm_parameter.keycloak_admin_user` — ignores value changes
- `kubectl_manifest.keycloak_secret` — ignores yaml_body changes

This prevents Terraform from detecting drift and trying to revert manually rotated credentials. The Keycloak provider authenticates using the credentials from GitHub secrets (which should match the new credentials), not from Terraform state.

### Important Notes

- **Always update GitHub secrets BEFORE running the pipeline** after rotation
- The Keycloak Kubernetes secret (`keycloak-secret`) will not be auto-updated by Terraform; update it directly with kubectl if needed
- Downstream pipelines that use the Keycloak provider will automatically use credentials from SSM

## File Structure

```
keycloak/
├── main.tf                       # Main Terraform configuration with providers
├── variables.tf                  # Variable definitions
├── outputs.tf                    # Output definitions
├── versions.tf                   # Version constraints
├── rai_specific.tf               # Backend configuration
├── keycloak-core.tf              # Kubernetes resources (deployment, services)
├── keycloak-setup.tf             # Keycloak realm, roles, groups, and SSM parameters
├── ssm-inputs.tf                 # SSM parameter inputs
├── ssm-outputs.tf                # SSM parameter outputs
├── locals.tf                     # Local values
├── terraform.tfvars.example      # Example variable values
├── README.md                     # This file
└── environments/                 # Environment-specific tfvars
    └── terraform.tfvars
```
