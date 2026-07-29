# =============================================================================
# IAM Bootstrap Module - Variables
# =============================================================================
# Configuration variables for GitHub Actions OIDC authentication.
# This module is ACCOUNT-SPECIFIC and environment-independent.
#
# Simplified approach: Branch/environment restrictions are automatically
# determined by the account_type, following the CI/CD strategy:
#
#   Account Type    | Branches Allowed             | Environments
#   ----------------|------------------------------|---------------------------
#   production      | main only                    | prod01
#   staging         | main, release/*              | uat, demo, performance
#   engineering     | main, release/*, dev         | dev01, test
#   sandbox         | all branches                 | devops*
#
# =============================================================================

# =============================================================================
# Account Configuration
# =============================================================================

variable "account_type" {
  description = <<-EOT
    Type of AWS account, determines branch and environment restrictions.
    
    Values:
    - production:  Branch 'main' only, deploys to prod01
    - staging:     Branches 'main' and 'release/*', deploys to uat/demo/performance
    - engineering: Branches 'main', 'release/*', and 'dev', deploys to dev01/test
    - sandbox:     All branches allowed, deploys to devops* environments
    - adobe:       Adobe-specific account
    - adgp:        ADGP-specific account
    - sap:         SAP-specific account, deploys to the 'sap' environment
    - oracle:      Oracle-specific account, deploys to the 'oracle' environment
    - pega:        Pega-specific account, deploys to the 'pega' environment
    - myisp:       MyISP-specific account, deploys to the 'myisp' environment
    - banking:     Banking-specific account, deploys to the 'banking' environment
    - fde:         NA FDE Team account, deploys to the 'fdedmo01' environment
  EOT
  type        = string

  validation {
    condition     = contains(["production", "staging", "engineering", "sandbox", "adobe", "adgp", "sap", "oracle", "pega", "myisp", "banking", "fde"], var.account_type)
    error_message = "Account type must be one of: production, staging, engineering, sandbox, adobe, adgp, sap, oracle, pega, myisp, banking, fde."
  }
}

# =============================================================================
# Role Configuration
# =============================================================================

variable "role_name" {
  description = "Name of the IAM role for GitHub Actions. Account-level role, not environment-specific."
  type        = string
  default     = "github-actions-deploy"
}

variable "max_session_duration" {
  description = "Maximum session duration in seconds (min: 3600, max: 43200)"
  type        = number
  default     = 3600

  validation {
    condition     = var.max_session_duration >= 3600 && var.max_session_duration <= 43200
    error_message = "Max session duration must be between 3600 (1 hour) and 43200 (12 hours) seconds."
  }
}

# =============================================================================
# GitHub Repository Configuration
# =============================================================================

variable "github_org" {
  description = "GitHub organization name (e.g., 'my-org')"
  type        = string

  validation {
    condition     = length(var.github_org) > 0
    error_message = "GitHub organization name is required."
  }
}

variable "repo_pattern" {
  description = <<-EOT
    Repository name pattern for repos that can assume this role.
    Supports wildcards (*) to match multiple repositories.
    
    Examples:
    - "312826_*"        - All repos starting with 312826_
    - "*"               - All repos in the organization (use with caution)
    - "my-specific-repo" - Single specific repo (no wildcard)
    
    Using wildcards dramatically reduces the trust policy size,
    avoiding the 2048 character limit on IAM trust policies.
  EOT
  type        = string

  validation {
    condition     = length(var.repo_pattern) > 0
    error_message = "Repository pattern is required."
  }
}

variable "build_only_repos" {
  description = <<-EOT
    List of specific repositories that can run build/CI workflows WITHOUT
    requiring a GitHub Environment binding. These repos can authenticate
    using branch-based OIDC subjects (refs/heads/*) instead of environment subjects.
    
    Use case: Build pipelines that push to ECR, run tests, etc. that are
    not tied to a specific deployment environment.
    
    Example: ["312826_Infrastructure"] allows the Infrastructure repo to run
    workflows on allowed branches without an environment binding.
    
    SECURITY NOTE: This is less restrictive than environment-based auth.
    Only add repos that legitimately need to run non-deployment workflows.
  EOT
  type        = list(string)
  default     = []
}

variable "build_only_branches" {
  description = <<-EOT
    Branches allowed for build-only workflows (used with build_only_repos).
    These branches can authenticate without a GitHub Environment.
    Supports wildcards (e.g., "feat/*" matches all feature branches).
    
    Default: ["main", "dev", "feat/*"] - allows CI/CD pipeline branches
  EOT
  type        = list(string)
  default     = ["main", "dev", "feat/*"]
}

# =============================================================================
# OIDC Provider Configuration
# =============================================================================

variable "create_oidc_provider" {
  description = "Whether to create the GitHub OIDC provider. Set to false if it already exists in the account."
  type        = bool
  default     = true
}

# =============================================================================
# Permission Configuration - Terraform State
# =============================================================================

variable "enable_terraform_state_access" {
  description = "Enable permissions for Terraform state backend (S3 + DynamoDB)"
  type        = bool
  default     = true
}

variable "terraform_state_buckets" {
  description = "List of S3 bucket names for Terraform state storage"
  type        = list(string)
  default     = []
}

variable "terraform_state_dynamodb_tables" {
  description = "List of DynamoDB table names for Terraform state locking"
  type        = list(string)
  default     = []
}

# =============================================================================
# Permission Configuration - AWS Services
# =============================================================================

variable "enable_eks_access" {
  description = "Enable permissions for EKS cluster management AND ECS (clusters, services, task definitions, tasks). The two are bundled into a single managed policy to conserve the managed-policy quota; ECS is needed by the canvas codegen-apps pipeline."
  type        = bool
  default     = true
}

variable "enable_ssm_access" {
  description = "Enable permissions for SSM Parameter Store access"
  type        = bool
  default     = true
}

variable "ssm_parameter_prefixes" {
  description = "List of SSM parameter path prefixes to allow access (e.g., ['/devops01/riai', '/devops18/riai', '/prod01/riai'])"
  type        = list(string)
  default     = []
}

variable "enable_ecr_access" {
  description = "Enable permissions for ECR container registry"
  type        = bool
  default     = true
}

variable "enable_s3_access" {
  description = "Enable permissions for S3 bucket access (for artifacts, backups)"
  type        = bool
  default     = false
}

variable "s3_bucket_arns" {
  description = "List of S3 bucket ARNs to grant access (required if enable_s3_access is true)"
  type        = list(string)
  default     = []
}

variable "enable_iam_access" {
  description = "Enable permissions for IAM role/policy management (required for IRSA)"
  type        = bool
  default     = true
}

variable "enable_vpc_access" {
  description = "Enable permissions for VPC and security group management"
  type        = bool
  default     = true
}

variable "enable_rds_access" {
  description = "Enable permissions for RDS/Aurora database management"
  type        = bool
  default     = true
}

variable "enable_efs_access" {
  description = "Enable permissions for EFS file system management"
  type        = bool
  default     = true
}

variable "enable_secrets_manager_access" {
  description = "Enable permissions for Secrets Manager"
  type        = bool
  default     = true
}

variable "enable_kms_access" {
  description = "Enable permissions for KMS key management"
  type        = bool
  default     = true
}

variable "enable_neptune_graph_access" {
  description = "Enable permissions for Neptune Analytics Graph management"
  type        = bool
  default     = true
}

variable "enable_cloudwatch_logs_access" {
  description = "Enable permissions for CloudWatch Logs management (includes PutMetricFilter)"
  type        = bool
  default     = true
}

variable "enable_sns_access" {
  description = "Enable permissions for SNS topic management (required for CloudWatch alarm notifications)"
  type        = bool
  default     = false
}

variable "enable_cloudwatch_alarms_access" {
  description = "Enable permissions for CloudWatch alarms and dashboards management"
  type        = bool
  default     = false
}

variable "enable_route53_access" {
  description = "Enable permissions for Route 53 DNS management"
  type        = bool
  default     = true
}

variable "enable_acm_access" {
  description = "Enable permissions for ACM certificate management"
  type        = bool
  default     = true
}

variable "enable_elb_access" {
  description = "Enable permissions for Elastic Load Balancing management"
  type        = bool
  default     = true
}

variable "enable_waf_access" {
  description = "Enable permissions for WAFv2 Web ACL management"
  type        = bool
  default     = true
}


variable "enable_autoscaling_access" {
  description = "Enable permissions for Auto Scaling management"
  type        = bool
  default     = true
}

variable "enable_ec2_launch_template_access" {
  description = "Enable permissions for EC2 Launch Template management (required for EKS node groups)"
  type        = bool
  default     = true
}

variable "enable_network_access" {
  description = "Enable permissions for network infrastructure (CloudFormation, Transit Gateway, VPC management)"
  type        = bool
  default     = true
}

# =============================================================================
# Permission Configuration - CodeArtifact (npm and PyPI Registries)
# =============================================================================

variable "enable_codeartifact_read_access" {
  description = "Enable permissions for authenticating and installing npm and Python (PyPI) packages from CodeArtifact. Enable for any account whose build workflows run 'npm install' or 'pip install' with internal packages."
  type        = bool
  default     = false
}

variable "enable_codeartifact_publish_access" {
  description = "Enable permissions for publishing npm and Python (PyPI) packages to CodeArtifact. Only needed for library/shared-component repos — not for application repos that only consume packages."
  type        = bool
  default     = false
}

variable "codeartifact_domain_name" {
  description = "CodeArtifact domain name. Used to scope the GetAuthorizationToken permission."
  type        = string
  default     = "riai"
}

variable "codeartifact_repository_name" {
  description = "CodeArtifact npm repository name. Used to scope package read/publish permissions."
  type        = string
  default     = "npm-internal"
}

variable "codeartifact_pypi_repository_name" {
  description = "CodeArtifact PyPI repository name. Used to scope Python package read/publish permissions."
  type        = string
  default     = "pypi-internal"
}

variable "codeartifact_domain_owner" {
  description = "AWS account ID that owns the CodeArtifact domain. Defaults to the current account. Set this when the domain lives in a separate master/artifact account."
  type        = string
  default     = null
}

# =============================================================================
# Custom Policies
# =============================================================================

variable "managed_policy_arns" {
  description = "List of IAM managed policy ARNs to attach to the role"
  type        = list(string)
  default     = []
}

variable "inline_policies" {
  description = "Map of inline policy names to policy JSON documents"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Tags
# =============================================================================

variable "tags" {
  description = "Tags to apply to all resources created by this module"
  type        = map(string)
  default     = {}
}
