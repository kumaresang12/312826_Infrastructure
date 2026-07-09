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
  - Essential add-ons (CoreDNS, kube-proxy, VPC CNI, EBS CSI, EFS CSI, ASCP)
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
| `/riai/${env}/environment/domain_name` | Base domain name | `riai.accenture.com` |
| `/riai/${env}/environment/base_url` | Environment base URL | `https://devops18.riai.accenture.com` |
| `/riai/${env}/keycloak/external_url` | Keycloak external URL | `https://devops18.riai.accenture.com/keycloak` |
| `/riai/${env}/keycloak/realm_url` | Keycloak realm URL | `https://devops18.riai.accenture.com/keycloak/realms/riai-sec` |
| `/riai/${env}/temporal/external_url` | Temporal external URL | `https://devops18.riai.accenture.com/temporal` |
| `/riai/${env}/milvus/external_url` | Milvus external URL | `https://devops18.riai.accenture.com/milvus` |
| `/riai/${env}/opa/external_url` | OPA external URL | `https://devops18.riai.accenture.com/opa` |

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
| `CLIENT_ID` | Client identifier | devops18 |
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

## GitHub Actions OIDC Authentication

> **IMPORTANT**: OIDC authentication is now managed by the **iam-bootstrap** module.
> See [aws/iam-bootstrap/README.md](../iam-bootstrap/README.md) for setup instructions.

The bootstrap module creates an **account-level** IAM role that can deploy multiple environments. This solves the chicken-and-egg problem where OIDC was previously created by the foundation module itself.

### Bootstrap Process (One-Time Per Account)

```bash
cd aws/iam-bootstrap
terraform init
terraform apply -var-file=terraform.tfvars
```

### ARN Derivation Pattern

The IAM role ARN is derived using a simple account-level pattern:
```
arn:aws:iam::${AWS_ACCOUNT_ID}:role/github-actions-deploy
```

For example, for account ID `123456789012`:
```
arn:aws:iam::123456789012:role/github-actions-deploy
```

This single role can deploy all environments (devops01, devops18, prod01, etc.) in that account.

### Usage in GitHub Actions

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: devops18
    permissions:
      id-token: write  # Required for OIDC
      contents: read

    steps:
      - name: Configure AWS Credentials (OIDC)
        uses: ./.github/actions/aws-oidc-auth
        with:
          aws-account-id: ${{ vars.AWS_ACCOUNT_ID }}
          aws-region: ${{ vars.AWS_REGION }}
          environment: ${{ inputs.environment }}
```

### Bootstrap Configuration

OIDC configuration is managed in the [iam-bootstrap module](../iam-bootstrap/):

| Setting | Location | Description |
|---------|----------|-------------|
| `github_org` | iam-bootstrap/terraform.tfvars | GitHub organization |
| `github_repo` | iam-bootstrap/terraform.tfvars | GitHub repository |
| `allowed_branches` | iam-bootstrap/terraform.tfvars | Branch restrictions |
| `allowed_environments` | iam-bootstrap/terraform.tfvars | Environment restrictions |

### Security by Account Type

Configure these in the iam-bootstrap module per AWS account:

| Account Type | Branch Restrictions | Environments | Security Notes |
|--------------|---------------------|--------------|----------------|
| Sandbox | None (all branches) | All sandbox envs | Most permissive for development |
| Engineering | None (all branches) | Dev/test envs | Standard development access |
| Production | `main` only | prod01 only | Most restrictive |

### EKS Configuration
The EKS cluster is configured with:
- Managed node groups with configurable sizing
- AWS add-ons (CoreDNS, kube-proxy, VPC CNI, EBS CSI, EFS CSI, ASCP)
- Helm addons for additional functionality
- Private endpoint access with optional public CIDR restrictions

### AWS Secrets Store CSI Driver (ASCP)
The ASCP add-on enables mounting secrets from AWS Secrets Manager directly into pods:
- **No secrets in Terraform state** — only references are stored
- **Automatic rotation** — secrets can be refreshed without pod restarts
- **Fine-grained access** — individual pods use IRSA for Secrets Manager access

To use ASCP in your workloads:
1. Create a `SecretProviderClass` resource referencing your secrets
2. Mount the CSI volume in your pod spec
3. Optionally sync to Kubernetes Secrets for env var consumption

Docs: https://docs.aws.amazon.com/secretsmanager/latest/userguide/integrating_ascp_irsa.html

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

## Dynatrace Operator (Optional)

Deploys the [Dynatrace Operator](https://docs.dynatrace.com/docs/ingest-from/setup-on-k8s/reference/dynakube-parameters) and DynKube custom resource for full-stack EKS observability.

### Two-Phase Deployment

Dynatrace requires a **two-phase deployment** on new environments. This is due to a Terraform/Helm provider limitation: both providers validate CRDs at plan time, so the DynKube custom resource cannot be deployed in the same run that installs the operator (which registers the CRD).

Two feature flags control the deployment:

| Flag | Purpose |
|------|---------|
| `enable_dynatrace` | Phase 1 — deploys the operator, namespace, and tokens secret. Registers the DynaKube CRD. |
| `enable_dynakube` | Phase 2 — deploys the DynKube custom resource. Requires the CRD to already exist. |

#### New environment setup

1. Set `enable_dynatrace = true` and `enable_dynakube = false` in the environment tfvars
2. Run `tofu apply` — this deploys the operator and registers the CRD
3. Set `enable_dynakube = true`
4. Run `tofu apply` again — this deploys the DynKube CR

#### Subsequent applies

After the initial two-phase setup, both flags stay `true`. All future applies work in a single run.

### What it deploys

- `dynatrace` namespace
- Dynatrace Operator Helm chart
- DynKube CR in `cloudNativeFullStack` mode (OneAgent DaemonSet + code injection)
- ActiveGate with `routing`, `kubernetes-monitoring`, `dynatrace-api`
- Log monitoring and metadata enrichment enabled

### Prerequisites

#### GitHub Secrets (per repository)

| Secret | Description |
|--------|-------------|
| `DYNATRACE_API_TOKEN` | Dynatrace API token (scopes: `activeGateTokenManagement.create`, `entities.read`, `settings.read`, `settings.write`, `DataExport`, `InstallerDownload`) |
| `DYNATRACE_DATA_INGEST_TOKEN` | Dynatrace data ingest token (scopes: `metrics.ingest`, `logs.ingest`) |

#### GitHub Variables (per environment or repository)

| Variable | Description | Example |
|----------|-------------|---------|
| `DYNATRACE_API_URL` | Dynatrace tenant API URL, **must include `/api` path** | `https://abc12345.live.dynatrace.com/api` |

> The `/api` suffix is required by the DynKube CR. See [DynaKube parameters](https://docs.dynatrace.com/docs/ingest-from/setup-on-k8s/reference/dynakube-parameters) for details.

### Configuration

| Variable | Description | Default |
|----------|-------------|---------|
| `enable_dynatrace` | Phase 1 — deploy operator | `false` |
| `enable_dynakube` | Phase 2 — deploy DynKube CR | `false` |
| `dynatrace_skip_cert_check` | Skip TLS cert validation | `false` |
| `dynatrace_operator_chart_version` | Helm chart version | `1.4.1` |
| `dynatrace_activegate_resources` | ActiveGate CPU/memory | 500m/6Gi |
| `dynatrace_enable_log_monitoring` | Enable log monitoring | `true` |
| `dynatrace_enable_metadata_enrichment` | Enable metadata enrichment | `true` |
