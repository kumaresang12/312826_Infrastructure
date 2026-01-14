# ElastiCache Subnet Group
resource "aws_elasticache_subnet_group" "redis" {
  name       = "${var.redis_name}-subnet-group"
  subnet_ids = var.subnet_ids

  tags = merge(
    var.tags,
    {
      Name = "${var.redis_name}-subnet-group"
    }
  )
}

# ElastiCache Parameter Group
resource "aws_elasticache_parameter_group" "redis" {
  family = var.parameter_group_family
  name   = "${var.redis_name}-parameter-group"

  tags = merge(
    var.tags,
    {
      Name = "${var.redis_name}-parameter-group"
    }
  )
}

# Security Group for Redis
resource "aws_security_group" "redis" {
  name_prefix = "${var.redis_name}-redis-"
  vpc_id      = var.vpc_id
  description = "Security group for Redis cluster ${var.redis_name}"

  ingress {
    from_port       = var.port
    to_port         = var.port
    protocol        = "tcp"
    security_groups = var.allowed_security_group_ids
    cidr_blocks     = var.allowed_cidr_blocks
    description     = "Redis access"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "All outbound traffic"
  }

  tags = merge(
    var.tags,
    {
      Name = "${var.redis_name}-redis-sg"
    }
  )

  lifecycle {
    create_before_destroy = true
  }
}

# ElastiCache Replication Group (Redis Cluster)
resource "aws_elasticache_replication_group" "redis" {
  replication_group_id         = var.redis_name
  description                  = "Redis cluster ${var.redis_name}"
  
  # Cluster configuration (cluster mode disabled)
  num_cache_clusters          = var.redis_num_cache_clusters
  
  # Instance configuration
  node_type                   = var.redis_instance_type
  engine_version              = var.redis_version
  port                        = var.port
  parameter_group_name        = aws_elasticache_parameter_group.redis.name
  
  # Network configuration
  subnet_group_name           = aws_elasticache_subnet_group.redis.name
  security_group_ids          = [aws_security_group.redis.id]
  
  # Multi-AZ and clustering
  multi_az_enabled            = true
  automatic_failover_enabled  = var.redis_num_cache_clusters > 1
  
  # Security configuration
  at_rest_encryption_enabled  = var.at_rest_encryption_enabled
  transit_encryption_enabled  = var.transit_encryption_enabled
  auth_token                  = var.transit_encryption_enabled ? var.auth_token : null
  
  # Maintenance configuration
  auto_minor_version_upgrade  = var.auto_minor_version_upgrade
  maintenance_window          = var.maintenance_window
  
  # Backup configuration
  snapshot_retention_limit    = var.snapshot_retention_limit
  snapshot_window            = var.snapshot_window
  
  # Notification configuration
  notification_topic_arn      = null
  
  tags = merge(
    var.tags,
    {
      Name = var.redis_name
    }
  )

  lifecycle {
    ignore_changes = [
      auth_token,
    ]
  }
}