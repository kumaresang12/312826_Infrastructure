# Aurora PostgreSQL Standalone Infrastructure

This directory contains the Terraform/OpenTofu configuration for deploying Aurora PostgreSQL as a standalone infrastructure component, independent of the EKS pipeline.

## Overview

Aurora PostgreSQL is deployed as a separate infrastructure component to:
- Allow independent lifecycle management from EKS
- Enable database provisioning before or after EKS deployment
- Support multiple applications sharing the same database cluster
- Simplify database maintenance and upgrades

## Prerequisites

Before deploying Aurora, the following must be in place:

1. **Network Infrastructure**: The network pipeline must have run and populated SSM parameters:
   - `/riai/{environment}/network/vpc_id`
   - `/riai/{environment}/network/vpc_cidr`
   - `/riai/{environment}/network/sql_subnet_ids`

2. **GitHub Environment**: An environment must be configured in GitHub with:
   - `AWS_ACCOUNT_TYPE` (sandbox or engineering)
   - `AWS_REGION`
   - `ENVIRONMENT_TYPE` (sandbox, development, or production)
   - `CLIENT_ID`
   - `PRODUCT`
   - `OWNER`

3. **Secrets**: The following secrets must be configured:
   - `AURORA_MASTER_PASSWORD` - Master password for the Aurora cluster

## Directory Structure

```
aurora/
├── main.tf              # Provider configuration and Aurora resources
├── variables.tf         # Variable definitions
├── outputs.tf           # Output values
├── locals.tf            # Local values and naming conventions
├── versions.tf          # Provider version constraints
├── rai_specific.tf      # Backend configuration
├── ssm-inputs.tf        # SSM parameters read from network pipeline
├── ssm-outputs.tf       # SSM parameters written for downstream services
├── README.md            # This file
└── tfvars/
    ├── base.tfvars      # Base configuration (shared across environments)
    ├── sandbox.tfvars   # Sandbox/development environment settings
    └── production.tfvars # Production environment settings
```

## Configuration

### Base Configuration (tfvars/base.tfvars)

Contains settings that are common across all environments:
- Project name
- Database name and master username
- Backup windows
- Monitoring intervals

### Environment-Specific Configuration

**Sandbox (tfvars/sandbox.tfvars)**:
- Smaller instance types (db.t4g.medium)
- Relaxed security settings (no deletion protection)
- Skip final snapshots
- Apply changes immediately

**Production (tfvars/production.tfvars)**:
- Larger instance types (db.r6g.large)
- Strict security settings (deletion protection enabled)
- Final snapshots on deletion
- Changes applied during maintenance windows

## SSM Parameters

### Inputs (Read from Network Pipeline)

| Parameter | Description |
|-----------|-------------|
| `/riai/{env}/network/vpc_id` | VPC ID |
| `/riai/{env}/network/vpc_cidr` | VPC CIDR block |
| `/riai/{env}/network/sql_subnet_ids` | Database subnet IDs |

### Outputs (Written for Downstream Services)

| Parameter | Description |
|-----------|-------------|
| `/riai/{env}/aurora/cluster_endpoint` | Writer endpoint |
| `/riai/{env}/aurora/reader_endpoint` | Reader endpoint |
| `/riai/{env}/aurora/cluster_name` | Cluster identifier |
| `/riai/{env}/aurora/database_name` | Default database name |
| `/riai/{env}/aurora/port` | PostgreSQL port |
| `/riai/{env}/aurora/master_username` | Master username (SecureString) |
| `/riai/{env}/aurora/engine_version` | PostgreSQL engine version |
| `/riai/{env}/aurora/cluster_arn` | Cluster ARN |
| `/riai/{env}/aurora/security_group_id` | Security group ID |

## Deployment

### Via GitHub Actions

1. Navigate to **Actions** → **OT Aurora AWS Deployment**
2. Select the target environment (e.g., `devops18`, `prod01`)
3. Choose the deployment stage:
   - `plan` - Preview changes
   - `apply` - Apply changes
   - `destroy` - Destroy infrastructure
4. Click **Run workflow**

### Manual Deployment

```bash
cd aws/aurora

# Initialize
tofu init \
  -backend-config="bucket=YOUR_STATE_BUCKET" \
  -backend-config="key=aurora_ENVIRONMENT.tfstate" \
  -backend-config="region=us-east-1"

# Plan
tofu plan \
  -var-file="tfvars/base.tfvars" \
  -var-file="tfvars/sandbox.tfvars" \
  -var="environment_name=devops18" \
  -var="aws_region=us-east-1" \
  -var="client_id=DEVOPS18" \
  -var="product=common" \
  -var="owner=SRE" \
  -var="master_password=YOUR_PASSWORD"

# Apply
tofu apply tfplan
```

## Naming Convention

Resources follow the pattern: `{environment_name}-{client_id}-sql`

Examples:
- Cluster: `devops18-devops18-sql`
- Instance: `devops18-devops18-sql-01`
- Subnet Group: `devops18-devops18-sql-sng`

## Security Considerations

1. **Network Isolation**: Aurora is deployed in private SQL subnets with no public access
2. **Security Groups**: Auto-generated security group allows PostgreSQL traffic (5432) from VPC CIDR only
3. **Encryption**: Storage encryption is enabled by default
4. **Credentials**: Master password is passed via GitHub secrets, never stored in tfvars
5. **Deletion Protection**: Enabled in production to prevent accidental deletion

## Serverless v2

Aurora Serverless v2 can be enabled by setting:

```hcl
use_serverless_v2 = true
serverless_v2_scaling_configuration = {
  max_capacity = 4.0
  min_capacity = 0.5
}
```

This is useful for workloads with variable demand, as Aurora will automatically scale capacity.

## Troubleshooting

### Common Issues

1. **SSM Parameter Not Found**: Ensure the network pipeline has run first
2. **Subnet Not Found**: Verify SQL subnet IDs exist in the VPC
3. **Password Validation Error**: Ensure password meets Aurora requirements (8+ chars, no special chars)

### Logs

Aurora logs are exported to CloudWatch Logs:
- Log Group: `/aws/rds/cluster/{cluster-name}/postgresql`
