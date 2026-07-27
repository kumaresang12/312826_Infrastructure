# =============================================================================
# Transit Gateway for VPN Connectivity
# =============================================================================
# Creates a TGW and attaches the pinkfish VPC.
# 
# IMPORTANT: TGW peering to the hub must be configured by the hub account team.
# After this is applied, provide them:
#   - TGW ID: aws_ec2_transit_gateway.this[0].id
#   - VPC CIDR: 10.40.0.0/16
# They will create the peering and add routes on their side.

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

resource "aws_ec2_transit_gateway_route" "to_vpc" {
  count = var.enable_transit_gateway ? 1 : 0

  destination_cidr_block         = var.vpc_cidr
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.this[0].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway.this[0].association_default_route_table_id
}
