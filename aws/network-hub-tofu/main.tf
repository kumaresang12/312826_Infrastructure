# =============================================================================
# Hub Network Configuration - Main Resources
# =============================================================================
# This module configures routes between Hub and Spoke accounts:
# 1. Accepts TGW peering in Hub account
# 2. Creates routes in Hub TGW and VPC
# 3. Creates routes in Spoke VPC back to Hub
# =============================================================================

# ============================================
# DATA SOURCES - HUB ACCOUNT
# ============================================

# Get Hub TGW default route table for spoke routes
data "aws_ec2_transit_gateway" "hub" {
  provider = aws.hub
  id       = var.hub_transit_gateway_id
}

# ============================================
# DATA SOURCES - SPOKE ACCOUNT
# ============================================

# Get Spoke TGW default route table
data "aws_ec2_transit_gateway" "spoke" {
  provider = aws.spoke
  id       = var.spoke_transit_gateway_id
}

# ============================================
# TGW PEERING ACCEPTANCE (HUB ACCOUNT)
# ============================================

resource "aws_ec2_transit_gateway_peering_attachment_accepter" "hub" {
  provider = aws.hub

  transit_gateway_attachment_id = var.spoke_peering_attachment_id

  tags = merge(
    {
      Name        = "Hub-to-${var.environment}"
      Environment = var.environment
      ManagedBy   = "OpenTofu"
      Module      = "network-hub-tofu"
    },
    var.tags
  )
}

# ============================================
# HUB TGW ROUTE TO SPOKE
# ============================================

resource "aws_ec2_transit_gateway_route" "hub_to_spoke" {
  provider = aws.hub

  destination_cidr_block         = var.spoke_vpc_cidr
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_peering_attachment_accepter.hub.id
  transit_gateway_route_table_id = var.hub_transit_gateway_route_table_id

  depends_on = [
    aws_ec2_transit_gateway_peering_attachment_accepter.hub
  ]
}

# ============================================
# HUB VPC ROUTES TO SPOKE
# ============================================

# Hub Public Route Table
resource "aws_route" "hub_public_to_spoke" {
  provider = aws.hub

  route_table_id         = var.hub_public_route_table_id
  destination_cidr_block = var.spoke_vpc_cidr
  transit_gateway_id     = var.hub_transit_gateway_id

  depends_on = [
    aws_ec2_transit_gateway_peering_attachment_accepter.hub
  ]
}

# Hub Private Route Table
resource "aws_route" "hub_private_to_spoke" {
  provider = aws.hub

  route_table_id         = var.hub_private_route_table_id
  destination_cidr_block = var.spoke_vpc_cidr
  transit_gateway_id     = var.hub_transit_gateway_id

  depends_on = [
    aws_ec2_transit_gateway_peering_attachment_accepter.hub
  ]
}

# ============================================
# SPOKE TGW ROUTE TO HUB
# ============================================

resource "aws_ec2_transit_gateway_route" "spoke_to_hub" {
  provider = aws.spoke

  destination_cidr_block         = var.hub_vpc_cidr
  transit_gateway_attachment_id  = var.spoke_peering_attachment_id
  transit_gateway_route_table_id = data.aws_ec2_transit_gateway.spoke.association_default_route_table_id

  depends_on = [
    aws_ec2_transit_gateway_peering_attachment_accepter.hub
  ]
}

# ============================================
# SPOKE VPC ROUTES TO HUB
# ============================================

# Spoke Public Route Table (if provided)
resource "aws_route" "spoke_public_to_hub" {
  provider = aws.spoke
  count    = var.create_spoke_routes && var.spoke_public_route_table_id != "" ? 1 : 0

  route_table_id         = var.spoke_public_route_table_id
  destination_cidr_block = var.hub_vpc_cidr
  transit_gateway_id     = var.spoke_transit_gateway_id

  depends_on = [
    aws_ec2_transit_gateway_peering_attachment_accepter.hub
  ]
}

# Spoke Private Route Tables
resource "aws_route" "spoke_private_to_hub" {
  provider = aws.spoke
  count    = var.create_spoke_routes ? length(var.spoke_private_route_table_ids) : 0

  route_table_id         = var.spoke_private_route_table_ids[count.index]
  destination_cidr_block = var.hub_vpc_cidr
  transit_gateway_id     = var.spoke_transit_gateway_id

  depends_on = [
    aws_ec2_transit_gateway_peering_attachment_accepter.hub
  ]
}
