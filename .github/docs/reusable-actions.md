# Reusable GitHub Actions - Documentation

This document describes the reusable composite actions available in `.github/actions/` for use across all deployment workflows.

## Table of Contents

- [Overview](#overview)
- [Available Actions](#available-actions)
  - [setup-opentofu](#setup-opentofu)
  - [validate-environment](#validate-environment)
  - [opentofu-init](#opentofu-init)
  - [opentofu-plan](#opentofu-plan)
  - [opentofu-apply](#opentofu-apply)
  - [setup-eks-access](#setup-eks-access)
  - [ssm-parameters](#ssm-parameters)
  - [aws-oidc-auth](#aws-oidc-auth)
  - [eks-ip-whitelist](#eks-ip-whitelist)
- [Workflow Integration](#workflow-integration)
- [Best Practices](#best-practices)

---

## Overview

Reusable composite actions standardize common operations across all OT (OpenTofu) deployment workflows. They:

- **Reduce duplication** - Common patterns are defined once and reused everywhere
- **Ensure consistency** - All workflows behave the same way
- **Simplify maintenance** - Updates are made in one place
- **Improve readability** - Workflows are shorter and focus on what, not how

### Directory Structure

```
.github/
├── actions/
│   ├── aws-oidc-auth/          # AWS OIDC authentication
│   │   └── action.yml
│   ├── eks-ip-whitelist/       # EKS IP whitelisting
│   │   └── action.yml
│   ├── opentofu-apply/         # Apply OpenTofu plan
│   │   └── action.yml
│   ├── opentofu-init/          # Initialize OpenTofu
│   │   └── action.yml
│   ├── opentofu-plan/          # Generate OpenTofu plan
│   │   └── action.yml
│   ├── setup-eks-access/       # Configure EKS kubectl access
│   │   └── action.yml
│   ├── setup-opentofu/         # Install OpenTofu CLI
│   │   └── action.yml
│   ├── ssm-parameters/         # Read SSM parameters
│   │   └── action.yml
│   └── validate-environment/   # Validate GitHub Environment
│       └── action.yml
└── workflows/
    └── ot_*.yml                # Deployment workflows
```

---

## Available Actions

### setup-opentofu

Installs and configures the OpenTofu CLI.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `version` | No | `1.10.6` | OpenTofu version to install |

**Outputs:**
| Name | Description |
|------|-------------|
| `version` | The installed OpenTofu version |

**Usage:**
```yaml
- name: Install OpenTofu
  uses: ./.github/actions/setup-opentofu
  with:
    version: '1.10.6'
```

---

### validate-environment

Validates that a GitHub Environment exists and is properly configured.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `environment` | Yes | - | Target environment name |
| `github-token` | Yes | - | GitHub token for API calls |
| `required-ssm-parameters` | No | `''` | Newline-separated list of required SSM parameters |
| `module-name` | No | `''` | Module name for context |

**Outputs:**
| Name | Description |
|------|-------------|
| `valid` | Whether the environment is valid |

**Usage:**
```yaml
- name: Validate Environment
  uses: ./.github/actions/validate-environment
  with:
    environment: ${{ inputs.environment }}
    github-token: ${{ secrets.GITHUB_TOKEN }}
    module-name: 'foundation'
    required-ssm-parameters: |
      /${{ inputs.environment }}/riai/network/vpc_id
      /${{ inputs.environment }}/riai/network/eks_subnet_ids
```

---

### opentofu-init

Initializes OpenTofu with S3 backend configuration.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `working-directory` | Yes | - | Directory containing Terraform files |
| `application-name` | Yes | - | Application name for state file |
| `environment` | Yes | - | Target environment name |
| `aws-account-type` | Yes | - | `sandbox` or `engineering` |
| `backend-bucket-sandbox` | Yes | - | S3 bucket for sandbox state |
| `backend-bucket-engineering` | Yes | - | S3 bucket for engineering state |
| `backend-region-sandbox` | No | `us-east-1` | Region for sandbox bucket |
| `backend-region-engineering` | No | `us-east-1` | Region for engineering bucket |
| `additional-args` | No | `''` | Additional init arguments |

**Outputs:**
| Name | Description |
|------|-------------|
| `initialized` | Whether initialization was successful |
| `state-key` | The state file key used |

**Usage:**
```yaml
- name: OpenTofu Init
  uses: ./.github/actions/opentofu-init
  with:
    working-directory: 'aws/foundation'
    application-name: 'eks'
    environment: ${{ inputs.environment }}
    aws-account-type: ${{ vars.AWS_ACCOUNT_TYPE }}
    backend-bucket-sandbox: ${{ vars.OT_BACKEND_BUCKET_SANDBOX }}
    backend-bucket-engineering: ${{ vars.OT_BACKEND_BUCKET_ENGINEERING }}
```

---

### opentofu-plan

Generates an OpenTofu execution plan.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `working-directory` | Yes | - | Directory containing Terraform files |
| `environment` | Yes | - | Target environment name |
| `environment-type` | Yes | - | Environment type (sandbox, development, etc.) |
| `aws-region` | Yes | - | AWS region |
| `client-id` | Yes | - | Client ID for resource naming |
| `product` | Yes | - | Product name for tagging |
| `owner` | Yes | - | Owner for tagging |
| `stage` | No | `plan` | Deployment stage (plan, apply, destroy) |
| `managed-by` | No | `''` | Managed by tag |
| `additional-vars` | No | `''` | Additional -var arguments |
| `additional-args` | No | `''` | Additional plan arguments |
| `plan-output-file` | No | `tfplan` | Output plan filename |

**Outputs:**
| Name | Description |
|------|-------------|
| `plan-file` | Path to the generated plan file |
| `tfvars-file` | The tfvars file used |

**Usage:**
```yaml
- name: OpenTofu Plan
  uses: ./.github/actions/opentofu-plan
  with:
    working-directory: 'aws/foundation'
    environment: ${{ inputs.environment }}
    environment-type: ${{ vars.ENVIRONMENT_TYPE }}
    aws-region: ${{ vars.AWS_REGION }}
    client-id: ${{ vars.CLIENT_ID }}
    product: ${{ vars.PRODUCT }}
    owner: ${{ vars.OWNER }}
    stage: ${{ inputs.stage }}
```

---

### opentofu-apply

Applies an OpenTofu execution plan.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `working-directory` | Yes | - | Directory containing Terraform files |
| `plan-file` | No | `tfplan` | Plan file to apply |
| `fix-provider-permissions` | No | `true` | Fix permissions after artifact download |

**Outputs:**
| Name | Description |
|------|-------------|
| `applied` | Whether apply was successful |

**Usage:**
```yaml
- name: OpenTofu Apply
  uses: ./.github/actions/opentofu-apply
  with:
    working-directory: 'aws/foundation'
    plan-file: 'tfplan'
```

---

### setup-eks-access

Configures kubectl access to an EKS cluster.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `environment` | Yes | - | Target environment name |
| `aws-region` | Yes | - | AWS region |
| `whitelist-runner-ip` | No | `true` | Add runner IP to EKS whitelist |
| `ssm-prefix` | No | `/{env}/riai` | SSM parameter prefix |

**Outputs:**
| Name | Description |
|------|-------------|
| `eks-cluster-name` | EKS cluster name from SSM |
| `eks-cluster-endpoint` | EKS cluster endpoint from SSM |
| `runner-ip` | The runner IP that was whitelisted |

**Usage:**
```yaml
- name: Setup EKS Access
  id: eks
  uses: ./.github/actions/setup-eks-access
  with:
    environment: ${{ inputs.environment }}
    aws-region: ${{ vars.AWS_REGION }}

- name: Use EKS Cluster
  run: echo "Cluster: ${{ steps.eks.outputs.eks-cluster-name }}"
```

---

### ssm-parameters

Retrieves multiple SSM parameters and exports them as outputs.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `environment` | Yes | - | Target environment name |
| `parameters` | Yes | - | Newline-separated parameter mappings |
| `fail-on-missing` | No | `true` | Fail if parameter not found |

**Usage:**
```yaml
- name: Read SSM Parameters
  id: ssm
  uses: ./.github/actions/ssm-parameters
  with:
    environment: ${{ inputs.environment }}
    parameters: |
      eks_cluster_name=/riai/eks/cluster_name
      aurora_endpoint=/riai/aurora/endpoint
      vpc_id=/riai/vpc/id

- name: Use Parameters
  run: |
    echo "Cluster: ${{ steps.ssm.outputs.eks_cluster_name }}"
    echo "Aurora: ${{ steps.ssm.outputs.aurora_endpoint }}"
```

---

### aws-oidc-auth

Authenticates with AWS using OIDC federation.

See [Security Model](security-model.md) for details.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `aws-account-id` | Yes | - | AWS Account ID |
| `aws-region` | Yes | `us-east-1` | AWS Region |
| `environment` | No | `''` | Environment for role name |
| `role-name` | No | `''` | Explicit role name |
| `role-session-name` | No | `''` | Session name for CloudTrail |
| `role-duration-seconds` | No | `3600` | Session duration |

---

### eks-ip-whitelist

Manages GitHub runner IP in EKS public access CIDR list.

**Inputs:**
| Name | Required | Default | Description |
|------|----------|---------|-------------|
| `action` | Yes | - | `add` or `remove` |
| `eks_cluster_name` | Yes | - | EKS cluster name |
| `aws_region` | Yes | - | AWS region |

---

## Workflow Integration

### Standard Workflow Pattern

```yaml
jobs:
  validate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Validate Environment
        uses: ./.github/actions/validate-environment
        with:
          environment: ${{ inputs.environment }}
          github-token: ${{ secrets.GITHUB_TOKEN }}

  plan:
    needs: validate
    runs-on: ubuntu-latest
    environment: ${{ inputs.environment }}
    steps:
      - uses: actions/checkout@v4
      
      - name: Setup OpenTofu
        uses: ./.github/actions/setup-opentofu
      
      - name: AWS Auth
        uses: ./.github/actions/aws-oidc-auth
        with:
          aws-account-id: ${{ vars.AWS_ACCOUNT_ID }}
          aws-region: ${{ vars.AWS_REGION }}
          environment: ${{ inputs.environment }}
      
      - name: OpenTofu Init
        uses: ./.github/actions/opentofu-init
        with:
          working-directory: 'aws/module'
          application-name: 'module'
          environment: ${{ inputs.environment }}
          aws-account-type: ${{ vars.AWS_ACCOUNT_TYPE }}
          backend-bucket-sandbox: ${{ vars.OT_BACKEND_BUCKET_SANDBOX }}
          backend-bucket-engineering: ${{ vars.OT_BACKEND_BUCKET_ENGINEERING }}
      
      - name: OpenTofu Plan
        uses: ./.github/actions/opentofu-plan
        with:
          working-directory: 'aws/module'
          environment: ${{ inputs.environment }}
          environment-type: ${{ vars.ENVIRONMENT_TYPE }}
          aws-region: ${{ vars.AWS_REGION }}
          client-id: ${{ vars.CLIENT_ID }}
          product: ${{ vars.PRODUCT }}
          owner: ${{ vars.OWNER }}
          stage: ${{ inputs.stage }}
```

---

## Best Practices

1. **Always use composite actions** for common operations
2. **Pass secrets via environment variables**, not inputs
3. **Use outputs** to chain action results
4. **Validate environments** before deployment operations
5. **Read configuration from SSM** to keep workflows DRY
6. **Use descriptive step names** for clear workflow logs

---

## Adding New Actions

When creating a new composite action:

1. Create directory under `.github/actions/{action-name}/`
2. Create `action.yml` with proper documentation header
3. Define clear inputs and outputs
4. Add to this documentation
5. Update existing workflows to use the action
