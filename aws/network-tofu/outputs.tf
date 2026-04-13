# =============================================================================
# Network Module - Outputs
# =============================================================================
# Outputs for consumption by downstream modules and pipelines
# =============================================================================

# -----------------------------------------------------------------------------
# VPC Outputs
# -----------------------------------------------------------------------------

output "vpc_id" {
  description = "ID of the VPC"
  value       = aws_vpc.main.id
}

output "vpc_cidr" {
  description = "CIDR block of the VPC"
  value       = aws_vpc.main.cidr_block
}

output "vpc_arn" {
  description = "ARN of the VPC"
  value       = aws_vpc.main.arn
}

# -----------------------------------------------------------------------------
# Internet Gateway Outputs
# -----------------------------------------------------------------------------

output "internet_gateway_id" {
  description = "ID of the Internet Gateway"
  value       = aws_internet_gateway.main.id
}

# -----------------------------------------------------------------------------
# Subnet Outputs
# -----------------------------------------------------------------------------

# Public Subnets
output "public_subnet_ids" {
  description = "IDs of the public subnets"
  value       = aws_subnet.public[*].id
}

output "public_subnet_cidrs" {
  description = "CIDR blocks of the public subnets"
  value       = aws_subnet.public[*].cidr_block
}

output "public_subnet_arns" {
  description = "ARNs of the public subnets"
  value       = aws_subnet.public[*].arn
}

# Private EKS Subnets
output "private_eks_subnet_ids" {
  description = "IDs of the private EKS subnets"
  value       = aws_subnet.private_eks[*].id
}

output "private_eks_subnet_cidrs" {
  description = "CIDR blocks of the private EKS subnets"
  value       = aws_subnet.private_eks[*].cidr_block
}

output "private_eks_subnet_arns" {
  description = "ARNs of the private EKS subnets"
  value       = aws_subnet.private_eks[*].arn
}

# Private SQL Subnets
output "private_sql_subnet_ids" {
  description = "IDs of the private SQL subnets"
  value       = aws_subnet.private_sql[*].id
}

output "private_sql_subnet_cidrs" {
  description = "CIDR blocks of the private SQL subnets"
  value       = aws_subnet.private_sql[*].cidr_block
}

output "private_sql_subnet_arns" {
  description = "ARNs of the private SQL subnets"
  value       = aws_subnet.private_sql[*].arn
}

# All Subnets (combined)
output "all_subnet_ids" {
  description = "IDs of all subnets (public + private)"
  value       = concat(aws_subnet.public[*].id, aws_subnet.private_eks[*].id, aws_subnet.private_sql[*].id)
}

# Gateway Subnets (public - for ALB/NLB)
output "gateway_subnet_ids" {
  description = "IDs of gateway subnets (public subnets for load balancers)"
  value       = aws_subnet.public[*].id
}

# EKS Subnets (combined EKS private subnets)
output "eks_subnet_ids" {
  description = "IDs of EKS subnets (private subnets for worker nodes)"
  value       = aws_subnet.private_eks[*].id
}

# SQL Subnets (database subnets)
output "sql_subnet_ids" {
  description = "IDs of SQL subnets (private subnets for databases)"
  value       = aws_subnet.private_sql[*].id
}

# -----------------------------------------------------------------------------
# NAT Gateway Outputs
# -----------------------------------------------------------------------------

output "nat_gateway_ids" {
  description = "IDs of the NAT Gateways"
  value       = aws_nat_gateway.main[*].id
}

output "nat_gateway_public_ips" {
  description = "Public IP addresses of the NAT Gateways"
  value       = aws_eip.nat[*].public_ip
}

# -----------------------------------------------------------------------------
# Route Table Outputs
# -----------------------------------------------------------------------------

output "public_route_table_id" {
  description = "ID of the public route table"
  value       = aws_route_table.public.id
}

output "private_route_table_ids" {
  description = "IDs of the private route tables"
  value       = aws_route_table.private[*].id
}

# Convenience aliases for the CLI workflow compatibility
output "private_route_table_01_id" {
  description = "ID of the first private route table (AZ1)"
  value       = length(aws_route_table.private) > 0 ? aws_route_table.private[0].id : null
}

output "private_route_table_02_id" {
  description = "ID of the second private route table (AZ2)"
  value       = length(aws_route_table.private) > 1 ? aws_route_table.private[1].id : null
}

# -----------------------------------------------------------------------------
# Security Group Outputs
# -----------------------------------------------------------------------------

output "eks_control_plane_security_group_id" {
  description = "ID of the EKS control plane security group"
  value       = var.create_eks_security_group ? aws_security_group.eks_control_plane[0].id : null
}

# -----------------------------------------------------------------------------
# Transit Gateway Outputs
# -----------------------------------------------------------------------------

output "transit_gateway_id" {
  description = "ID of the Transit Gateway"
  value       = var.create_transit_gateway ? aws_ec2_transit_gateway.main[0].id : null
}

output "transit_gateway_arn" {
  description = "ARN of the Transit Gateway"
  value       = var.create_transit_gateway ? aws_ec2_transit_gateway.main[0].arn : null
}

output "transit_gateway_vpc_attachment_id" {
  description = "ID of the Transit Gateway VPC attachment"
  value       = var.create_transit_gateway ? aws_ec2_transit_gateway_vpc_attachment.main[0].id : null
}

output "transit_gateway_peering_attachment_id" {
  description = "ID of the Transit Gateway peering attachment to Hub (if enabled)"
  value       = var.create_transit_gateway && var.enable_hub_peering && var.hub_transit_gateway_id != "" ? aws_ec2_transit_gateway_peering_attachment.hub[0].id : null
}

# -----------------------------------------------------------------------------
# VPC Flow Logs Outputs
# -----------------------------------------------------------------------------

output "flow_log_id" {
  description = "ID of the VPC Flow Log"
  value       = var.enable_flow_logs ? aws_flow_log.main[0].id : null
}

output "flow_log_group_name" {
  description = "Name of the CloudWatch Log Group for VPC Flow Logs"
  value       = var.enable_flow_logs ? aws_cloudwatch_log_group.flow_logs[0].name : null
}

# -----------------------------------------------------------------------------
# Availability Zones
# -----------------------------------------------------------------------------

output "availability_zones" {
  description = "List of availability zones used"
  value       = local.azs
}

# -----------------------------------------------------------------------------
# Computed Values
# -----------------------------------------------------------------------------

output "account_id" {
  description = "AWS Account ID"
  value       = local.account_id
}

output "name_prefix" {
  description = "Resource naming prefix used"
  value       = local.name_prefix
}
