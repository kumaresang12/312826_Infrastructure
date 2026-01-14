################
## AWS Region ##
################

variable "aws_region" {
  description = "AWS region for resource deployment"
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile to use for authentication"
  type        = string
  default     = null
}

#########################
## Environment Context ##
#########################

variable "environment" {
  description = "Environment name (e.g., dev, stg, prd, hub)"
  type        = string
  validation {
    condition     = length(var.environment) > 0
    error_message = "Environment name cannot be empty."
  }
}

variable "client_id" {
  description = "Short client identifier for resource naming (e.g., coe, acme)"
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.client_id))
    error_message = "Client ID must contain only lowercase letters, numbers, and hyphens."
  }
}

variable "client_name" {
  description = "Full client name for tagging purposes"
  type        = string
}

variable "project_name" {
  description = "Project name for resource naming and tagging"
  type        = string
  default     = "hub"
}

##########
## VPC ##
##########

variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "VPC CIDR must be a valid IPv4 CIDR block."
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

#############
## Subnets ##
#############

variable "subnets" {
  description = "Map of subnets to create with their configurations"
  type = map(object({
    cidr_block        = string
    availability_zone = string
    type              = string # Gateway, Private
    tags              = optional(map(string), {})
  }))
  default = {}
}

################
## Networking ##
################

variable "create_nat_gateway" {
  description = "Whether to create a NAT Gateway for private subnets"
  type        = bool
  default     = true
}

variable "nat_gateway_subnet_key" {
  description = "Key of the public subnet where NAT Gateway will be created"
  type        = string
  default     = ""
}

variable "private_subnet_keys" {
  description = "List of subnet keys that should route through NAT Gateway"
  type        = list(string)
  default     = []
}

variable "public_subnet_keys" {
  description = "List of subnet keys that should route through Internet Gateway"
  type        = list(string)
  default     = []
}

#####################
## Naming Overrides ##
#####################

variable "vpc_name_override" {
  description = "Override the auto-generated VPC name"
  type        = string
  default     = ""
}

variable "igw_name_override" {
  description = "Override the auto-generated Internet Gateway name"
  type        = string
  default     = ""
}

variable "nat_name_override" {
  description = "Override the auto-generated NAT Gateway name"
  type        = string
  default     = ""
}

##########
## Tags ##
##########

variable "additional_tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
