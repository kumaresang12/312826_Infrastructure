#######################
## Naming Conventions ##
#######################

locals {
  # Environment code mapping (matching Modular)
  environment_code = var.environment == "prod" ? "p" : var.environment == "test" ? "d" : substr(var.environment, 0, 1)
  
  # Base naming convention: project-client-environment
  name_prefix = "${var.project_name}-${var.client_id}-${var.environment}"
  
  # Resource names (matching Modular naming convention)
  vpc_name                 = coalesce(var.vpc_name_override, "${replace(var.project_name, "_", "-")}-${upper(var.client_id)}-vpc")
  internet_gateway_name    = coalesce(var.igw_name_override, "ig-${var.project_name}-${var.client_id}-aws")
  nat_gateway_name         = coalesce(var.nat_name_override, "natgw-${var.project_name}-${var.client_id}-aws")
  private_route_table_name = "${var.project_name}-${var.client_id}-aws-private-routing-table"
  public_route_table_name  = "${var.project_name}-${var.client_id}-aws-public-routing-table"

  # Common tags for all resources (matching Modular)
  common_tags = merge(
    {
      Environment = var.environment
      Project     = var.project_name
      Client      = var.client_name
      ClientId    = var.client_id
      ManagedBy   = "APPCoE"
      CreatedDate = formatdate("YYYY-MM-DD", timestamp())
    },
    var.additional_tags
  )
}
