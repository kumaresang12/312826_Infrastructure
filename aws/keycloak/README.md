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

## Manual Deployment (Alternative)

If you prefer to deploy manually using kubectl:

```bash
kubectl apply -f keycloak-config/keycloak-config.yaml -n <namespace>
kubectl apply -f keycloak-config/keycloak-secret.yaml -n <namespace>
kubectl apply -f keycloak-config/keycloak-deployment-aurora.yaml -n <namespace>
```

## Realm Automation

This module supports automated Keycloak realm and client configuration. See [keycloak-config/REALM-AUTOMATION.md](keycloak-config/REALM-AUTOMATION.md) for details.

### Quick Start - Realm Configuration

After deploying Keycloak, configure the realm and clients:

```bash
# Set environment variables
export KEYCLOAK_URL="https://devops03.app-coe.com/keycloak"
export KEYCLOAK_ADMIN="admin"
export KEYCLOAK_PASSWORD="your-admin-password"
export REALM_NAME="riai-sec"
export ENVIRONMENT_NAME="devops03"
export ENVIRONMENT_BASE_URL="https://devops03.app-coe.com"

# Run configuration (dry run first to validate)
export DRY_RUN="true"
./keycloak-config/configure-keycloak.sh

# Run actual configuration
export DRY_RUN="false"
./keycloak-config/configure-keycloak.sh
```

### Automated Clients

The following OIDC clients are created automatically:

| Client ID | Description | Use Case |
|-----------|-------------|----------|
| `temporal` | Temporal Web UI | SSO for Temporal workflows |

Client secrets are stored in AWS SSM Parameter Store at:
- `/{environment}/riai/keycloak/temporal/client_secret`

## File Structure

```
keycloak/
├── main.tf                       # Main Terraform configuration
├── variables.tf                  # Variable definitions
├── outputs.tf                    # Output definitions
├── versions.tf                   # Version constraints
├── rai_specific.tf               # Backend configuration
├── keycloak-core.tf              # Kubernetes resources
├── keycloak-realm-automation.tf  # Realm automation SSM parameters
├── ssm-inputs.tf                 # SSM parameter inputs
├── ssm-outputs.tf                # SSM parameter outputs
├── locals.tf                     # Local values
├── terraform.tfvars.example      # Example variable values
├── README.md                     # This file
├── environments/                 # Environment-specific tfvars
│   └── terraform.tfvars
└── keycloak-config/              # Configuration files
    ├── configure-keycloak.sh     # Realm automation script
    ├── REALM-AUTOMATION.md       # Automation documentation
    ├── keycloak-config.yaml      # ConfigMap template
    ├── keycloak-secret.yaml      # Secret template
    ├── keycloak-service.yaml     # Service template
    ├── keycloak-deployment-aurora.yaml  # Deployment template
    ├── realm-templates/          # Realm JSON templates
    │   └── riai-sec-realm.json   # RIAI realm configuration
    └── client-templates/         # Client JSON templates
        └── temporal-client.json  # Temporal OIDC client
```
