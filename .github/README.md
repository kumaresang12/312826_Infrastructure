# GitHub Actions & CI/CD Configuration

This directory contains GitHub Actions workflows, reusable composite actions, and related documentation for the infrastructure deployment pipelines.

## Directory Structure

```
.github/
├── actions/                    # Reusable composite actions
│   ├── aws-oidc-auth/         # AWS OIDC authentication action
│   └── eks-ip-whitelist/      # EKS IP whitelisting action
├── docs/                       # Documentation
│   ├── aws-arn-derivation.md  # IAM role ARN derivation pattern
│   ├── github-environment-setup.md  # Environment setup guide
│   └── security-model.md      # Security architecture and best practices
├── variables/                  # Environment-specific variable files
│   ├── dev01.yml
│   └── devops11.yml
└── workflows/                  # GitHub Actions workflows
    ├── ot_foundation_aws_deployment.yml
    ├── ot_aurora_aws_deployment.yml
    ├── ot_keycloak_aws_deployment.yml
    ├── ot_temporal_aws_deployment.yml
    ├── ot_milvus_aws_deployment.yml
    └── ot_opa_aws_deployment.yml
```

## Quick Start

### 1. Set Up a New Environment

Before running any workflow, configure the GitHub environment:

📖 **[GitHub Environment Setup Guide](docs/github-environment-setup.md)**

This guide covers:
- Creating GitHub environments
- Required environment variables (`AWS_ACCOUNT_ID`, `AWS_REGION`, etc.)
- Protection rules for production
- Verification steps

### 2. Understand AWS Authentication

All workflows use OIDC (OpenID Connect) for secure AWS authentication:

📖 **[AWS ARN Derivation Pattern](docs/aws-arn-derivation.md)**

Key points:
- No long-term credentials (no access keys)
- Role ARN derived from: `arn:aws:iam::${AWS_ACCOUNT_ID}:role/github-actions-${env}-deploy`
- Requires `permissions: id-token: write` in workflows

### 3. Review Security Model

Understand the security architecture, monitoring, and best practices:

📖 **[AWS Access Security Model](docs/security-model.md)**

Covers:
- OIDC authentication flow and token claims
- Least privilege permission implementation
- CloudTrail monitoring and auditing
- Incident response procedures

### 4. Run a Workflow

Workflows can be triggered manually via GitHub Actions UI:

1. Navigate to **Actions** tab
2. Select the workflow (e.g., "OT Foundation")
3. Click **Run workflow**
4. Select environment and stage (plan/apply/destroy)

## Workflows

| Workflow | Description | Depends On |
|----------|-------------|------------|
| `ot_foundation_aws_deployment.yml` | EKS cluster, EFS, ALB | Network (external) |
| `ot_aurora_aws_deployment.yml` | Aurora PostgreSQL database | Foundation |
| `ot_keycloak_aws_deployment.yml` | Keycloak identity management | Foundation, Aurora |
| `ot_temporal_aws_deployment.yml` | Temporal workflow engine | Foundation, Aurora, Keycloak |
| `ot_milvus_aws_deployment.yml` | Milvus vector database | Foundation |
| `ot_opa_aws_deployment.yml` | Open Policy Agent | Foundation |

## Reusable Actions

### aws-oidc-auth

Authenticates with AWS using OIDC federation.

```yaml
- name: Configure AWS Credentials
  uses: ./.github/actions/aws-oidc-auth
  with:
    aws-account-id: ${{ vars.AWS_ACCOUNT_ID }}
    aws-region: ${{ vars.AWS_REGION }}
    environment: ${{ inputs.environment }}
```

See [action.yml](actions/aws-oidc-auth/action.yml) for all inputs.

## Environment Variables Reference

Each GitHub environment must have these variables:

| Variable | Required | Description |
|----------|----------|-------------|
| `AWS_ACCOUNT_ID` | ✅ | 12-digit AWS Account ID |
| `AWS_REGION` | ✅ | AWS Region (e.g., `us-east-1`) |
| `AWS_ACCOUNT_TYPE` | ✅ | `sandbox`, `engineering`, or `production` |
| `ENVIRONMENT_TYPE` | ✅ | `sandbox`, `development`, `test`, `performance`, `production` |
| `CLIENT_ID` | ✅ | Project identifier (e.g., `riai`) |
| `PRODUCT` | ✅ | Product name for tagging |
| `OWNER` | ✅ | Team owning the environment |

## Related Documentation

- [AWS Access Security Model](docs/security-model.md)
- [GitHub OIDC IAM Role Module](../aws/foundation/modules/github-oidc/README.md)
- [Foundation Module](../aws/foundation/README.md)
- [Keycloak Module](../aws/keycloak/README.md)
- [Temporal Module](../aws/temporal/README.md)
