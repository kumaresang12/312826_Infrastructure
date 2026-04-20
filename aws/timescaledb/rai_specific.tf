# =============================================================================
# RAI Specific Configuration - TimescaleDB Backend
# =============================================================================
# This file configures the OpenTofu/Terraform backend for state storage.
# The backend is configured dynamically via CLI arguments in the pipeline.
# =============================================================================

terraform {
  # Backend configured dynamically via CLI:
  # -backend-config="bucket=<bucket-name>"
  # -backend-config="key=timescaledb_<environment>.tfstate"
  # -backend-config="region=<region>"
  # -backend-config="encrypt=true"
  backend "s3" {}
}
