# =============================================================================
# RAI Specific Configuration - SecGov Backend
# =============================================================================
# Backend configured dynamically via CLI:
# -backend-config="bucket=s3-c4a-terraform-remote-state"
# -backend-config="key=secgov_<environment>.tfstate"
# -backend-config="region=<region>"
# -backend-config="encrypt=true"
# =============================================================================

terraform {
  backend "s3" {}
}
