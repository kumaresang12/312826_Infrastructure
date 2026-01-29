# =============================================================================
# GitHub OIDC IAM Role Module - Versions
# =============================================================================
# Terraform and provider version requirements
# =============================================================================

terraform {
  required_version = ">= 1.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 4.0.0"
    }
  }
}
