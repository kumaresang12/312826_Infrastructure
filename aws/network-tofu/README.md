# Network Module (OpenTofu)

This module provisions AWS VPC networking infrastructure using OpenTofu, including:

- **VPC** with DNS support and hostnames enabled
- **Internet Gateway** for public internet access
- **NAT Gateways** (HA configuration with one per AZ by default)
- **Public Subnets** (2x) for load balancers and bastion hosts
- **Private EKS Subnets** (2x) for EKS worker nodes
- **Private SQL Subnets** (2x) for Aurora, RDS, and other databases
- **Route Tables** with appropriate routing
- **VPC Flow Logs** to CloudWatch Logs
- **Transit Gateway** with VPC attachment
- **Transit Gateway Peering** to Hub account (optional)
- **EKS Control Plane Security Group**

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                            VPC                                   │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │                    Internet Gateway                       │   │
│  └──────────────────────────────────────────────────────────┘   │
│                              │                                   │
│  ┌────────────────┐    ┌────────────────┐                       │
│  │ Public Subnet  │    │ Public Subnet  │   (ALB, NAT GW)       │
│  │     AZ1        │    │     AZ2        │                       │
│  └───────┬────────┘    └────────┬───────┘                       │
│          │                      │                                │
│     NAT GW 1               NAT GW 2                              │
│          │                      │                                │
│  ┌───────┴────────┐    ┌────────┴───────┐                       │
│  │ Private EKS    │    │ Private EKS    │   (Worker Nodes)      │
│  │   Subnet AZ1   │    │   Subnet AZ2   │                       │
│  └────────────────┘    └────────────────┘                       │
│                                                                  │
│  ┌────────────────┐    ┌────────────────┐                       │
│  │ Private SQL    │    │ Private SQL    │   (Aurora, RDS)       │
│  │   Subnet AZ1   │    │   Subnet AZ2   │                       │
│  └────────────────┘    └────────────────┘                       │
│                                                                  │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │                   Transit Gateway                         │   │
│  │              (Peering to Hub optional)                    │   │
│  └──────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

## Usage

### Prerequisites

1. AWS credentials configured (via OIDC or environment variables)
2. OpenTofu >= 1.0 installed
3. S3 backend bucket created for state storage

### Deployment via GitHub Actions

Use the `ot_network_aws_deployment.yml` workflow:

```bash
# Plan
gh workflow run ot_network_aws_deployment.yml \
  -f environment=devops03 \
  -f stage=plan

# Apply
gh workflow run ot_network_aws_deployment.yml \
  -f environment=devops03 \
  -f stage=apply
```

### Manual Deployment

```bash
cd aws/network-tofu

# Initialize with S3 backend
tofu init \
  -backend-config="bucket=riai-tfstate-sandbox" \
  -backend-config="key=network/devops03/terraform.tfstate" \
  -backend-config="region=eu-central-1"

# Plan
tofu plan \
  -var-file="tfvars/sandbox.tfvars" \
  -var="environment_name=devops03" \
  -out=tfplan

# Apply
tofu apply tfplan
```

## Inputs

| Variable | Description | Type | Default | Required |
|----------|-------------|------|---------|----------|
| `environment_name` | Environment name (e.g., devops03, prod01) | `string` | - | Yes |
| `environment_type` | Environment type (sandbox, development, production) | `string` | `"sandbox"` | No |
| `client_id` | Client identifier | `string` | - | Yes |
| `vpc_cidr` | VPC CIDR block | `string` | - | Yes |
| `public_subnet_cidrs` | Public subnet CIDRs (2 required) | `list(string)` | - | Yes |
| `private_subnet_cidrs` | Private subnet CIDRs (4 required) | `list(string)` | - | Yes |
| `enable_nat_gateway` | Enable NAT Gateway | `bool` | `true` | No |
| `single_nat_gateway` | Use single NAT Gateway (cost optimization) | `bool` | `false` | No |
| `enable_flow_logs` | Enable VPC Flow Logs | `bool` | `true` | No |
| `create_transit_gateway` | Create Transit Gateway | `bool` | `true` | No |
| `enable_hub_peering` | Enable TGW peering to Hub | `bool` | `false` | No |

See [variables.tf](variables.tf) for all available variables.

## Outputs

| Output | Description |
|--------|-------------|
| `vpc_id` | VPC ID |
| `vpc_cidr` | VPC CIDR block |
| `public_subnet_ids` | Public subnet IDs |
| `private_eks_subnet_ids` | Private EKS subnet IDs |
| `private_sql_subnet_ids` | Private SQL subnet IDs |
| `transit_gateway_id` | Transit Gateway ID |
| `nat_gateway_public_ips` | NAT Gateway public IPs |

See [outputs.tf](outputs.tf) for all available outputs.

## SSM Parameters

The module writes the following SSM parameters for downstream consumption:

| Parameter Path | Description |
|---------------|-------------|
| `/{env}/{client}/network/vpc_id` | VPC ID |
| `/{env}/{client}/network/vpc_cidr` | VPC CIDR |
| `/{env}/{client}/network/eks_subnet_ids` | EKS subnet IDs (comma-separated) |
| `/{env}/{client}/network/sql_subnet_ids` | SQL subnet IDs (comma-separated) |
| `/{env}/{client}/network/gateway_subnet_ids` | Gateway subnet IDs (comma-separated) |
| `/{env}/{client}/network/transit_gateway_id` | Transit Gateway ID |

These parameters are consumed by the Foundation (EKS) pipeline via [ssm-inputs.tf](../foundation/ssm-inputs.tf).

## Hub Peering

To connect to a Hub account Transit Gateway:

1. Set `enable_hub_peering = true`
2. Provide Hub account configuration:
   - `hub_transit_gateway_id`
   - `hub_account_id`
   - `hub_aws_region`
   - `hub_vpc_cidr`
3. After deployment, accept the peering in the Hub account (separate workflow or manual)
4. Configure routes in the Hub account TGW route table

## Migration from CLI/CloudFormation

This module replaces the `cli_network_aws_deployment.yml` workflow which used CloudFormation. 

Key differences:
- State is managed by OpenTofu (S3 backend) instead of CloudFormation
- Transit Gateway peering acceptance can be automated or manual
- SSM parameters follow the same pattern for downstream compatibility

**Note:** Do not run both workflows on the same environment. Choose one approach.

## Related Components

- **Foundation Module** ([aws/foundation](../foundation/)) - Consumes network SSM parameters
- **Aurora Module** ([aws/aurora](../aurora/)) - Uses SQL subnet IDs
- **Network CLI Workflow** ([cli_network_aws_deployment.yml](../../.github/workflows/cli_network_aws_deployment.yml)) - Original CLI/CloudFormation approach
