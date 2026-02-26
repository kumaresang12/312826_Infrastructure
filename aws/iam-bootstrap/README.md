# IAM Bootstrap Module

This standalone module creates the GitHub Actions OIDC authentication infrastructure required before deploying any other resources. It solves the "chicken-and-egg" problem where OIDC authentication is needed to deploy infrastructure, but the OIDC role itself is part of the infrastructure.

## Key Design Principles

1. **Account-Specific, Not Environment-Specific**: A single IAM role is created per AWS account that can deploy **multiple environments** (devops01, devops03, prod01, etc.)

2. **One-Time Manual Setup**: Run this module once per AWS account using temporary CLI credentials

3. **Zero Infrastructure Dependencies**: No dependencies on VPC, EKS, or any other resources

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           AWS Account                                        │
│                                                                             │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │                   GitHub OIDC Provider                               │   │
│  │           arn:aws:iam::123456789012:oidc-provider/...               │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                                    ▼                                        │
│  ┌─────────────────────────────────────────────────────────────────────┐   │
│  │              IAM Role: github-actions-deploy                         │   │
│  │         arn:aws:iam::123456789012:role/github-actions-deploy        │   │
│  │                                                                      │   │
│  │  Trust Policy:                                                       │   │
│  │  ✓ repo:my-org/my-repo:environment:devops01                         │   │
│  │  ✓ repo:my-org/my-repo:environment:devops03                         │   │
│  │  ✓ repo:my-org/my-repo:environment:prod01                           │   │
│  │  ✓ (or all environments if not restricted)                          │   │
│  │                                                                      │   │
│  │  Permissions: EKS, SSM, ECR, RDS, EFS, IAM, VPC, S3, KMS, etc.      │   │
│  └─────────────────────────────────────────────────────────────────────┘   │
│                                    │                                        │
│                    Used by all environments:                                │
│           ┌────────────┬────────────┬────────────┐                         │
│           ▼            ▼            ▼            ▼                         │
│      [devops01]   [devops03]   [dev01]     [prod01]                       │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Quick Start

There are two ways to run the IAM bootstrap:
1. **GitHub Actions Pipeline** (Recommended) - Uses pre-configured repository secrets
2. **Manual CLI** - Uses local AWS credentials

---

### Option A: GitHub Actions Pipeline (Recommended)

The repository includes a workflow that automates the bootstrap process using pre-configured access keys stored as repository secrets.

#### Prerequisites

Repository secrets must be configured:
- `AWS_SANDBOX_ACCESS_KEY_ID` / `AWS_SANDBOX_SECRET_ACCESS_KEY`
- `AWS_ENGINEERING_ACCESS_KEY_ID` / `AWS_ENGINEERING_SECRET_ACCESS_KEY`

#### Step 1: Run the Pipeline

1. Go to **Actions** → **OT IAM Bootstrap**
2. Click **Run workflow**
3. Select the target account: `SANDBOX` or `ENGINEERING`
4. Select stage: `plan` (review first) or `apply`
5. Click **Run workflow**

```bash
# Or use GitHub CLI
gh workflow run ot_iam_bootstrap.yml -f account=SANDBOX -f stage=plan

# After reviewing the plan, apply
gh workflow run ot_iam_bootstrap.yml -f account=SANDBOX -f stage=apply
```

#### Step 2: Verify in Workflow Output

The workflow will display the role ARN and next steps upon successful completion.

#### Step 3: (Optional) Rotate Access Keys

After OIDC is working, consider rotating or removing the static access keys from repository secrets since they're no longer needed for normal operations.

---

### Option B: Manual CLI Execution

Use this method if you prefer to run Terraform locally or for accounts without pre-configured secrets.

#### Prerequisites

1. AWS CLI configured with administrative credentials (temporary, for bootstrap only)
2. Terraform or OpenTofu installed
3. Access to the target AWS account

#### Step 1: Configure Variables

Create a `terraform.tfvars` file:

```hcl
# Required: GitHub repository information
github_org  = "your-organization"
github_repo = "your-infrastructure-repo"

# Optional: Restrict to specific environments (recommended for production accounts)
allowed_environments = ["devops01", "devops03", "dev01", "prod01"]

# Optional: Restrict to specific branches
allowed_branches = ["main"]

# Optional: Restrict to specific branches
allowed_branches = ["main"]

# Optional: Restrict to specific tags
allowed_tags = ["v*"]

# Required: Terraform state bucket(s) in this account
terraform_state_buckets = ["your-terraform-state-bucket"]

# Optional: DynamoDB table for state locking
terraform_state_dynamodb_tables = ["terraform-state-lock"]

# Optional: SSM parameter prefixes for all environments
ssm_parameter_prefixes = [
  "/devops01/riai",
  "/devops03/riai",
  "/dev01/riai",
  "/prod01/riai"
]

# Tags
tags = {
  Project     = "RIAI"
  ManagedBy   = "Terraform"
  Purpose     = "GitHub Actions OIDC"
}
```

#### Step 2: Initialize and Apply

```bash
# Navigate to the bootstrap module
cd aws/iam-bootstrap

# Initialize Terraform
terraform init

# Review the plan
terraform plan -var-file=terraform.tfvars

# Apply (creates the OIDC provider and IAM role)
terraform apply -var-file=terraform.tfvars
```

---

### Post-Bootstrap: Configure GitHub Repository

After applying (via pipeline or CLI), configure each GitHub environment with:

| Variable | Description | Example |
|----------|-------------|---------|
| `AWS_ACCOUNT_ID` | AWS Account ID | `123456789012` |
| `AWS_REGION` | AWS Region | `us-east-1` |
| `AWS_ROLE_NAME` | IAM Role Name | `github-actions-deploy` |

The `aws-oidc-auth` action will automatically derive the role ARN:
```
arn:aws:iam::${AWS_ACCOUNT_ID}:role/${AWS_ROLE_NAME}
```

### Step 4: Verify Authentication

Run the OIDC validation workflow to confirm everything works:

```bash
# Trigger the validation workflow
gh workflow run test_oidc_validation.yml -f environment=devops03
```

## Usage Examples

### Sandbox Account (Multiple Environments)

```hcl
# terraform.tfvars for sandbox account (787673060237)

github_org  = "my-org"
github_repo = "312826_Infrastructure"

# Allow all sandbox environments
allowed_environments = ["devops01", "devops03", "devops11"]

# Sandbox: allow all branches for flexibility
allowed_branches = []

# Allow tag-based deployments for releases
allowed_tags = ["*"]

terraform_state_buckets         = ["s3-c4a-terraform-remote-state"]
terraform_state_dynamodb_tables = []

ssm_parameter_prefixes = [
  "/devops01/riai",
  "/devops03/riai",
  "/devops11/riai"
]

tags = {
  Project     = "RIAI"
  Environment = "sandbox"
  AccountType = "sandbox"
}
```

### Production Account (Restricted Access)

```hcl
# terraform.tfvars for production account

github_org  = "my-org"
github_repo = "312826_Infrastructure"

# Only allow production environment
allowed_environments = ["prod01"]

# Production: only main branch
allowed_branches = ["main"]

# Production: only allow v* tags for releases
allowed_tags = ["v*"]

terraform_state_buckets         = ["prod-terraform-state-bucket"]
terraform_state_dynamodb_tables = ["terraform-state-lock"]

ssm_parameter_prefixes = ["/prod01/riai"]

tags = {
  Project     = "RIAI"
  Environment = "production"
  AccountType = "production"
}
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `role_name` | Name of the IAM role | `string` | `"github-actions-deploy"` | no |
| `github_org` | GitHub organization name | `string` | n/a | **yes** |
| `github_repo` | GitHub repository name | `string` | n/a | **yes** |
| `allowed_environments` | GitHub environments allowed to assume role | `list(string)` | `[]` | no |
| `allowed_branches` | Branches allowed to assume role | `list(string)` | `[]` | no |
| `allowed_tags` | Tag patterns allowed to assume role (e.g., `["v*", "release-*"]`) | `list(string)` | `[]` | no |
| `additional_repos` | Additional repositories that can assume the role | `list(object)` | `[]` | no |
| `create_oidc_provider` | Create the OIDC provider | `bool` | `true` | no |
| `max_session_duration` | Max session duration (seconds) | `number` | `3600` | no |
| `terraform_state_buckets` | S3 buckets for Terraform state | `list(string)` | `[]` | no |
| `terraform_state_dynamodb_tables` | DynamoDB tables for state locking | `list(string)` | `[]` | no |
| `ssm_parameter_prefixes` | SSM parameter path prefixes | `list(string)` | `[]` | no |
| `enable_eks_access` | Enable EKS permissions | `bool` | `true` | no |
| `enable_ssm_access` | Enable SSM permissions | `bool` | `true` | no |
| `enable_ecr_access` | Enable ECR permissions | `bool` | `true` | no |
| `enable_iam_access` | Enable IAM permissions | `bool` | `true` | no |
| `enable_vpc_access` | Enable VPC permissions | `bool` | `true` | no |
| `enable_rds_access` | Enable RDS/Aurora permissions | `bool` | `true` | no |
| `enable_efs_access` | Enable EFS permissions | `bool` | `true` | no |
| `enable_secrets_manager_access` | Enable Secrets Manager | `bool` | `true` | no |
| `enable_kms_access` | Enable KMS permissions | `bool` | `true` | no |
| `enable_cloudwatch_logs_access` | Enable CloudWatch Logs | `bool` | `true` | no |
| `enable_route53_access` | Enable Route 53 | `bool` | `true` | no |
| `enable_acm_access` | Enable ACM | `bool` | `true` | no |
| `enable_elb_access` | Enable ELB | `bool` | `true` | no |
| `enable_autoscaling_access` | Enable Auto Scaling | `bool` | `true` | no |
| `enable_ec2_launch_template_access` | Enable EC2 Launch Templates | `bool` | `true` | no |
| `tags` | Tags for all resources | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| `role_arn` | Full ARN of the IAM role |
| `role_name` | Name of the IAM role |
| `aws_account_id` | AWS Account ID for GitHub environment config |
| `aws_region` | AWS Region |
| `oidc_provider_arn` | ARN of the OIDC provider |
| `github_actions_config` | Complete config for GitHub Actions setup |
| `enabled_policies` | Summary of enabled policies |
| `next_steps` | Instructions for completing setup |

## State Management

**Important**: The bootstrap module's state should be stored securely but separately from the infrastructure it enables.

Options:
1. **Local state with backup**: Store state locally and back up to a secure location
2. **S3 with CLI credentials**: Use the same state bucket but access with CLI credentials
3. **Terraform Cloud/Enterprise**: Managed state solution

Example backend configuration:

```hcl
terraform {
  backend "s3" {
    bucket         = "your-terraform-state-bucket"
    key            = "bootstrap/iam-oidc/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}
```

## Troubleshooting

### Error: Role Does Not Exist

If you see "Role does not exist" errors in workflows:
1. Verify the bootstrap was applied successfully
2. Check `AWS_ACCOUNT_ID` matches the account where bootstrap was run
3. Verify `AWS_ROLE_NAME` matches the `role_name` variable

### Error: Not Authorized to Perform AssumeRoleWithWebIdentity

1. Check that the GitHub environment name matches `allowed_environments`
2. Verify the branch is in `allowed_branches` (if restricted)
3. Confirm the repository matches `github_org/github_repo`

### Error: OIDC Provider Already Exists

Set `create_oidc_provider = false` if the provider already exists in the account.

## Security Considerations

1. **Least Privilege**: Disable unused permission sets (e.g., `enable_rds_access = false`)
2. **Environment Restrictions**: Use `allowed_environments` to limit access
3. **Branch Restrictions**: Use `allowed_branches = ["main"]` for production
4. **Audit Trail**: All role assumptions are logged in CloudTrail
5. **Session Duration**: Keep `max_session_duration` at 3600 for security

## Related Documentation

- [AWS Access Security Model](../../.github/docs/security-model.md)
- [GitHub Environment Setup Guide](../../.github/docs/github-environment-setup.md)
- [AWS ARN Derivation Pattern](../../.github/docs/aws-arn-derivation.md)
- [aws-oidc-auth Action](../../.github/actions/aws-oidc-auth/action.yml)
