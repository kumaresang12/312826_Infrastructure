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

Environments are defined in `environments/` and corresponding tfvars in each module's `tfvars/` directory:

| Environment | Purpose | Config |
|-------------|---------|--------|
| `devops01` | Development/Testing | `tfvars/devops01.tfvars` |
| `devops03` | Development/Testing | `tfvars/devops03.tfvars` |
| `devops11` | Development/Testing | `tfvars/devops11.tfvars` |
| `dev01` | Development | `tfvars/dev01.tfvars` |
| `prod01` | Production | `tfvars/prod01.tfvars` |

---

## 📦 Deployment Methods

### Method 1: Master Workflow (Recommended)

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

Each environment requires a GitHub Actions OIDC role:

```
arn:aws:iam::{ACCOUNT_ID}:role/github-actions-oidc-role-{environment}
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
│   │   ├── aws-oidc-auth/        # AWS OIDC authentication
│   │   ├── setup-opentofu/       # OpenTofu installation
│   │   ├── opentofu-init/        # OpenTofu initialization
│   │   ├── opentofu-plan/        # OpenTofu plan execution
│   │   ├── opentofu-apply/       # OpenTofu apply execution
│   │   ├── setup-eks-access/     # EKS kubeconfig setup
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
| [Workflow Dependency Map](.github/docs/workflow-dependency-map.md) | Component dependencies and execution order |
| [Reusable Actions](.github/docs/reusable-actions.md) | Guide to using composite actions |
| [Security Model](.github/docs/security-model.md) | OIDC authentication and security practices |
| [GitHub Environment Setup](.github/docs/github-environment-setup.md) | Configuring GitHub environments |
| [Dynamic URL Convention](.github/docs/dynamic-url-convention.md) | URL derivation pattern |
| [Naming Standards](NAMING_STANDARDS.md) | Naming conventions for resources |

---

## 🤝 Contributing

1. Create a feature branch from `main`
2. Make your changes following the [Naming Standards](NAMING_STANDARDS.md)
3. Test locally using `tofu plan`
4. Submit a Pull Request with a clear description
5. Ensure all workflow checks pass

---

## 📋 Requirements

For detailed requirements and user stories, see:
- [Requirements](requirements.md) - User stories and acceptance criteria
- [Tasks](tasks.md) - Task breakdown for each user story
- [Progress](progress.md) - Implementation progress tracking