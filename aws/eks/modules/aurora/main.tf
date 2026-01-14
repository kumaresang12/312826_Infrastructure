# IAM Role for Enhanced Monitoring
resource "aws_iam_role" "rds_enhanced_monitoring" {
  count = var.monitoring_interval > 0 ? 1 : 0

  name = "${var.cluster_identifier}-rds-monitoring-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "monitoring.rds.amazonaws.com"
        }
      }
    ]
  })

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "rds_enhanced_monitoring" {
  count = var.monitoring_interval > 0 ? 1 : 0

  role       = aws_iam_role.rds_enhanced_monitoring[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

# DB Subnet Group
resource "aws_db_subnet_group" "aurora" {
  name       = var.db_subnet_group_name
  subnet_ids = var.subnet_ids

  tags = merge(var.tags, {
    Name = var.db_subnet_group_name
  })
}

# Aurora PostgreSQL Cluster
resource "aws_rds_cluster" "aurora" {
  cluster_identifier              = var.cluster_identifier
  engine                         = "aurora-postgresql"
  engine_version                 = var.engine_version
  database_name                  = var.database_name
  master_username                = var.master_username
  master_password                = var.master_password
  storage_encrypted              = true
  
  # Network Configuration
  db_subnet_group_name           = aws_db_subnet_group.aurora.name
  vpc_security_group_ids         = length(var.vpc_security_group_ids) > 0 ? var.vpc_security_group_ids : [aws_security_group.aurora[0].id]
  
  # Backup Configuration
  backup_retention_period        = var.backup_retention_period
  preferred_backup_window        = var.preferred_backup_window
  preferred_maintenance_window   = var.preferred_maintenance_window
  
  # Snapshot Configuration
  skip_final_snapshot           = var.skip_final_snapshot
  final_snapshot_identifier     = var.skip_final_snapshot ? null : var.final_snapshot_identifier
  
  # Security Configuration
  deletion_protection           = var.deletion_protection
  
  # Monitoring and Logging
  enabled_cloudwatch_logs_exports = var.enabled_cloudwatch_logs_exports
  
  # Serverless v2 scaling configuration
  dynamic "serverlessv2_scaling_configuration" {
    for_each = var.use_serverless_v2 ? [1] : []
    content {
      max_capacity = var.serverless_v2_scaling_configuration.max_capacity
      min_capacity = var.serverless_v2_scaling_configuration.min_capacity
    }
  }
  
  # Configuration
  apply_immediately             = var.apply_immediately
  
  tags = merge(var.tags, {
    Name = var.cluster_identifier
  })

  lifecycle {
    ignore_changes = [
      master_password,
    ]
  }
}

# Aurora PostgreSQL Instance (Writer)
resource "aws_rds_cluster_instance" "aurora_writer" {
  cluster_identifier              = aws_rds_cluster.aurora.id
  identifier                     = var.instance_identifier
  instance_class                 = var.use_serverless_v2 ? "db.serverless" : var.instance_class
  engine                         = aws_rds_cluster.aurora.engine
  engine_version                 = aws_rds_cluster.aurora.engine_version
  
  # Performance and Monitoring
  monitoring_interval            = var.monitoring_interval
  monitoring_role_arn           = var.monitoring_interval > 0 ? (var.monitoring_role_arn != null ? var.monitoring_role_arn : aws_iam_role.rds_enhanced_monitoring[0].arn) : null
  performance_insights_enabled   = var.performance_insights_enabled
  performance_insights_retention_period = var.performance_insights_retention_period
  
  # Configuration
  apply_immediately             = var.apply_immediately
  
  tags = merge(var.tags, {
    Name = var.instance_identifier
  })

  depends_on = [
    aws_iam_role_policy_attachment.rds_enhanced_monitoring
  ]
}

# Security Group for Aurora (if not provided)
resource "aws_security_group" "aurora" {
  count = length(var.vpc_security_group_ids) == 0 ? 1 : 0
  
  name_prefix = "${var.cluster_identifier}-sg"
  description = "Security group for Aurora PostgreSQL cluster ${var.cluster_identifier}"
  vpc_id      = data.aws_subnet.first.vpc_id

  ingress {
    description = "PostgreSQL"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.selected.cidr_block]
  }

  egress {
    description = "HTTP outbound"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTPS outbound"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "PostgreSQL outbound"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "${var.cluster_identifier}-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# Data sources for VPC information
data "aws_subnet" "first" {
  id = var.subnet_ids[0]
}

data "aws_vpc" "selected" {
  id = data.aws_subnet.first.vpc_id
}