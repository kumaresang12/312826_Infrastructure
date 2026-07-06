# RIAI Infrastructure

Infrastructure as Code (IaC) for deploying the RIAI platform on AWS using OpenTofu/Terraform and GitHub Actions.

## 🏗️ Architecture Overview

This repository provisions and manages the following AWS infrastructure components:

```
┌─────────────────────────────────────────────────────────────────────┐
│                         AWS Cloud                                   │
│  ┌──────────────────────────────────────────────────────────────┐  │
│  │                    Foundation Layer                           │  │
│  │  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐           │  │
│  │  │    EKS      │  │    ALB      │  │    EFS      │           │  │
│  │  │  Cluster    │  │ Ingress     │  │  Storage    │           │  │
│  │  └─────────────┘  └─────────────┘  └─────────────┘           │  │
│  └──────────────────────────────────────────────────────────────┘  │
│                                                                     │
│  ┌──────────────────────┐  ┌────────────────────────────────────┐  │
│  │    Aurora PostgreSQL │  │         Application Layer          │  │
│  │    ┌───────────┐     │  │  ┌─────────┐ ┌─────────┐ ┌──────┐ │  │
│  │    │  Primary  │     │  │  │Keycloak │ │Temporal │ │Milvus│ │  │
│  │    ├───────────┤     │  │  │  (IdP)  │ │(Workflow│ │(VecDB│ │  │
│  │    │ Read      │     │  │  └─────────┘ │ Engine) │ │     )│ │  │
│  │    │ Replicas  │     │  │              └─────────┘ └──────┘ │  │
│  │    └───────────┘     │  │  ┌─────────┐ ┌─────────┐          │  │
│  └──────────────────────┘  │  │  KEDA   │ │   OPA   │          │  │
│                            │  │(AutoSc.)│ │(Policy) │          │  │
│                            │  └─────────┘ └─────────┘          │  │
│                            └────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────┘
```

### Components

| Component | Description | Module Path |
|-----------|-------------|-------------|
| **Foundation** | EKS cluster, VPC resources, ALB, EFS, autoscaling | `aws/foundation/` |
| **Aurora** | Aurora PostgreSQL database cluster | `aws/aurora/` |
| **Keycloak** | Identity and Access Management (IdP) | `aws/keycloak/` |
| **Temporal** | Workflow orchestration engine | `aws/temporal/` |
| **Milvus** | Vector database for AI/ML workloads | `aws/milvus/` |
| **KEDA** | Kubernetes Event-driven Autoscaling | `aws/keda/` |
| **OPA** | Open Policy Agent for policy enforcement | `aws/opa/` |

---

## 🚀 Quick Start

### Prerequisites

- **OpenTofu** >= 1.6.0 (or Terraform >= 1.5.0)
- **AWS CLI** v2 configured with appropriate credentials
- **kubectl** for Kubernetes management
- **Helm** >= 3.0 for Helm chart deployments
- Access to the target AWS account with sufficient permissions

### Environment Configuration

Environments are configured using GitHub Environments with repository and environment-level variables.

#### Repository Variables (Global)

These variables are defined at the repository level and shared across all environments:

| Variable | Description | Example |
|----------|-------------|--------|
| `AWS_<ACCOUNT_NAME>_ACCOUNT_ID` | AWS Account ID for <ACCOUNT_NAME> | `123456789012` |
| `ALB_CERTIFICATE_ARN_<ACCOUNT_NAME>` | ARN of the domain certificate for <ACCOUNT_NAME> | `arn:aws:acm:us-east-1:787673060237:certificate/976a91d0-8fa9-4c0e-9385-38dffed52dc7` |
| `OT_BACKEND_BUCKET_<ACCOUNT_NAME>` | OpenTofu state bucket for <ACCOUNT_NAME> | `riai-tofu-state-sandbox` |
| `AWS_HUB_ACCOUNT_ID` | AWS Account ID for HUB (external) | `456789012345` |

where `<ACCOUNT_NAME>` can be `SANDBOX`, `ENGINEERING`, or `PRODUCTION`.

#### Environment Variables (Per Environment)

Each GitHub Environment (e.g., `devops03`, `prod01`) must define:

| Variable | Description | Example |
|----------|-------------|--------|
| `AWS_ACCOUNT_NAME` | Account name (SANDBOX, ENGINEERING, PRODUCTION) | `SANDBOX` |
| `AWS_REGION` | AWS region for deployment | `eu-west-1` |
| `ENVIRONMENT_TYPE` | Environment type (sandbox, engineering, production) | `sandbox` |
| `HUB_ACCOUNT_NAME` | Hub Account name (hub) | `hub` |
| `VPC_BLOCK` | VPC block CIDR | `10.0.0.0/16` |
| `DOMAIN_NAME` | Base domain for services | `example.com` |
| `CLIENT_ID` | Client identifier | `riai` |
| `OWNER` | Owner tag value | `platform-team` |
| `PRODUCT` | Product tag value | `riai` |
| `MANAGED_BY` | ManagedBy tag value | `opentofu` |

#### Environment Secrets (Per Environment)

| Secret | Description |
|--------|-------------|
| `AURORA_MASTER_PASSWORD` | Aurora PostgreSQL master password |
| `KEYCLOAK_ADMIN_PASSWORD` | Keycloak admin password |
| `SMTP_PASSWORD` | SMTP password for email notifications |

#### Repository Secrets (Hub Account)

| Secret | Description |
|--------|-------------|
| `AWS_HUB_ACCESS_KEY_ID` | Static access key for Hub account |
| `AWS_HUB_SECRET_ACCESS_KEY` | Static secret key for Hub account |

#### Repository Secrets (First time OIDC Bootstrap only)

| Secret | Description |
|--------|-------------|
| `AWS_<ACCOUNT_NAME>_ACCESS_KEY_ID` | Static access key for OIDC Creation in the account |
| `AWS_<ACCOUNT_NAME>_SECRET_ACCESS_KEY` | Static secret key for OIDC Creation in the account |

#### Environments

| Environment | Account | Purpose |
|-------------|---------|--------|
| `devops03` | SANDBOX | Experimentation and PoCs |
| `devops11` | SANDBOX | Automation validation |
| `dev01` | ENGINEERING | Development |
| `prod01` | PRODUCTION | Production |
| `dns-approval` | N/A | Fake environment to handle DNS requests |

---

## 📦 Deployment Methods

### Method 1: (Implementation in Progress!!!) Master Workflow (Recommended)

The **ot_riai_all** master workflow orchestrates all infrastructure deployment workflows with optimal execution order.

#### Features

- ✅ **Phased Execution**: Network → Foundation/Aurora (parallel) → DNS Approval → Services
- ✅ **Dependency Management**: Services deploy only after their dependencies
- ✅ **Manual Approval**: DNS configuration step between core infrastructure and services
- ✅ **Selective Deployment**: Toggle individual service components on/off
- ✅ **Comprehensive Reporting**: Detailed status summary with execution time
- ✅ **Error Handling**: Graceful failure handling with aggregated reporting

#### Usage

1. Navigate to **Actions** → **Reinvention.AI - Full Infrastructure Deployment**
2. Click **Run workflow**
3. Configure deployment:

| Input | Description | Default |
|-------|-------------|---------|
| `environment` | Target environment (e.g., `devops03`, `prod01`) | `devops03` |
| `stage` | Deployment stage: `plan`, `apply`, or `destroy` | `plan` |
| `deploy_keycloak` | Deploy Keycloak | `true` |
| `deploy_temporal` | Deploy Temporal | `true` |
| `deploy_milvus` | Deploy Milvus | `true` |
| `deploy_opa` | Deploy OPA | `true` |

> **Note**: Network, Foundation, and Aurora are core infrastructure and always deploy.

4. Click **Run workflow**

#### Execution Phases

```
Phase 0:              Phase 1 (Parallel):           Approval:              Phase 2:
├── Network ────────► ├── Foundation ─────────┐     ┌─────────────────┐    ├── Keycloak ──┐
                      └── Aurora ─────────────┼───► │ DNS Approval    │───►├── Milvus     │
                                              │     │ (Manual Step)   │    ├── OPA        │
                                              │     └─────────────────┘    └── Temporal ◄─┘
```

### Method 2: Individual Workflows

Deploy specific components using individual workflows:

| Workflow | File | Description |
|----------|------|-------------|
| Network | `cli_network_aws_deployment.yml` | VPC, Subnets, Transit Gateway |
| Foundation | `ot_foundation_aws_deployment.yml` | Core infrastructure (EKS, ALB, EFS) |
| Aurora | `ot_aurora_aws_deployment.yml` | PostgreSQL database cluster |
| Keycloak | `ot_keycloak_aws_deployment.yml` | Identity provider |
| Temporal | `ot_temporal_aws_deployment.yml` | Workflow engine |
| Milvus | `ot_milvus_aws_deployment.yml` | Vector database |
| OPA | `ot_opa_aws_deployment.yml` | Policy agent |

### Method 3: Local Deployment

Deploy from your local machine:

```bash
# Navigate to module directory
cd aws/foundation

# Initialize OpenTofu
tofu init -backend-config="environments/devops03.tfbackend"

# Plan changes
tofu plan -var-file="tfvars/devops03.tfvars"

# Apply changes
tofu apply -var-file="tfvars/devops03.tfvars"
```

---

## 🔐 Security

### AWS Authentication

This repository uses **OIDC (OpenID Connect)** for secure, credential-free AWS authentication:

- No long-term AWS access keys stored in GitHub
- Short-lived tokens automatically rotated
- Role-based access with least-privilege permissions

See [Security Model](.github/docs/security-model.md) for details.

### IAM Configuration

Each AWS account requires a GitHub Actions OIDC role for authentication:

```
arn:aws:iam::{ACCOUNT_ID}:role/github-actions-deploy
```

The role is bootstrapped using the `ot_iam_bootstrap.yml` workflow with the following trust policy:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::{ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:{GITHUB_ORG}/{REPO_NAME}:*"
        }
      }
    }
  ]
}
```

See [GitHub Environment Setup](.github/docs/github-environment-setup.md) for configuration instructions.

---

## 🌐 URL Convention

All service URLs follow a consistent pattern derived from environment configuration:

```
{service}.{environment}.{domain_name}
```

Examples:
- `keycloak.devops03.example.com`
- `temporal.prod01.example.com`
- `milvus.dev01.example.com`

See [Dynamic URL Convention](.github/docs/dynamic-url-convention.md) for details.

---

## 📁 Repository Structure

```
├── .github/
│   ├── actions/           # Reusable composite actions
│   │   ├── aws-credentials/      # AWS credentials resolution (OIDC & static)
│   │   ├── aws-oidc-auth/        # AWS OIDC authentication
│   │   ├── configure-keycloak/   # Keycloak realm configuration
│   │   ├── derive-aws-vars/      # Derive AWS variable names from account
│   │   ├── eks-ip-whitelist/     # EKS API server IP whitelisting
│   │   ├── opentofu-apply/       # OpenTofu apply execution
│   │   ├── opentofu-init/        # OpenTofu initialization with S3 backend
│   │   ├── opentofu-plan/        # OpenTofu plan execution
│   │   ├── setup-eks-access/     # EKS kubeconfig setup
│   │   ├── setup-opentofu/       # OpenTofu installation
│   │   ├── ssm-parameters/       # SSM parameter retrieval
│   │   └── validate-environment/ # Environment validation
│   ├── docs/              # Documentation
│   └── workflows/         # GitHub Actions workflows
├── aws/                   # OpenTofu modules
│   ├── foundation/        # EKS, ALB, EFS, autoscaling
│   ├── aurora/            # Aurora PostgreSQL
│   ├── keycloak/          # Keycloak IdP
│   ├── temporal/          # Temporal workflow engine
│   ├── milvus/            # Milvus vector database
│   ├── keda/              # KEDA autoscaling
│   └── opa/               # Open Policy Agent
├── environments/          # Environment configurations
├── iam-policies/          # IAM policy definitions
└── docs/                  # Additional documentation
```

---

## 📚 Documentation

| Document | Description |
|----------|-------------|
| [Naming Standards](NAMING_STANDARDS.md) | Naming conventions for resources |

---
