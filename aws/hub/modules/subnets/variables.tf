variable "vpc_id" {
  description = "ID of the VPC where subnets will be created"
  type        = string
}

variable "subnets" {
  description = "Map of subnet configurations"
  type = map(object({
    cidr_block        = string
    availability_zone = string
    type              = string
    tags              = optional(map(string), {})
  }))
}

variable "tags" {
  description = "Common tags to apply to all subnets"
  type        = map(string)
  default     = {}
}