# =============================================================================
# OpenTofu/Terraform Version and Provider Requirements
# =============================================================================
# Hub Network Configuration Module
# Accepts TGW peering and configures routes in both Hub and Spoke accounts
# =============================================================================

terraform {
  required_version = ">= 1.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
      configuration_aliases = [
        aws.hub,    # Hub account provider
        aws.spoke,  # Spoke/Target account provider
      ]
    }
  }

  # Backend configuration - will be provided by workflow
  backend "s3" {}
}
