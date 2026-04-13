# =============================================================================
# OpenTofu/Terraform Version and Provider Requirements
# =============================================================================
# Network infrastructure module version constraints
# =============================================================================

terraform {
  required_version = ">= 1.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
