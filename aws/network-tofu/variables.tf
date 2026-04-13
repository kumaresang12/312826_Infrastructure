# =============================================================================
# Network Module - Input Variables
# =============================================================================
# Variables for VPC, Subnets, NAT Gateway, and Transit Gateway configuration
# =============================================================================

# -----------------------------------------------------------------------------
# AWS Provider Configuration
# -----------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region for resources"
  type        = string
  default     = "eu-central-1"
}

# -----------------------------------------------------------------------------
# Environment Configuration
# -----------------------------------------------------------------------------

variable "environment_name" {
  description = "Environment name used for SSM parameter paths and resource naming (e.g., devops03, prod01)"
  type        = string
}

variable "environment_type" {
  description = "Environment type (sandbox, development, test, performance, production)"
  type        = string
  default     = "sandbox"
}

variable "client_id" {
  description = "Client identifier (e.g., riai, devops)"
  type        = string
}

variable "product" {
  description = "Product name for resource tagging"
  type        = string
  default     = "network"
}

variable "owner" {
  description = "Owner team for resource tagging (e.g., SRE, PE)"
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "Team managing this infrastructure"
  type        = string
  default     = "SRE IAC DevOps"
}

# -----------------------------------------------------------------------------
# VPC Configuration
# -----------------------------------------------------------------------------

variable "vpc_cidr" {
  description = "CIDR block for the VPC (e.g., 10.112.0.0/21)"
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid CIDR block"
  }
}

variable "enable_dns_support" {
  description = "Enable DNS support in the VPC"
  type        = bool
  default     = true
}

variable "enable_dns_hostnames" {
  description = "Enable DNS hostnames in the VPC"
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Subnet Configuration
# -----------------------------------------------------------------------------

variable "availability_zones" {
  description = "List of availability zones to use. If empty, first 2 AZs of the region are used."
  type        = list(string)
  default     = []
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets (2 required)"
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_cidrs) == 2
    error_message = "Exactly 2 public subnet CIDRs are required"
  }
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets (4 required: 2 for EKS, 2 for SQL/databases)"
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_cidrs) == 4
    error_message = "Exactly 4 private subnet CIDRs are required (2 EKS + 2 SQL)"
  }
}

# -----------------------------------------------------------------------------
# NAT Gateway Configuration
# -----------------------------------------------------------------------------

variable "enable_nat_gateway" {
  description = "Enable NAT Gateway for private subnet internet access"
  type        = bool
  default     = true
}

variable "single_nat_gateway" {
  description = "Use a single NAT Gateway instead of one per AZ (cost optimization, less HA)"
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# VPC Flow Logs Configuration
# -----------------------------------------------------------------------------

variable "enable_flow_logs" {
  description = "Enable VPC Flow Logs"
  type        = bool
  default     = true
}

variable "flow_log_retention_days" {
  description = "Flow logs retention period in CloudWatch Logs (days)"
  type        = number
  default     = 14

  validation {
    condition     = var.flow_log_retention_days >= 14 && var.flow_log_retention_days <= 730
    error_message = "flow_log_retention_days must be between 14 and 730"
  }
}

# -----------------------------------------------------------------------------
# Transit Gateway Configuration
# -----------------------------------------------------------------------------

variable "create_transit_gateway" {
  description = "Create a Transit Gateway for this VPC"
  type        = bool
  default     = true
}

variable "transit_gateway_asn" {
  description = "Amazon Side ASN for the Transit Gateway"
  type        = number
  default     = 64512
}

variable "transit_gateway_default_route_table_association" {
  description = "Enable automatic association with the default route table"
  type        = bool
  default     = true
}

variable "transit_gateway_default_route_table_propagation" {
  description = "Enable automatic propagation to the default route table"
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Hub Account Peering Configuration (optional)
# -----------------------------------------------------------------------------

variable "enable_hub_peering" {
  description = "Enable Transit Gateway peering to a Hub account"
  type        = bool
  default     = false
}

variable "hub_transit_gateway_id" {
  description = "Transit Gateway ID in the Hub account (for peering)"
  type        = string
  default     = ""
}

variable "hub_account_id" {
  description = "AWS Account ID of the Hub account (for peering)"
  type        = string
  default     = ""
}

variable "hub_aws_region" {
  description = "AWS region of the Hub Transit Gateway"
  type        = string
  default     = ""
}

variable "hub_vpc_cidr" {
  description = "CIDR block of the Hub VPC (for routing)"
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Security Configuration
# -----------------------------------------------------------------------------

variable "create_eks_security_group" {
  description = "Create a default security group for EKS cluster communication"
  type        = bool
  default     = true
}
