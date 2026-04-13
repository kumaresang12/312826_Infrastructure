# =============================================================================
# SSM Parameter Store - Write Outputs for Downstream Pipelines
# =============================================================================
# This file writes network configuration to SSM for consumption by:
# - Foundation (EKS) deployment pipeline
# - Aurora deployment pipeline
# - Other application deployments
#
# Path format: /{environment_name}/{client_id}/network/{parameter_name}
# Example:     /devops03/riai/network/vpc_id
# =============================================================================

# -----------------------------------------------------------------------------
# VPC Configuration
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "vpc_id" {
  name        = "${local.ssm_prefix}/vpc_id"
  type        = "String"
  value       = aws_vpc.main.id
  description = "VPC ID for ${var.environment_name}"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "vpc_cidr" {
  name        = "${local.ssm_prefix}/vpc_cidr"
  type        = "String"
  value       = aws_vpc.main.cidr_block
  description = "VPC CIDR block for ${var.environment_name}"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Subnet IDs (comma-separated for downstream consumption)
# -----------------------------------------------------------------------------

# EKS Subnets (private subnets for worker nodes)
resource "aws_ssm_parameter" "eks_subnet_ids" {
  name        = "${local.ssm_prefix}/eks_subnet_ids"
  type        = "String"
  value       = join(",", aws_subnet.private_eks[*].id)
  description = "Private EKS subnet IDs (comma-separated)"
  overwrite   = true

  tags = local.common_tags
}

# SQL Subnets (private subnets for databases)
resource "aws_ssm_parameter" "sql_subnet_ids" {
  name        = "${local.ssm_prefix}/sql_subnet_ids"
  type        = "String"
  value       = join(",", aws_subnet.private_sql[*].id)
  description = "Private SQL subnet IDs (comma-separated)"
  overwrite   = true

  tags = local.common_tags
}

# Gateway Subnets (public subnets for load balancers)
resource "aws_ssm_parameter" "gateway_subnet_ids" {
  name        = "${local.ssm_prefix}/gateway_subnet_ids"
  type        = "String"
  value       = join(",", aws_subnet.public[*].id)
  description = "Public gateway subnet IDs (comma-separated)"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Route Table IDs
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "public_route_table_id" {
  name        = "${local.ssm_prefix}/public_route_table_id"
  type        = "String"
  value       = aws_route_table.public.id
  description = "Public route table ID"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "private_route_table_ids" {
  name        = "${local.ssm_prefix}/private_route_table_ids"
  type        = "String"
  value       = join(",", aws_route_table.private[*].id)
  description = "Private route table IDs (comma-separated)"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Transit Gateway Configuration (if enabled)
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "transit_gateway_id" {
  count = var.create_transit_gateway ? 1 : 0

  name        = "${local.ssm_prefix}/transit_gateway_id"
  type        = "String"
  value       = aws_ec2_transit_gateway.main[0].id
  description = "Transit Gateway ID"
  overwrite   = true

  tags = local.common_tags
}

resource "aws_ssm_parameter" "transit_gateway_vpc_attachment_id" {
  count = var.create_transit_gateway ? 1 : 0

  name        = "${local.ssm_prefix}/transit_gateway_vpc_attachment_id"
  type        = "String"
  value       = aws_ec2_transit_gateway_vpc_attachment.main[0].id
  description = "Transit Gateway VPC attachment ID"
  overwrite   = true

  tags = local.common_tags
}

# Hub Peering Attachment ID (for use by Hub configuration workflow)
resource "aws_ssm_parameter" "peering_attachment_id" {
  count = var.create_transit_gateway && var.enable_hub_peering && var.hub_transit_gateway_id != "" ? 1 : 0

  name        = "${local.ssm_prefix}/peering_attachment_id"
  type        = "String"
  value       = aws_ec2_transit_gateway_peering_attachment.hub[0].id
  description = "Transit Gateway peering attachment ID to Hub"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Security Group Configuration
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "eks_control_plane_security_group_id" {
  count = var.create_eks_security_group ? 1 : 0

  name        = "${local.ssm_prefix}/eks_control_plane_security_group_id"
  type        = "String"
  value       = aws_security_group.eks_control_plane[0].id
  description = "EKS control plane security group ID"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# NAT Gateway IPs (useful for security group rules)
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "nat_gateway_ips" {
  count = var.enable_nat_gateway ? 1 : 0

  name        = "${local.ssm_prefix}/nat_gateway_ips"
  type        = "String"
  value       = join(",", aws_eip.nat[*].public_ip)
  description = "NAT Gateway public IPs (comma-separated)"
  overwrite   = true

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Availability Zones
# -----------------------------------------------------------------------------

resource "aws_ssm_parameter" "availability_zones" {
  name        = "${local.ssm_prefix}/availability_zones"
  type        = "String"
  value       = join(",", local.azs)
  description = "Availability zones used for this environment"
  overwrite   = true

  tags = local.common_tags
}
