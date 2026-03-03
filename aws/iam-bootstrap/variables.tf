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
  EOT
  type        = string

  validation {
    condition     = contains(["production", "staging", "engineering", "sandbox"], var.account_type)
    error_message = "Account type must be one of: production, staging, engineering, sandbox."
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

variable "container_repo" {
  description = <<-EOT
    Infrastructure/container repository name (this repo).
    Has full deployment permissions including all environments and tags.
    Branch restrictions are determined by account_type.
    Example: "312826_Infrastructure"
  EOT
  type        = string

  validation {
    condition     = length(var.container_repo) > 0
    error_message = "Container repository name is required."
  }
}

variable "application_repos" {
  description = <<-EOT
    List of application repository names that can assume this role.
    These repos get the same branch/environment permissions as the container repo,
    determined by the account_type.
    
    Example:
    application_repos = [
      "312826_architecture-security-poc",
      "312826_Reinvention.AI",
      "312826_Canvas"
    ]
  EOT
  type        = list(string)
  default     = []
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
  description = "Enable permissions for EKS cluster management"
  type        = bool
  default     = true
}

variable "enable_ssm_access" {
  description = "Enable permissions for SSM Parameter Store access"
  type        = bool
  default     = true
}

variable "ssm_parameter_prefixes" {
  description = "List of SSM parameter path prefixes to allow access (e.g., ['/devops01/riai', '/devops03/riai', '/prod01/riai'])"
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

variable "enable_cloudwatch_logs_access" {
  description = "Enable permissions for CloudWatch Logs management"
  type        = bool
  default     = true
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
