# =============================================================================
# GitHub OIDC IAM Role Module - Variables
# =============================================================================
# Variables for configuring GitHub Actions OIDC authentication with AWS
# =============================================================================

variable "role_name" {
  description = "Name of the IAM role to create for GitHub Actions"
  type        = string
}

variable "github_org" {
  description = "GitHub organization name"
  type        = string
}

variable "github_repo" {
  description = "GitHub repository name (without org prefix)"
  type        = string
}

variable "allowed_branches" {
  description = "List of branch names allowed to assume the role (e.g., ['main', 'develop']). If empty, all branches are allowed."
  type        = list(string)
  default     = []
}

variable "allowed_environments" {
  description = "List of GitHub environment names allowed to assume the role (e.g., ['devops01', 'prod01']). If empty, all environments are allowed."
  type        = list(string)
  default     = []
}

variable "oidc_provider_arn" {
  description = "ARN of the GitHub OIDC provider. If empty, a new provider will be created."
  type        = string
  default     = ""
}

variable "create_oidc_provider" {
  description = "Whether to create the GitHub OIDC provider. Set to false if it already exists in the account."
  type        = bool
  default     = true
}

variable "max_session_duration" {
  description = "Maximum session duration in seconds for the IAM role (min: 3600, max: 43200)"
  type        = number
  default     = 3600
}

# =============================================================================
# Permission Configuration
# =============================================================================

variable "managed_policy_arns" {
  description = "List of IAM managed policy ARNs to attach to the role"
  type        = list(string)
  default     = []
}

variable "inline_policies" {
  description = "Map of inline policy names to policy documents"
  type        = map(string)
  default     = {}
}

# =============================================================================
# Least Privilege Permissions (Predefined Policy Sets)
# =============================================================================

variable "enable_terraform_state_access" {
  description = "Enable permissions for Terraform state backend (S3 + DynamoDB)"
  type        = bool
  default     = true
}

variable "terraform_state_bucket" {
  description = "S3 bucket name for Terraform state (required if enable_terraform_state_access is true)"
  type        = string
  default     = ""
}

variable "terraform_state_dynamodb_table" {
  description = "DynamoDB table name for Terraform state locking (optional)"
  type        = string
  default     = ""
}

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

variable "ssm_parameter_prefix" {
  description = "SSM parameter path prefix to grant access to (e.g., '/devops01/riai')"
  type        = string
  default     = ""
}

variable "enable_ecr_access" {
  description = "Enable permissions for ECR (container registry) access"
  type        = bool
  default     = false
}

variable "enable_s3_access" {
  description = "Enable permissions for S3 bucket access"
  type        = bool
  default     = false
}

variable "s3_bucket_arns" {
  description = "List of S3 bucket ARNs to grant access to"
  type        = list(string)
  default     = []
}

# =============================================================================
# Resource Tagging
# =============================================================================

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
