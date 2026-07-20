# =============================================================================
# Aurora PostgreSQL Standalone Configuration
# =============================================================================
# This configuration deploys Aurora PostgreSQL as a standalone resource
# independent of the EKS pipeline.
# Network configuration (VPC, subnets) is read from SSM Parameter Store.
# =============================================================================

# Configure the AWS Provider
provider "aws" {
  region = var.aws_region

  ignore_tags {
    keys = ["EnvironmentType"]
  }
}

# Get current AWS account ID for resource naming
data "aws_caller_identity" "current" {}

# =============================================================================
# Aurora PostgreSQL Resources
# =============================================================================

# IAM Role for Enhanced Monitoring
resource "aws_iam_role" "rds_enhanced_monitoring" {
  count = var.monitoring_interval > 0 ? 1 : 0

  name = "${local.aurora_cluster_name}-rds-monitoring-role"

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

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "rds_enhanced_monitoring" {
  count = var.monitoring_interval > 0 ? 1 : 0

  role       = aws_iam_role.rds_enhanced_monitoring[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

# DB Subnet Group
resource "aws_db_subnet_group" "aurora" {
  name       = local.aurora_db_subnet_group_name
  subnet_ids = local.resolved_sql_subnet_ids

  tags = merge(local.common_tags, {
    Name = local.aurora_db_subnet_group_name
  })
}

# Security Group for Aurora
resource "aws_security_group" "aurora" {
  count = length(var.vpc_security_group_ids) == 0 ? 1 : 0
  
  name_prefix = "${local.aurora_cluster_name}-sg"
  description = "Security group for Aurora PostgreSQL cluster ${local.aurora_cluster_name}"
  vpc_id      = local.resolved_vpc_id

  ingress {
    description = "PostgreSQL"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [local.resolved_vpc_cidr]
  }

  ingress {
    description = "Hub VPN"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [var.vpn_cidr]
  }

  egress {
    description = "All HTTPS outbound traffic"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All HTTP outbound traffic"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "PostgreSQL"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [local.resolved_vpc_cidr]
  }

  tags = merge(local.common_tags, {
    Name = "${local.aurora_cluster_name}-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# =============================================================================
# Aurora Cluster Parameter Group
# =============================================================================
# Custom parameter group derived from the default Aurora PostgreSQL family
# with SSL enforcement enabled
# =============================================================================
resource "aws_rds_cluster_parameter_group" "aurora" {
  name        = local.aurora_cluster_parameter_group
  family      = "aurora-postgresql${split(".", var.engine_version)[0]}"
  description = "Custom parameter group for ${local.aurora_cluster_name} with SSL enforcement"

  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "immediate"
  }

  tags = merge(local.common_tags, {
    Name = local.aurora_cluster_parameter_group
  })

  lifecycle {
    create_before_destroy = true
  }
}

# Aurora PostgreSQL Cluster
resource "aws_rds_cluster" "aurora" {
  cluster_identifier              = local.aurora_cluster_name
  engine                         = "aurora-postgresql"
  engine_version                 = var.engine_version
  database_name                  = var.database_name
  master_username                = var.master_username
  master_password                = var.master_password
  storage_encrypted              = true
  
  # Parameter Group Configuration
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.aurora.name
  
  # Network Configuration
  db_subnet_group_name           = aws_db_subnet_group.aurora.name
  vpc_security_group_ids         = length(var.vpc_security_group_ids) > 0 ? var.vpc_security_group_ids : [aws_security_group.aurora[0].id]
  
  # Backup Configuration
  backup_retention_period        = var.backup_retention_period
  preferred_backup_window        = var.preferred_backup_window
  preferred_maintenance_window   = var.preferred_maintenance_window
  
  # Snapshot Configuration
  skip_final_snapshot           = var.skip_final_snapshot
  final_snapshot_identifier     = var.skip_final_snapshot ? null : local.aurora_final_snapshot_id
  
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
  
  tags = merge(local.common_tags, {
    Name  = local.aurora_cluster_name
    airid = var.airid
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
  identifier                     = local.aurora_instance_name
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
  
  tags = merge(local.common_tags, {
    Name  = local.aurora_instance_name
    airid = var.airid
  })

  depends_on = [
    aws_iam_role_policy_attachment.rds_enhanced_monitoring
  ]
}

# =============================================================================
# Aurora PostgreSQL Instance (Reader Replica)
# =============================================================================
# Provides HA failover capability: if the writer fails, Aurora automatically
# promotes this reader to writer (~30s failover vs minutes without a reader).
# Also serves read traffic via the cluster reader endpoint.
# =============================================================================
resource "aws_rds_cluster_instance" "aurora_reader" {
  count = var.create_reader_instance ? 1 : 0

  cluster_identifier              = aws_rds_cluster.aurora.id
  identifier                     = local.aurora_reader_instance_name
  instance_class                 = var.use_serverless_v2 ? "db.serverless" : var.instance_class
  engine                         = aws_rds_cluster.aurora.engine
  engine_version                 = aws_rds_cluster.aurora.engine_version
  promotion_tier                 = 1

  # Performance and Monitoring
  monitoring_interval            = var.monitoring_interval
  monitoring_role_arn           = var.monitoring_interval > 0 ? (var.monitoring_role_arn != null ? var.monitoring_role_arn : aws_iam_role.rds_enhanced_monitoring[0].arn) : null
  performance_insights_enabled   = var.performance_insights_enabled
  performance_insights_retention_period = var.performance_insights_retention_period

  # Configuration
  apply_immediately             = var.apply_immediately

  tags = merge(local.common_tags, {
    Name  = local.aurora_reader_instance_name
    airid = var.airid
  })

  depends_on = [
    aws_iam_role_policy_attachment.rds_enhanced_monitoring,
    aws_rds_cluster_instance.aurora_writer
  ]
}
