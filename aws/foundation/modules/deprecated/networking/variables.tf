variable "vpc_id" {
  description = "ID of the VPC"
  type        = string
}

variable "igw_name" {
  description = "Name for the Internet Gateway"
  type        = string
}

variable "enable_nat_gateway" {
  description = "Whether to create a NAT Gateway"
  type        = bool
  default     = true
}

variable "nat_gateway_name" {
  description = "Name for the NAT Gateway"
  type        = string
  default     = "main-nat-gateway"
}

variable "nat_gateway_subnet_id" {
  description = "Subnet ID where NAT Gateway will be created"
  type        = string
  default     = ""
}

variable "private_route_table_name" {
  description = "Name for the private route table"
  type        = string
  default     = "private-route-table"
}

variable "public_route_table_name" {
  description = "Name for the public route table"
  type        = string
  default     = "public-route-table"
}

variable "create_public_route_table" {
  description = "Whether to create a public route table"
  type        = bool
  default     = false
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs to associate with private route table"
  type        = list(string)
  default     = []
}

variable "public_subnet_ids" {
  description = "List of public subnet IDs to associate with public route table"
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags to apply to networking resources"
  type        = map(string)
  default     = {}
}