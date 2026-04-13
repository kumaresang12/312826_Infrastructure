# =============================================================================
# Network Module - Transit Gateway
# =============================================================================
# Creates Transit Gateway, VPC attachment, and optional Hub peering
# =============================================================================

# -----------------------------------------------------------------------------
# Transit Gateway
# -----------------------------------------------------------------------------

resource "aws_ec2_transit_gateway" "main" {
  count = var.create_transit_gateway ? 1 : 0

  description                     = "${local.name_prefix}-tgw"
  amazon_side_asn                 = var.transit_gateway_asn
  default_route_table_association = var.transit_gateway_default_route_table_association ? "enable" : "disable"
  default_route_table_propagation = var.transit_gateway_default_route_table_propagation ? "enable" : "disable"
  vpn_ecmp_support                = "enable"
  dns_support                     = "enable"

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-tgw"
  })
}

# -----------------------------------------------------------------------------
# Transit Gateway VPC Attachment
# -----------------------------------------------------------------------------

resource "aws_ec2_transit_gateway_vpc_attachment" "main" {
  count = var.create_transit_gateway ? 1 : 0

  transit_gateway_id = aws_ec2_transit_gateway.main[0].id
  vpc_id             = aws_vpc.main.id
  subnet_ids         = aws_subnet.public[*].id

  dns_support = "enable"

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-tgw-vpc-attachment"
  })
}

# -----------------------------------------------------------------------------
# Transit Gateway Peering to Hub (optional)
# Note: The peering must be accepted by the Hub account separately
# -----------------------------------------------------------------------------

resource "aws_ec2_transit_gateway_peering_attachment" "hub" {
  count = var.create_transit_gateway && var.enable_hub_peering && var.hub_transit_gateway_id != "" ? 1 : 0

  transit_gateway_id      = aws_ec2_transit_gateway.main[0].id
  peer_transit_gateway_id = var.hub_transit_gateway_id
  peer_account_id         = var.hub_account_id
  peer_region             = var.hub_aws_region

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-tgw-peering-to-hub"
  })
}

# -----------------------------------------------------------------------------
# Routes to Hub VPC via Transit Gateway (added to local route tables)
# These are only created if Hub peering is enabled and Hub VPC CIDR is provided
# -----------------------------------------------------------------------------

# Route in Public Route Table to Hub VPC
resource "aws_route" "public_to_hub" {
  count = var.create_transit_gateway && var.enable_hub_peering && var.hub_vpc_cidr != "" ? 1 : 0

  route_table_id         = aws_route_table.public.id
  destination_cidr_block = var.hub_vpc_cidr
  transit_gateway_id     = aws_ec2_transit_gateway.main[0].id
}

# Routes in Private Route Tables to Hub VPC
resource "aws_route" "private_to_hub" {
  count = var.create_transit_gateway && var.enable_hub_peering && var.hub_vpc_cidr != "" ? length(local.azs) : 0

  route_table_id         = aws_route_table.private[count.index].id
  destination_cidr_block = var.hub_vpc_cidr
  transit_gateway_id     = aws_ec2_transit_gateway.main[0].id
}

# -----------------------------------------------------------------------------
# Transit Gateway Route Table Entry for Hub VPC
# This adds a static route in the TGW route table pointing to the peering attachment
# Note: Only useful once peering is accepted and available
# -----------------------------------------------------------------------------

# Get the default TGW route table
data "aws_ec2_transit_gateway_route_table" "main" {
  count = var.create_transit_gateway ? 1 : 0

  filter {
    name   = "transit-gateway-id"
    values = [aws_ec2_transit_gateway.main[0].id]
  }

  filter {
    name   = "default-association-route-table"
    values = ["true"]
  }

  depends_on = [aws_ec2_transit_gateway.main]
}

# Route to Hub VPC in TGW route table (via peering attachment)
# Note: This requires the peering to be in "available" state
# The route creation is attempted but may fail if peering is not yet accepted
resource "aws_ec2_transit_gateway_route" "to_hub" {
  count = var.create_transit_gateway && var.enable_hub_peering && var.hub_vpc_cidr != "" ? 1 : 0

  destination_cidr_block         = var.hub_vpc_cidr
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_peering_attachment.hub[0].id
  transit_gateway_route_table_id = data.aws_ec2_transit_gateway_route_table.main[0].id

  # This may fail if peering is not yet accepted - that's expected
  lifecycle {
    ignore_changes = [transit_gateway_attachment_id]
  }
}
