# AWS CoE HUB Infrastructure as Code with OpenTofu

This repository contains OpenTofu modules for deploying Hub VPC networking infrastructure on AWS.

## Overview

The Hub deployment provides a centralized VPC with networking components that can be used for:
- Centralized network services (Transit Gateway attachments, VPN connections)
- Shared services hosting
- Network connectivity hub for spoke VPCs

## Architecture Components

| Component | Description |
|-----------|-------------|
| **VPC** | Virtual Private Cloud with configurable CIDR |
| **Subnets** | Gateway (public) and Tools (private) subnets across 2 AZs |
| **Internet Gateway** | Enables internet access for public subnets |
| **NAT Gateway** | Enables outbound internet access for private subnets |
| **Route Tables** | Public and private route tables with subnet associations |

## Project Structure

```
Hub/
├── main.tf              # Main module orchestration
├── variables.tf         # Input variable definitions
├── outputs.tf           # Output definitions
├── locals.tf            # Local values and naming conventions
├── versions.tf          # Provider requirements
├── README.md            # This file
├── modules/
│   ├── vpc/             # VPC module
│   ├── subnets/         # Subnets module
│   └── networking/      # Internet Gateway, NAT Gateway, Route Tables
└── environments/
    └── coe_hub/
        └── terraform.tfvars  # Environment-specific configuration
```

## Naming Convention

Resources follow the pattern: `{project}-{CLIENT}-{resource_type}`

Example: `hub-COE-vpc` (hub project, COE client, vpc resource)

## Prerequisites

- OpenTofu >= 1.0 (or Terraform >= 1.0)
- AWS CLI configured with appropriate credentials
- AWS Profile with permissions to create VPC resources

## Usage

### 1. Initialize OpenTofu

```bash
cd "CoE Foundation/AWS/Hub"
tofu init
```

### 2. Plan the deployment

```bash
tofu plan -var-file="environments/coe_hub/terraform.tfvars"
```

### 3. Apply the configuration

```bash
tofu apply -var-file="environments/coe_hub/terraform.tfvars"
```

### 4. Destroy (when needed)

```bash
tofu destroy -var-file="environments/coe_hub/terraform.tfvars"
```

## Configuration Variables

### Required Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `environment` | Environment name | `hub` |
| `client_id` | Short client identifier | `coe` |
| `client_name` | Full client name | `Cloud Center of Excellence` |
| `vpc_cidr` | VPC CIDR block | `172.16.0.0/21` |

### Optional Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `aws_region` | AWS region | `us-east-1` |
| `aws_profile` | AWS CLI profile | `null` |
| `project_name` | Project name | `hub` |
| `create_nat_gateway` | Create NAT Gateway | `true` |

## Subnet Types

The subnets module supports the following types:

| Type | Description |
|------|-------------|
| `Gateway` | Public subnets for NAT Gateway, Load Balancers, Bastion hosts |
| `Tools` | Private subnets for internal tools and services |

## Outputs

| Output | Description |
|--------|-------------|
| `vpc_id` | VPC ID |
| `vpc_cidr_block` | VPC CIDR block |
| `subnet_ids` | Map of subnet names to IDs |
| `subnets_by_type` | Map of subnet types to subnet ID lists |
| `internet_gateway_id` | Internet Gateway ID |
| `nat_gateway_id` | NAT Gateway ID |
| `nat_gateway_public_ip` | NAT Gateway public IP |
| `private_route_table_id` | Private route table ID |
| `public_route_table_id` | Public route table ID |

## Adding New Environments

1. Create a new folder under `environments/`
2. Copy `terraform.tfvars` from an existing environment
3. Modify values as needed
4. Run with `-var-file="environments/<new_env>/terraform.tfvars"`