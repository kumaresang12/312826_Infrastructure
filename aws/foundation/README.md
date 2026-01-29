# AWS EKS Infrastructure with OpenTofu

This project deploys Amazon EKS infrastructure using OpenTofu (Terraform-compatible) with a modular architecture. The infrastructure is designed to support CoE applications with Amazon EKS, Aurora PostgreSQL, and EFS storage.

## Architecture Overview

### Deployment Pipeline Chain

```
Network Pipeline → EKS Pipeline → Keycloak Pipeline → Milvus Pipeline
       ↓               ↓               ↓                   ↓
   SSM Params      SSM Params      SSM Params          SSM Params
   (network)        (eks)          (keycloak)           (milvus)
```

Each pipeline reads configuration from SSM parameters written by upstream pipelines.

### Core Infrastructure (Deployed by EKS Pipeline)
- **Amazon EKS**: Managed Kubernetes cluster with:
  - Private control plane endpoints
  - Managed node groups with auto-scaling
  - Essential add-ons (CoreDNS, kube-proxy, VPC CNI, EBS CSI, EFS CSI)
  - Helm addons (AWS Load Balancer Controller, External DNS, cert-manager, Cluster Autoscaler)
  - Custom security groups and access controls

### Database Services
- **Aurora PostgreSQL**: Serverless v2 compatible cluster with:
  - Multi-AZ deployment for high availability
  - Automated backups and maintenance windows
  - Performance Insights and monitoring

### Storage Services
- **Amazon EFS**: Elastic File System for persistent storage with:
  - Mount targets across multiple AZs
  - Encryption at rest and in transit

## Project Structure

```
├── main.tf                 # Main configuration - backend and providers
├── rai_specific.tf         # RAI-specific resources (EKS, Aurora, EFS, Helm)
├── variables.tf            # Variable definitions
├── locals.tf              # Local values and computed names
├── ssm-inputs.tf          # SSM parameters read from network pipeline
├── ssm-outputs.tf         # SSM parameters written for downstream pipelines
├── outputs.tf             # YAML export outputs
├── versions.tf            # Provider version constraints
├── tfvars/                # Environment-type configurations
│   ├── base.tfvars        # Common defaults for all environments
│   ├── sandbox.tfvars     # Sandbox/development sizing
│   └── production.tfvars  # Production sizing
├── environments/          # Deprecated - kept for reference
│   └── deprecated/        # Old environment-specific tfvars
└── modules/               # Reusable Terraform modules
    ├── aurora/            # Aurora PostgreSQL cluster
    ├── efs/               # Elastic File System
    ├── eks/               # Elastic Kubernetes Service
    ├── helm_addons/       # Helm chart deployments
    └── deprecated/        # Unused modules (alb, redis, vpc, etc.)
```

## SSM Parameter Store Integration

### Inputs (Read from Network Pipeline)

The EKS pipeline reads network configuration from SSM:

| SSM Path | Description |
|----------|-------------|
| `/riai/${env}/network/vpc_id` | VPC ID |
| `/riai/${env}/network/vpc_cidr` | VPC CIDR block |
| `/riai/${env}/network/subnet_ids/eks/az1` | EKS subnet AZ1 |
| `/riai/${env}/network/subnet_ids/eks/az2` | EKS subnet AZ2 |
| `/riai/${env}/network/subnet_ids/sql/az1` | SQL subnet AZ1 |
| `/riai/${env}/network/subnet_ids/sql/az2` | SQL subnet AZ2 |
| `/riai/${env}/network/subnet_ids/gateway/az1` | Gateway subnet AZ1 |
| `/riai/${env}/network/subnet_ids/gateway/az2` | Gateway subnet AZ2 |

### Outputs (Written for Downstream Pipelines)

| SSM Path | Description |
|----------|-------------|
| `/riai/${env}/eks/cluster_name` | EKS cluster name |
| `/riai/${env}/eks/cluster_endpoint` | EKS API endpoint |
| `/riai/${env}/eks/cluster_certificate_authority` | EKS CA certificate |
| `/riai/${env}/eks/oidc_provider_arn` | OIDC provider ARN for IRSA |
| `/riai/${env}/aurora/cluster_endpoint` | Aurora writer endpoint |
| `/riai/${env}/aurora/reader_endpoint` | Aurora reader endpoint |
| `/riai/${env}/aurora/database_name` | Default database name |
| `/riai/${env}/aurora/port` | Database port |
| `/riai/${env}/efs/file_system_id` | EFS file system ID |
| `/riai/${env}/efs/dns_name` | EFS DNS name |

### Dynamic URL Parameters (for Downstream Services)

The foundation module also writes URL configuration for downstream services:

| SSM Path | Description | Example |
|----------|-------------|---------|
| `/riai/${env}/environment/domain_name` | Base domain name | `app-coe.com` |
| `/riai/${env}/environment/base_url` | Environment base URL | `https://devops03.app-coe.com` |
| `/riai/${env}/keycloak/external_url` | Keycloak external URL | `https://devops03.app-coe.com/keycloak` |
| `/riai/${env}/keycloak/realm_url` | Keycloak realm URL | `https://devops03.app-coe.com/keycloak/realms/riai-sec` |
| `/riai/${env}/temporal/external_url` | Temporal external URL | `https://devops03.app-coe.com/temporal` |
| `/riai/${env}/milvus/external_url` | Milvus external URL | `https://devops03.app-coe.com/milvus` |
| `/riai/${env}/opa/external_url` | OPA external URL | `https://devops03.app-coe.com/opa` |

See [Dynamic URL Convention](../../.github/docs/dynamic-url-convention.md) for detailed documentation.

## Prerequisites

### Software Requirements
- [OpenTofu](https://opentofu.org/) >= 1.10.6
- [AWS CLI](https://aws.amazon.com/cli/) configured with appropriate credentials
- Access to an AWS account with sufficient permissions

### AWS Permissions
The deployment requires permissions for:
- EKS (Cluster, Node Groups, Add-ons)
- RDS (Aurora clusters and instances)
- EFS (File systems and mount targets)
- SSM (Parameter Store read/write)
- IAM (Roles and policies for EKS)

### Network Pipeline Must Run First
**IMPORTANT**: The network pipeline must be executed before the EKS pipeline to populate SSM parameters with VPC and subnet information.

## GitHub Actions Deployment

### Required GitHub Environment Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `AWS_ACCOUNT_TYPE` | sandbox or engineering | sandbox |
| `AWS_REGION` | AWS region | us-east-1 |
| `ENVIRONMENT_TYPE` | sandbox, development, or production | sandbox |
| `CLIENT_ID` | Client identifier | devops03 |
| `PRODUCT` | Product name for tagging | common, tools, connectors |
| `OWNER` | Owner team for tagging | SRE, PE |
| `MANAGED_BY` | (Optional) Managing team, defaults to "SRE IAC DevOps" | SRE IAC DevOps |
| `EKS_PUBLIC_ACCESS_CIDRS` | (Optional) CIDRs for EKS API access | 10.0.0.0/8 |

### Required GitHub Environment Secrets

| Secret | Description |
|--------|-------------|
| `AURORA_MASTER_PASSWORD` | Aurora database master password |

### Running the Pipeline

1. Go to Actions → "OpenTofu EKS AWS Deployment"
2. Click "Run workflow"
3. Select the environment
4. Choose action: plan, apply, or destroy
5. Select environment type: sandbox, development, or production

## Configuration Options

### Environment Type Variables (tfvars)

Configuration is split by environment type, not by individual environment:

| File | Purpose |
|------|---------|
| `tfvars/base.tfvars` | Common settings for all environments |
| `tfvars/sandbox.tfvars` | Smaller sizing for sandbox/dev |
| `tfvars/production.tfvars` | Production-grade sizing |

### Key Configuration Options

| Variable | Description | Default |
|----------|-------------|---------|
| `aurora_enable` | Enable Aurora PostgreSQL | true |
| `efs_enable` | Enable EFS storage | true |
| `kubernetes_version` | EKS cluster version | "1.30" |
| `node_desired_size` | Default node count | 2 |
| `node_max_size` | Maximum node count | 5 |
| `enable_github_oidc` | Enable GitHub Actions OIDC IAM role | true |
| `github_org` | GitHub organization name | "" |
| `github_repo` | GitHub repository name | "" |

## GitHub Actions OIDC Authentication

The foundation module can create an IAM role for GitHub Actions to authenticate with AWS using OpenID Connect (OIDC) federation. This eliminates the need for long-term AWS credentials.

### ARN Derivation Pattern

The IAM role ARN can be derived using the pattern:
```
arn:aws:iam::${AWS_ACCOUNT_ID}:role/github-actions-${environment}-deploy
```

For example, for environment `devops03` with account ID `123456789012`:
```
arn:aws:iam::123456789012:role/github-actions-devops03-deploy
```

### SSM Parameters for GitHub OIDC

| SSM Path | Description |
|----------|-------------|
| `/${env}/riai/github-oidc/role_name` | IAM role name |
| `/${env}/riai/github-oidc/role_arn` | Complete IAM role ARN |
| `/${env}/riai/github-oidc/provider_arn` | OIDC provider ARN |
| `/${env}/riai/environment/aws_account_id` | AWS Account ID |

### Usage in GitHub Actions

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: devops03
    permissions:
      id-token: write  # Required for OIDC
      contents: read

    steps:
      - name: Configure AWS Credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::${{ vars.AWS_ACCOUNT_ID }}:role/github-actions-devops03-deploy
          aws-region: us-east-1
```

### Configuration Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `enable_github_oidc` | Enable GitHub OIDC IAM role | true |
| `github_org` | GitHub organization name | "" (required) |
| `github_repo` | GitHub repository name | "" (required) |
| `github_oidc_allowed_branches` | Branches allowed to assume role | [] (all) |
| `github_oidc_allowed_environments` | GitHub environments allowed | [environment_name] |
| `github_oidc_max_session_duration` | Max session duration (seconds) | 3600 |
| `terraform_state_bucket` | S3 bucket for Terraform state | s3-c4a-terraform-remote-state |
| `github_oidc_enable_ecr_access` | Enable ECR permissions | true |

### Environment-Specific Role Configuration

Each environment type has appropriate security settings pre-configured in the tfvars files:

| Environment Type | Branch Restrictions | Session Duration | Security Notes |
|-----------------|---------------------|------------------|----------------|
| `sandbox` | None (all branches) | 3600s (1 hour) | Most permissive for development |
| `development` | None (all branches) | 3600s (1 hour) | Standard development access |
| `test` | None (all branches) | 3600s (1 hour) | Testing workflow access |
| `performance` | `main` only | 3600s (1 hour) | Restricted for stability |
| `production` | `main` only | 3600s (1 hour) | Most restrictive, main branch only |

To activate OIDC for an environment, set `github_org` and `github_repo` via:

1. **Terraform CLI variables** (recommended for initial setup):
   ```bash
   terraform apply -var="github_org=your-org" -var="github_repo=your-repo"
   ```

2. **Environment-specific tfvars** (for committed configuration):
   ```hcl
   # In tfvars/sandbox.tfvars
   github_org  = "your-organization"
   github_repo = "your-repository"
   ```

### EKS Configuration
The EKS cluster is configured with:
- Managed node groups with configurable sizing
- AWS add-ons (CoreDNS, kube-proxy, VPC CNI, EBS CSI, EFS CSI)
- Helm addons for additional functionality
- Private endpoint access with optional public CIDR restrictions

## Accessing the EKS Cluster

After deployment, configure kubectl access:

```bash
aws eks update-kubeconfig --region <aws-region> --name <cluster-name>
kubectl get nodes
```

## Cleanup

To destroy the infrastructure, run the pipeline with action `destroy`.

**Warning**: This will permanently delete all resources including databases and storage. Ensure you have backed up any important data.

## Downstream Pipelines

After EKS deployment, the following pipelines can use the SSM outputs:
- **Keycloak**: Uses EKS cluster info and Aurora connection details
- **Milvus**: Uses EKS cluster info and EFS storage

Each downstream pipeline reads from SSM parameters populated by this EKS pipeline.