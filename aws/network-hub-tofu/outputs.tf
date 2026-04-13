# =============================================================================
# Output Values
# =============================================================================

output "peering_attachment_id" {
  description = "Accepted TGW peering attachment ID"
  value       = aws_ec2_transit_gateway_peering_attachment_accepter.hub.id
}

output "peering_status" {
  description = "Status of the TGW peering"
  value       = aws_ec2_transit_gateway_peering_attachment_accepter.hub.state
}

output "hub_tgw_route_created" {
  description = "Whether Hub TGW route was created"
  value       = try(aws_ec2_transit_gateway_route.hub_to_spoke.id != "", false)
}

output "spoke_tgw_route_created" {
  description = "Whether Spoke TGW route was created"
  value       = try(aws_ec2_transit_gateway_route.spoke_to_hub.id != "", false)
}

output "hub_routes_summary" {
  description = "Summary of routes created in Hub account"
  value = {
    tgw_route_table_id = var.hub_transit_gateway_route_table_id
    public_route_table = var.hub_public_route_table_id
    private_route_table = var.hub_private_route_table_id
    destination_cidr   = var.spoke_vpc_cidr
  }
}

output "spoke_routes_summary" {
  description = "Summary of routes created in Spoke account"
  value = {
    tgw_route_table_id     = data.aws_ec2_transit_gateway.spoke.association_default_route_table_id
    public_route_table     = var.spoke_public_route_table_id
    private_route_tables   = var.spoke_private_route_table_ids
    destination_cidr       = var.hub_vpc_cidr
  }
}
