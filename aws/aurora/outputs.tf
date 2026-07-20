# =============================================================================
# Aurora PostgreSQL Outputs
# =============================================================================
# These outputs are used for:
# - Local debugging and verification
# - YAML export for environment documentation
# - ConfigMap generation for applications
# =============================================================================

# =============================================================================
# Environment Information
# =============================================================================

output "environment_name" {
  description = "Environment name"
  value       = var.environment_name
}

output "environment_type" {
  description = "Environment type (sandbox, development, production)"
  value       = var.environment_type
}

output "aws_region" {
  description = "AWS region"
  value       = var.aws_region
}

# =============================================================================
# Aurora Cluster Outputs
# =============================================================================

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

output "cluster_engine_version" {
  description = "The Aurora cluster engine version"
  value       = aws_rds_cluster.aurora.engine_version
}

# =============================================================================
# Aurora Instance Outputs
# =============================================================================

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

output "instance_class" {
  description = "The Aurora instance class"
  value       = aws_rds_cluster_instance.aurora_writer.instance_class
}

# =============================================================================
# Aurora Reader Instance Outputs
# =============================================================================

output "reader_instance_id" {
  description = "The Aurora reader instance identifier"
  value       = var.create_reader_instance ? aws_rds_cluster_instance.aurora_reader[0].id : null
}

output "reader_instance_identifier" {
  description = "The Aurora reader instance identifier"
  value       = var.create_reader_instance ? aws_rds_cluster_instance.aurora_reader[0].identifier : null
}

output "reader_instance_endpoint" {
  description = "The Aurora reader instance endpoint"
  value       = var.create_reader_instance ? aws_rds_cluster_instance.aurora_reader[0].endpoint : null
}

output "reader_instance_arn" {
  description = "The Aurora reader instance ARN"
  value       = var.create_reader_instance ? aws_rds_cluster_instance.aurora_reader[0].arn : null
}

# =============================================================================
# DB Subnet Group Outputs
# =============================================================================

output "db_subnet_group_name" {
  description = "The DB subnet group name"
  value       = aws_db_subnet_group.aurora.name
}

output "db_subnet_group_arn" {
  description = "The DB subnet group ARN"
  value       = aws_db_subnet_group.aurora.arn
}

# =============================================================================
# Security Group Outputs
# =============================================================================

output "security_group_id" {
  description = "The security group ID for Aurora (if created)"
  value       = length(aws_security_group.aurora) > 0 ? aws_security_group.aurora[0].id : null
}

output "security_group_arn" {
  description = "The security group ARN for Aurora (if created)"
  value       = length(aws_security_group.aurora) > 0 ? aws_security_group.aurora[0].arn : null
}

# =============================================================================
# Network Outputs (for reference)
# =============================================================================

output "vpc_id" {
  description = "VPC ID where Aurora is deployed"
  value       = local.resolved_vpc_id
  sensitive   = true
}

output "sql_subnet_ids" {
  description = "Subnet IDs used for Aurora"
  value       = local.resolved_sql_subnet_ids
  sensitive   = true
}
