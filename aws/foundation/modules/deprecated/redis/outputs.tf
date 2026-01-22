output "redis_replication_group_id" {
  description = "ID of the ElastiCache replication group"
  value       = aws_elasticache_replication_group.redis.replication_group_id
}

output "redis_primary_endpoint_address" {
  description = "Address of the endpoint for the primary node in the replication group"
  value       = aws_elasticache_replication_group.redis.primary_endpoint_address
}

output "redis_reader_endpoint_address" {
  description = "Address of the endpoint for the reader node in the replication group"
  value       = aws_elasticache_replication_group.redis.reader_endpoint_address
}

output "redis_configuration_endpoint_address" {
  description = "Address of the replication group configuration endpoint when cluster mode is enabled"
  value       = aws_elasticache_replication_group.redis.configuration_endpoint_address
}

output "redis_port" {
  description = "Port number on which each of the cache nodes will accept connections"
  value       = aws_elasticache_replication_group.redis.port
}

output "redis_security_group_id" {
  description = "ID of the security group for Redis"
  value       = aws_security_group.redis.id
}

output "redis_security_group_arn" {
  description = "ARN of the security group for Redis"
  value       = aws_security_group.redis.arn
}

output "redis_parameter_group_name" {
  description = "Name of the ElastiCache parameter group"
  value       = aws_elasticache_parameter_group.redis.name
}

output "redis_subnet_group_name" {
  description = "Name of the ElastiCache subnet group"
  value       = aws_elasticache_subnet_group.redis.name
}

output "redis_member_clusters" {
  description = "List of all cache cluster IDs that are part of this replication group"
  value       = aws_elasticache_replication_group.redis.member_clusters
}

output "redis_engine_version_actual" {
  description = "Running version of the cache engine"
  value       = aws_elasticache_replication_group.redis.engine_version_actual
}

output "redis_cluster_enabled" {
  description = "Indicates if cluster mode is enabled"
  value       = aws_elasticache_replication_group.redis.cluster_enabled
}

output "redis_arn" {
  description = "ARN of the created ElastiCache Replication Group"
  value       = aws_elasticache_replication_group.redis.arn
}