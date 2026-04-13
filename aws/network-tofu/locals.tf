# =============================================================================
# Network Module - Local Variables
# =============================================================================
# Computed values and common configurations
# =============================================================================

# Get current AWS account ID
data "aws_caller_identity" "current" {}

# Get available AZs in the region
data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  # Account ID
  account_id = data.aws_caller_identity.current.account_id

  # SSM parameter prefix for this environment
  ssm_prefix = "/${var.environment_name}/${var.client_id}/network"

  # Resource naming prefix
  name_prefix = "${var.environment_name}-${var.client_id}"

  # Availability Zones - use provided or default to first 2 in the region
  azs = length(var.availability_zones) > 0 ? var.availability_zones : slice(data.aws_availability_zones.available.names, 0, 2)

  # NAT Gateway count - 1 if single_nat_gateway, otherwise one per AZ
  nat_gateway_count = var.enable_nat_gateway ? (var.single_nat_gateway ? 1 : length(local.azs)) : 0

  # Common tags for all resources
  common_tags = {
    Application     = "network"
    EnvironmentType = var.environment_type
    EnvironmentName = var.environment_name
    ClientId        = var.client_id
    Product         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
  }
}
