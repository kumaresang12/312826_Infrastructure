# Audit Pipeline

This pipeline creates the audit database infrastructure on AWS EKS with Aurora PostgreSQL.

## Overview

The audit pipeline performs the following actions:

1. **Creates Kubernetes Namespace**: A dedicated `audit` namespace for audit-related resources
2. **Creates Audit Database**: Creates a PostgreSQL database named `audit` in Aurora
3. **Creates Database User**: Creates a dedicated `audit_user` with limited permissions
4. **Creates Initial Tables**: Sets up initial table structure (including `audit_events` and `decision_audit_events`)
5. **Stores Credentials in SSM**: Outputs database credentials to AWS SSM Parameter Store

## Prerequisites

Before running this pipeline, ensure the following are deployed:

- **EKS Cluster**: The foundation EKS cluster must be running
- **Aurora PostgreSQL**: The Aurora database cluster must be available
- **SSM Parameters**: The following SSM parameters must exist:
  - `/${environment_name}/riai/eks/cluster_name`
  - `/${environment_name}/riai/eks/cluster_endpoint`
  - `/${environment_name}/riai/aurora/cluster_endpoint`

## Usage

### Local Development

```bash
# Initialize Terraform
terraform init \
  -backend-config="bucket=your-tf-state-bucket" \
  -backend-config="key=audit_devops03.tfstate" \
  -backend-config="region=us-east-1" \
  -backend-config="encrypt=true"

# Plan
terraform plan \
  -var-file=tfvars/base.tfvars \
  -var-file=tfvars/sandbox.tfvars \
  -var="environment_name=devops03" \
  -var="client_id=devops03" \
  -var="aws_region=us-east-1" \
  -var="postgresql_admin_password=YOUR_ADMIN_PASSWORD"

# Apply
terraform apply \
  -var-file=tfvars/base.tfvars \
  -var-file=tfvars/sandbox.tfvars \
  -var="environment_name=devops03" \
  -var="client_id=devops03" \
  -var="aws_region=us-east-1" \
  -var="postgresql_admin_password=YOUR_ADMIN_PASSWORD"
```

### Pipeline Usage

The pipeline passes variables via environment variables:

```bash
export TF_VAR_postgresql_admin_password="${{ secrets.POSTGRESQL_ADMIN_PASSWORD }}"
export TF_VAR_audit_db_password="${{ secrets.AUDIT_DB_PASSWORD }}"  # Optional - auto-generated if not provided
```

## Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `aws_region` | AWS region | Required |
| `environment_name` | Environment name (e.g., devops03) | Required |
| `environment_type` | Environment type | `sandbox` |
| `audit_namespace` | Kubernetes namespace | `audit` |
| `audit_database_name` | Database name | `audit` |
| `audit_db_user` | Database username | `audit_user` |
| `audit_db_password` | Database password | Auto-generated |
| `postgresql_admin_user` | Aurora admin user | `admincoe` |
| `postgresql_admin_password` | Aurora admin password | Required |

## Outputs

The pipeline creates the following SSM parameters:

| Parameter | Description |
|-----------|-------------|
| `/${env}/riai/audit/namespace` | Kubernetes namespace |
| `/${env}/riai/audit/database_name` | Database name |
| `/${env}/riai/audit/database_host` | Aurora endpoint |
| `/${env}/riai/audit/database_port` | Database port |
| `/${env}/riai/audit/database_user` | Database username (SecureString) |
| `/${env}/riai/audit/database_password` | Database password (SecureString) |
| `/${env}/riai/audit/database_url` | Full connection URL (SecureString) |

## Database Schema

### Current Tables

#### `hello_world` (Placeholder)

| Column | Type | Description |
|--------|------|-------------|
| `id` | SERIAL | Primary key |
| `message` | VARCHAR(255) | Message content |
| `created_at` | TIMESTAMPTZ | Creation timestamp |
| `updated_at` | TIMESTAMPTZ | Update timestamp |

### Future Tables

The `audit-db-init-script.yaml` contains commented examples for future audit tables:

- `audit_logs` - Event logging with JSONB support

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                         EKS Cluster                              │
│  ┌───────────────────────────────────────────────────────────┐  │
│  │                    audit namespace                         │  │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────────┐   │  │
│  │  │  ConfigMap  │  │   Secret    │  │    Job          │   │  │
│  │  │ (init.sql)  │  │ (admin creds)│  │ (audit-db-init) │   │  │
│  │  └─────────────┘  └─────────────┘  └────────┬────────┘   │  │
│  └─────────────────────────────────────────────┼─────────────┘  │
└────────────────────────────────────────────────┼─────────────────┘
                                                 │
                                                 ▼
┌─────────────────────────────────────────────────────────────────┐
│                     Aurora PostgreSQL                            │
│  ┌─────────────────────────────────────────────────────────────┐│
│  │  Database: audit                                             ││
│  │  User: audit_user (limited permissions)                      ││
│  │  Tables: hello_world, ...                                    ││
│  └─────────────────────────────────────────────────────────────┘│
└─────────────────────────────────────────────────────────────────┘
                                                 │
                                                 ▼
┌─────────────────────────────────────────────────────────────────┐
│                    AWS SSM Parameter Store                       │
│  ┌─────────────────────────────────────────────────────────────┐│
│  │  /devops03/riai/audit/database_user (SecureString)          ││
│  │  /devops03/riai/audit/database_password (SecureString)      ││
│  │  /devops03/riai/audit/database_url (SecureString)           ││
│  └─────────────────────────────────────────────────────────────┘│
└─────────────────────────────────────────────────────────────────┘
```

## Troubleshooting

### Job Fails to Connect

Check the job logs:

```bash
kubectl logs -n audit -l job-name=audit-db-init
```

### View Job Status

```bash
kubectl get jobs -n audit
kubectl describe job audit-db-init -n audit
```

### Manual Database Verification

```bash
# Port-forward to Aurora (if needed)
kubectl run -it --rm psql --image=postgres:15-alpine -- \
  psql "postgresql://audit_user:PASSWORD@AURORA_ENDPOINT:5432/audit?sslmode=require"

# Check tables
\dt
SELECT * FROM hello_world;
```
