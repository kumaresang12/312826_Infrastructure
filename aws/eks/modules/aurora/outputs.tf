# Aurora Cluster Outputs
output "cluster_id" {
  description = "The Aurora cluster identifier"
  value       = aws_rds_cluster.aurora.id
}

output "cluster_identifier" {
  description = "The Aurora cluster identifier"
  value       = aws_rds_cluster.aurora.cluster_identifier
}

output "cluster_endpoint" {
  description = "The Aurora cluster endpoint"
  value       = aws_rds_cluster.aurora.endpoint
}

output "cluster_reader_endpoint" {
  description = "The Aurora cluster reader endpoint"
  value       = aws_rds_cluster.aurora.reader_endpoint
}

output "cluster_port" {
  description = "The Aurora cluster port"
  value       = aws_rds_cluster.aurora.port
}

output "cluster_arn" {
  description = "The Aurora cluster ARN"
  value       = aws_rds_cluster.aurora.arn
}

output "cluster_hosted_zone_id" {
  description = "The Aurora cluster hosted zone ID"
  value       = aws_rds_cluster.aurora.hosted_zone_id
}

output "cluster_database_name" {
  description = "The Aurora cluster database name"
  value       = aws_rds_cluster.aurora.database_name
}

output "cluster_master_username" {
  description = "The Aurora cluster master username"
  value       = aws_rds_cluster.aurora.master_username
  sensitive   = true
}

# Aurora Instance Outputs
output "instance_id" {
  description = "The Aurora instance identifier"
  value       = aws_rds_cluster_instance.aurora_writer.id
}

output "instance_identifier" {
  description = "The Aurora instance identifier"
  value       = aws_rds_cluster_instance.aurora_writer.identifier
}

output "instance_endpoint" {
  description = "The Aurora instance endpoint"
  value       = aws_rds_cluster_instance.aurora_writer.endpoint
}

output "instance_arn" {
  description = "The Aurora instance ARN"
  value       = aws_rds_cluster_instance.aurora_writer.arn
}

# DB Subnet Group Outputs
output "db_subnet_group_name" {
  description = "The DB subnet group name"
  value       = aws_db_subnet_group.aurora.name
}

output "db_subnet_group_arn" {
  description = "The DB subnet group ARN"
  value       = aws_db_subnet_group.aurora.arn
}

# Security Group Outputs
output "security_group_id" {
  description = "The security group ID for Aurora (if created)"
  value       = length(aws_security_group.aurora) > 0 ? aws_security_group.aurora[0].id : null
}

output "security_group_arn" {
  description = "The security group ARN for Aurora (if created)"
  value       = length(aws_security_group.aurora) > 0 ? aws_security_group.aurora[0].arn : null
}