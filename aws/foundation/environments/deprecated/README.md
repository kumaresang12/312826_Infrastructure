# Deprecated Environment Configuration Files

This folder contains environment-specific `.tfvars` files that have been deprecated.

## Why Deprecated?

As part of the migration to the SSM-based configuration pattern:

1. **Network settings** (VPC ID, VPC CIDR, subnet IDs) are now:
   - Read from SSM Parameter Store
   - Populated by the **network pipeline** which runs first
   - No longer required in GitHub Environment Variables

2. **Environment-specific settings** (client info, region) are stored in:
   - GitHub Environment Variables (for pipeline)

3. **Technical settings** that don't change per environment are now in:
   - `tfvars/base.tfvars` - Common defaults
   - `tfvars/sandbox.tfvars` - Sandbox/development sizing
   - `tfvars/production.tfvars` - Production sizing

## Migration Guide

If you need to migrate an environment from the old files:

### Prerequisites

**IMPORTANT**: The network pipeline must run first to populate SSM parameters. The EKS pipeline reads network configuration from SSM at these paths:
- `/riai/${environment_name}/network/vpc_id`
- `/riai/${environment_name}/network/vpc_cidr`
- `/riai/${environment_name}/network/subnet_ids/eks/*`
- `/riai/${environment_name}/network/subnet_ids/sql/*`
- `/riai/${environment_name}/network/subnet_ids/gateway/*`

### GitHub Environment Setup

1. Create a GitHub Environment with the environment name (e.g., `devops03`)
2. Set the following GitHub Environment Variables:
   - `AWS_ACCOUNT_TYPE` - sandbox or engineering
   - `AWS_REGION` - e.g., us-east-1
   - `ENVIRONMENT_TYPE` - sandbox, development, or production
   - `CLIENT_ID` - e.g., devops03
   - `PRODUCT` - e.g., common, tools, connectors
   - `OWNER` - e.g., SRE, PE
   - `MANAGED_BY` - (Optional) defaults to "SRE IAC DevOps"
   - `EKS_PUBLIC_ACCESS_CIDRS` - (Optional) Comma-separated CIDRs for EKS API access
3. Set the following GitHub Environment Secrets:
   - `AURORA_MASTER_PASSWORD` - Database password

### Notes on Network Variables

The following variables are **no longer needed** in GitHub settings (removed during migration):
- ~~`VPC_ID`~~ → Now read from SSM
- ~~`VPC_CIDR`~~ → Now read from SSM
- ~~`PRIVATE_SUBNET_01_ID`~~ → Now read from SSM
- ~~`PRIVATE_SUBNET_02_ID`~~ → Now read from SSM
- ~~`PRIVATE_SUBNET_03_ID`~~ → Now read from SSM
- ~~`PRIVATE_SUBNET_04_ID`~~ → Now read from SSM
- ~~`PUBLIC_SUBNET_01_ID`~~ → Now read from SSM
- ~~`PUBLIC_SUBNET_02_ID`~~ → Now read from SSM

## Reference

The old files are kept here for reference during migration. Once all environments are migrated, this folder can be removed.

## Deprecation Date

These files were deprecated on 2026-01-21 as part of the SSM parameter store migration.
