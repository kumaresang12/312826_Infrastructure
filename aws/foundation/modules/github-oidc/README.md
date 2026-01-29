# GitHub OIDC IAM Role Module

This Terraform module creates an IAM role that can be assumed by GitHub Actions using OpenID Connect (OIDC) federation. This approach eliminates the need for long-term AWS credentials (access keys) and follows AWS security best practices.

## Quick Links

- **[AWS Access Security Model](../../../../.github/docs/security-model.md)** - Security architecture, monitoring, and best practices
- **[GitHub Environment Setup Guide](../../../../.github/docs/github-environment-setup.md)** - Configure GitHub repository environments
- **[AWS ARN Derivation Pattern](../../../../.github/docs/aws-arn-derivation.md)** - How role ARNs are derived
- **[aws-oidc-auth Action](../../../../.github/actions/aws-oidc-auth/action.yml)** - Composite action for authentication

## Overview

GitHub Actions can authenticate with AWS using OIDC, which provides:

- **No long-term credentials**: Eliminates the need for AWS access keys stored as secrets
- **Short-lived tokens**: Temporary credentials that automatically expire
- **Fine-grained access control**: Restrict access by repository, branch, or environment
- **Audit trail**: All role assumptions are logged in CloudTrail

## Architecture

```
┌─────────────────────┐     OIDC Token      ┌─────────────────────┐
│   GitHub Actions    │ ─────────────────── │  GitHub OIDC        │
│   Workflow          │                      │  Provider (IdP)     │
└─────────────────────┘                      └─────────────────────┘
           │                                            │
           │ AssumeRoleWithWebIdentity                  │
           │                                            │
           ▼                                            ▼
┌─────────────────────────────────────────────────────────────────┐
│                         AWS IAM                                  │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │  IAM Role: github-actions-<environment>-deploy            │  │
│  │                                                           │  │
│  │  Trust Policy:                                            │  │
│  │  - Federated: arn:aws:iam::<account>:oidc-provider/...   │  │
│  │  - Condition: sub matches repo/branch/environment        │  │
│  │                                                           │  │
│  │  Permissions:                                             │  │
│  │  - Terraform state (S3 + DynamoDB)                       │  │
│  │  - EKS cluster access                                    │  │
│  │  - SSM Parameter Store                                   │  │
│  │  - ECR (optional)                                        │  │
│  │  - S3 buckets (optional)                                 │  │
│  └──────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘
```

## Usage

### Basic Example

```hcl
module "github_oidc" {
  source = "./modules/github-oidc"

  role_name   = "github-actions-devops03-deploy"
  github_org  = "my-organization"
  github_repo = "my-infrastructure-repo"

  # Restrict to specific environments
  allowed_environments = ["devops03"]

  # Enable required permissions
  enable_terraform_state_access = true
  terraform_state_bucket        = "my-terraform-state-bucket"
  
  enable_eks_access = true
  enable_ssm_access = true
  ssm_parameter_prefix = "/devops03/riai"

  tags = {
    Environment = "devops03"
    ManagedBy   = "Terraform"
  }
}
```

### Multiple Environments

```hcl
# Create a role for each environment
locals {
  environments = ["devops01", "devops03", "prod01"]
}

module "github_oidc" {
  for_each = toset(local.environments)
  source   = "./modules/github-oidc"

  role_name   = "github-actions-${each.value}-deploy"
  github_org  = "my-organization"
  github_repo = "my-infrastructure-repo"

  allowed_environments = [each.value]

  # Use existing OIDC provider (only create once per account)
  create_oidc_provider = each.value == "devops01"
  oidc_provider_arn    = each.value == "devops01" ? "" : module.github_oidc["devops01"].oidc_provider_arn

  enable_terraform_state_access = true
  terraform_state_bucket        = "my-terraform-state-bucket"
  
  enable_ssm_access    = true
  ssm_parameter_prefix = "/${each.value}/riai"

  tags = {
    Environment = each.value
    ManagedBy   = "Terraform"
  }
}
```

### Using in GitHub Actions Workflow

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: devops03
    permissions:
      id-token: write  # Required for OIDC
      contents: read

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Configure AWS Credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::123456789012:role/github-actions-devops03-deploy
          role-session-name: GitHubActions-${{ github.run_id }}
          aws-region: us-east-1

      - name: Verify AWS Access
        run: aws sts get-caller-identity
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `role_name` | Name of the IAM role to create | `string` | n/a | yes |
| `github_org` | GitHub organization name | `string` | n/a | yes |
| `github_repo` | GitHub repository name | `string` | n/a | yes |
| `allowed_branches` | List of branch names allowed to assume the role | `list(string)` | `[]` | no |
| `allowed_environments` | List of GitHub environment names allowed to assume the role | `list(string)` | `[]` | no |
| `create_oidc_provider` | Whether to create the GitHub OIDC provider | `bool` | `true` | no |
| `oidc_provider_arn` | ARN of existing GitHub OIDC provider | `string` | `""` | no |
| `max_session_duration` | Maximum session duration in seconds | `number` | `3600` | no |
| `managed_policy_arns` | List of IAM managed policy ARNs to attach | `list(string)` | `[]` | no |
| `inline_policies` | Map of inline policy names to policy documents | `map(string)` | `{}` | no |
| `enable_terraform_state_access` | Enable Terraform state backend permissions | `bool` | `true` | no |
| `terraform_state_bucket` | S3 bucket name for Terraform state | `string` | `""` | no |
| `terraform_state_dynamodb_table` | DynamoDB table for state locking | `string` | `""` | no |
| `enable_eks_access` | Enable EKS cluster management permissions | `bool` | `true` | no |
| `enable_ssm_access` | Enable SSM Parameter Store permissions | `bool` | `true` | no |
| `ssm_parameter_prefix` | SSM parameter path prefix | `string` | `""` | no |
| `enable_ecr_access` | Enable ECR permissions | `bool` | `false` | no |
| `enable_s3_access` | Enable S3 bucket permissions | `bool` | `false` | no |
| `s3_bucket_arns` | List of S3 bucket ARNs to grant access | `list(string)` | `[]` | no |
| `tags` | Tags to apply to all resources | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `role_arn` | ARN of the IAM role for GitHub Actions |
| `role_name` | Name of the IAM role |
| `role_id` | ID of the IAM role |
| `aws_account_id` | AWS Account ID for ARN derivation |
| `aws_region` | AWS Region where the role is created |
| `aws_partition` | AWS Partition (aws, aws-cn, aws-us-gov) |
| `role_arn_pattern` | Derived role ARN using pattern |
| `oidc_provider_arn` | ARN of the GitHub OIDC provider |
| `oidc_provider_url` | URL of the GitHub OIDC provider |
| `github_actions_config` | Complete configuration for GitHub Actions |

### ARN Derivation

The module supports dynamic ARN derivation using the pattern:

```
arn:aws:iam::${ACCOUNT_ID}:role/${RoleName}
```

This enables GitHub Actions workflows to construct the role ARN from just the AWS Account ID:

```yaml
# In workflow, derive ARN from Account ID
- uses: ./.github/actions/aws-oidc-auth
  with:
    aws-account-id: ${{ vars.AWS_ACCOUNT_ID }}
    aws-region: ${{ vars.AWS_REGION }}
    environment: devops03  # Derives: github-actions-devops03-deploy
```

See `.github/docs/aws-arn-derivation.md` for complete documentation.

## Security Considerations

### OIDC Subject Claims

The module supports restricting access based on GitHub OIDC subject claims:

- **By Branch**: `repo:org/repo:ref:refs/heads/main`
- **By Environment**: `repo:org/repo:environment:production`
- **By Tag**: `repo:org/repo:ref:refs/tags/v1.0.0`

If neither `allowed_branches` nor `allowed_environments` is specified, the role can be assumed from any branch or environment in the repository (using wildcard `repo:org/repo:*`).

### Least Privilege

The module implements least-privilege permissions through separate toggleable permission sets:

1. **Terraform State Access**: S3 and DynamoDB for state management
2. **EKS Access**: Cluster management and kubectl access
3. **SSM Access**: Parameter Store for configuration
4. **ECR Access**: Container registry for image push/pull
5. **S3 Access**: Bucket access for artifacts

Enable only what's needed for your workflow.

### OIDC Provider

Only one GitHub OIDC provider is needed per AWS account. When creating roles for multiple environments:

1. Set `create_oidc_provider = true` for the first role
2. Set `create_oidc_provider = false` and pass the `oidc_provider_arn` for subsequent roles

## Migration from Long-term Credentials

To migrate from access keys to OIDC:

1. **Deploy the module** to create the IAM role
2. **Update GitHub workflow** to use `role-to-assume` instead of access keys
3. **Test thoroughly** in a non-production environment
4. **Remove old secrets** (`AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`)
5. **Deactivate and delete** the old IAM user access keys

## Troubleshooting

### Common Issues

1. **"Not authorized to perform: sts:AssumeRoleWithWebIdentity"**
   - Verify the `allowed_branches` or `allowed_environments` match your workflow
   - Check the trust policy conditions in IAM console

2. **"No OpenIDConnect provider found"**
   - Ensure `create_oidc_provider = true` or provide valid `oidc_provider_arn`

3. **"Invalid identity token"**
   - Ensure `permissions: id-token: write` is set in the workflow
   - Verify the workflow is running in the correct environment

## Related Resources

- [AWS: Configure OpenID Connect in GitHub Actions](https://docs.github.com/en/actions/deployment/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services)
- [AWS: IAM Roles for GitHub Actions](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_providers_create_oidc.html)
- [GitHub: About security hardening with OIDC](https://docs.github.com/en/actions/deployment/security-hardening-your-deployments/about-security-hardening-with-openid-connect)
