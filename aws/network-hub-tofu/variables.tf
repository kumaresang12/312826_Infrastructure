# =============================================================================
# Input Variables for Hub Network Configuration
# =============================================================================

# ============================================
# ENVIRONMENT CONFIGURATION
# ============================================

variable "environment" {
  description = "Environment name (e.g., devops03, prod01)"
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9]+$", var.environment))
    error_message = "Environment must contain only lowercase alphanumeric characters."
  }
}

variable "client_id" {
  description = "Client identifier for SSM parameter paths"
  type        = string
  default     = "riai"
}

# ============================================
# SPOKE/TARGET ACCOUNT CONFIGURATION
# ============================================

variable "spoke_vpc_cidr" {
  description = "CIDR block of the spoke/target VPC"
  type        = string
  validation {
    condition     = can(cidrhost(var.spoke_vpc_cidr, 0))
    error_message = "Must be a valid IPv4 CIDR block."
  }
}

variable "spoke_transit_gateway_id" {
  description = "Transit Gateway ID in the spoke account"
  type        = string
}

variable "spoke_peering_attachment_id" {
  description = "TGW Peering Attachment ID created by spoke"
  type        = string
}

variable "spoke_public_route_table_id" {
  description = "Public route table ID in spoke VPC"
  type        = string
  default     = ""
}

variable "spoke_private_route_table_ids" {
  description = "List of private route table IDs in spoke VPC"
  type        = list(string)
  default     = []
}

# ============================================
# HUB ACCOUNT CONFIGURATION
# ============================================

variable "hub_vpc_cidr" {
  description = "CIDR block of the hub VPC"
  type        = string
  validation {
    condition     = can(cidrhost(var.hub_vpc_cidr, 0))
    error_message = "Must be a valid IPv4 CIDR block."
  }
}

variable "hub_transit_gateway_id" {
  description = "Transit Gateway ID in the hub account"
  type        = string
}

variable "hub_transit_gateway_route_table_id" {
  description = "Transit Gateway route table ID in hub account"
  type        = string
}

variable "hub_public_route_table_id" {
  description = "Public route table ID in hub VPC"
  type        = string
}

variable "hub_private_route_table_id" {
  description = "Private route table ID in hub VPC"
  type        = string
}

# ============================================
# CONFIGURATION OPTIONS
# ============================================

variable "create_spoke_routes" {
  description = "Whether to create routes in spoke account back to hub"
  type        = bool
  default     = true
}

variable "tags" {
  description = "Additional tags for resources"
  type        = map(string)
  default     = {}
}
