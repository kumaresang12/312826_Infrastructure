variable "vpc_id" {
  description = "ID of the VPC where subnets will be created"
  type        = string
}

variable "subnets" {
  description = "Map of subnet configurations"
  type = map(object({
    cidr_block              = string
    availability_zone       = string
    map_public_ip_on_launch = bool
    type                    = string
    tags                    = map(string)
  }))
}

variable "subnet_names" {
  description = "Map of subnet key to dynamically generated name"
  type        = map(string)
}

variable "common_tags" {
  description = "Common tags to apply to all subnets"
  type        = map(string)
  default     = {}
}

variable "eks_cluster_name" {
  description = "EKS cluster name for Kubernetes subnet tags"
  type        = string
  default     = ""
}