output "vpc_id" {
  value = aws_vpc.this.id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "ecr_repository_urls" {
  value = { for key, repository in aws_ecr_repository.this : key => repository.repository_url }
}

output "documentdb" {
  value = {
    cluster_arn     = aws_docdb_cluster.this.arn
    endpoint        = aws_docdb_cluster.this.endpoint
    reader_endpoint = aws_docdb_cluster.this.reader_endpoint
    port            = aws_docdb_cluster.this.port
    secret_arn      = null
  }
}

output "services" {
  value = local.is_full_mode ? {
    for key in keys(local.services) : key => {
      cluster_name = aws_ecs_cluster.this[key].name
      service_name = aws_ecs_service.this[key].name
      alb_dns_name = aws_lb.this[key].dns_name
      listener_arn = aws_lb_listener.https[key].arn
      public_url   = key == "pinkconnect" ? local.pinkconnect_url : local.mcpfarm_url
      image_digest = key == "pinkconnect" ? local.pinkconnect_digest : local.mcpfarm_digest
    }
  } : {}
}

output "alb_dns_names" {
  value = { for key, lb in aws_lb.this : key => lb.dns_name }
}

output "cloudfront_distribution" {
  value = var.enable_cloudfront ? {
    id          = aws_cloudfront_distribution.pinkconnect[0].id
    domain_name = aws_cloudfront_distribution.pinkconnect[0].domain_name
  } : null
}

output "backup_vault_arn" {
  value = var.enable_backup ? aws_backup_vault.this[0].arn : null
}

output "deployment_mode" {
  value = var.deployment_mode
}

output "pinkconnect_cluster_name" {
  value = local.is_full_mode ? aws_ecs_cluster.this["pinkconnect"].name : ""
}

output "pinkconnect_service_name" {
  value = local.is_full_mode ? aws_ecs_service.this["pinkconnect"].name : ""
}

output "mcpfarm_cluster_name" {
  value = local.is_full_mode ? aws_ecs_cluster.this["mcpfarm"].name : ""
}

output "mcpfarm_service_name" {
  value = local.is_full_mode ? aws_ecs_service.this["mcpfarm"].name : ""
}

output "transit_gateway" {
  description = "Transit Gateway details for VPN connectivity"
  value = var.enable_transit_gateway ? {
    id                    = aws_ec2_transit_gateway.this[0].id
    arn                   = aws_ec2_transit_gateway.this[0].arn
    vpc_attachment_id     = aws_ec2_transit_gateway_vpc_attachment.this[0].id
    peering_attachment_id = var.hub_transit_gateway_id != "" ? aws_ec2_transit_gateway_peering_attachment.hub[0].id : null
  } : null
}
