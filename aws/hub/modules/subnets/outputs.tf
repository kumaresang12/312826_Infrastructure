output "subnet_ids" {
  description = "Map of subnet names to their IDs"
  value       = { for k, v in aws_subnet.subnets : k => v.id }
}

output "subnet_arns" {
  description = "Map of subnet names to their ARNs"
  value       = { for k, v in aws_subnet.subnets : k => v.arn }
}

output "subnet_cidr_blocks" {
  description = "Map of subnet names to their CIDR blocks"
  value       = { for k, v in aws_subnet.subnets : k => v.cidr_block }
}

output "subnet_availability_zones" {
  description = "Map of subnet names to their availability zones"
  value       = { for k, v in aws_subnet.subnets : k => v.availability_zone }
}

output "subnets_by_type" {
  description = "Map of subnet types to lists of subnet IDs"
  value = {
    for type in distinct([for subnet in var.subnets : subnet.type]) :
    type => [
      for k, v in aws_subnet.subnets :
      v.id if var.subnets[k].type == type
    ]
  }
}