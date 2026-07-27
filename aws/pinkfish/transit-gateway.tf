# =============================================================================
# Transit Gateway for VPN Connectivity
# =============================================================================
# Creates a TGW, attaches the pinkfish VPC, peers with the hub TGW,
# and adds routes for VPN CIDR access.

resource "aws_ec2_transit_gateway" "this" {
  count = var.enable_transit_gateway ? 1 : 0

  description                     = "Transit Gateway for pinkfish"
  amazon_side_asn                 = var.tgw_amazon_side_asn
  auto_accept_shared_attachments  = "enable"
  default_route_table_association = "enable"
  default_route_table_propagation = "enable"
  vpn_ecmp_support                = "enable"
  dns_support                     = "enable"

  tags = merge(local.common_tags, {
    Name = "${local.resource_prefix}pinkfish-tgw"
  })
}

resource "aws_ec2_transit_gateway_vpc_attachment" "this" {
  count = var.enable_transit_gateway ? 1 : 0

  transit_gateway_id = aws_ec2_transit_gateway.this[0].id
  vpc_id             = aws_vpc.this.id
  subnet_ids         = aws_subnet.private[*].id

  tags = merge(local.common_tags, {
    Name = "${local.resource_prefix}pinkfish-vpc-attachment"
  })
}

# Peering to hub TGW (where VPN terminates)
resource "aws_ec2_transit_gateway_peering_attachment" "hub" {
  count = var.enable_transit_gateway && var.hub_transit_gateway_id != "" ? 1 : 0

  transit_gateway_id      = aws_ec2_transit_gateway.this[0].id
  peer_transit_gateway_id = var.hub_transit_gateway_id
  peer_account_id         = var.hub_account_id
  peer_region             = var.aws_region

  tags = merge(local.common_tags, {
    Name = "${local.resource_prefix}pinkfish-to-hub-peering"
  })
}

# Route for VPN CIDR in private route tables → TGW
resource "aws_route" "private_vpn" {
  count = var.enable_transit_gateway ? 2 : 0

  route_table_id         = aws_route_table.private[count.index].id
  destination_cidr_block = var.vpn_cidr
  transit_gateway_id     = aws_ec2_transit_gateway.this[0].id

  depends_on = [aws_ec2_transit_gateway_vpc_attachment.this]
}

# Route for VPN CIDR in public route tables → TGW (for admin EC2 if in public subnet)
resource "aws_route" "public_vpn" {
  count = var.enable_transit_gateway ? 2 : 0

  route_table_id         = aws_route_table.public[count.index].id
  destination_cidr_block = var.vpn_cidr
  transit_gateway_id     = aws_ec2_transit_gateway.this[0].id

  depends_on = [aws_ec2_transit_gateway_vpc_attachment.this]
}

# =============================================================================
# TGW Route Table Configuration
# =============================================================================
# Add route to TGW route table for return traffic from hub

resource "aws_ec2_transit_gateway_route" "to_vpc" {
  count = var.enable_transit_gateway ? 1 : 0

  destination_cidr_block         = var.vpc_cidr
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.this[0].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway.this[0].association_default_route_table_id
}

resource "aws_ec2_transit_gateway_route" "to_hub" {
  count = var.enable_transit_gateway && var.hub_transit_gateway_id != "" ? 1 : 0

  destination_cidr_block         = var.vpn_cidr
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_peering_attachment.hub[0].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway.this[0].association_default_route_table_id

  depends_on = [aws_ec2_transit_gateway_peering_attachment.hub]
}
