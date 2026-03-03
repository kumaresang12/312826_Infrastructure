# =============================================================================
# OpenTofu/Terraform Version Constraints
# =============================================================================

terraform {
  required_version = ">= 1.10.0"

  backend "s3" {
    # Backend configuration is provided via CLI arguments:
    # -backend-config="bucket=..." -backend-config="key=..." etc.
  }
}
