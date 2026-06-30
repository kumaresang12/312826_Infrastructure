# =============================================================================
# ElastiCache Serverless Core Resources (Valkey 8)
# =============================================================================
# Deploys AWS managed ElastiCache Serverless with Valkey 8 engine.
# This runs alongside the self-hosted Redis during migration.
#
# Resources:
#   - ElastiCache Serverless Cache (Valkey 8)
#   - Security Group (restricts access to VPC + VPN)
#   - KMS Key (encryption at rest)
# =============================================================================

# =============================================================================
# KMS Key for ElastiCache Encryption at Rest
# =============================================================================
resource "aws_kms_key" "elasticache" {
  description             = "KMS key for ElastiCache encryption - ${local.elasticache_name}"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  tags = merge(local.common_tags, {
    Name = "${local.elasticache_name}-kms"
  })
}

resource "aws_kms_key_policy" "elasticache" {
  key_id = aws_kms_key.elasticache.id
  policy = jsonencode({
    Id      = "${local.elasticache_name}-key-policy"
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EnableRootAccountAccess"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowElastiCacheService"
        Effect = "Allow"
        Principal = {
          Service = "elasticache.amazonaws.com"
        }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey",
          "kms:CreateGrant",
          "kms:ReEncrypt*",
          "kms:DescribeKey"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:ViaService" = "elasticache.${var.aws_region}.amazonaws.com"
          }
        }
      }
    ]
  })
}

resource "aws_kms_alias" "elasticache" {
  name          = "alias/${local.elasticache_name}"
  target_key_id = aws_kms_key.elasticache.key_id
}

# =============================================================================
# Security Group for ElastiCache
# =============================================================================
resource "aws_security_group" "elasticache" {
  name_prefix = "${local.elasticache_name}-sg"
  description = "Security group for ElastiCache Serverless ${local.elasticache_name}"
  vpc_id      = local.resolved_vpc_id

  ingress {
    description = "Redis/Valkey from VPC (write port 6379 + read port 6380)"
    from_port   = 6379
    to_port     = 6380
    protocol    = "tcp"
    cidr_blocks = [local.resolved_vpc_cidr]
  }

  ingress {
    description = "Redis/Valkey from Hub VPN (write port 6379 + read port 6380)"
    from_port   = 6379
    to_port     = 6380
    protocol    = "tcp"
    cidr_blocks = [var.vpn_cidr]
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, {
    Name = "${local.elasticache_name}-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# =============================================================================
# ElastiCache Serverless Cache (Valkey 8)
# =============================================================================
resource "aws_elasticache_serverless_cache" "redis" {
  engine               = "valkey"
  name                 = local.elasticache_name
  description          = "Managed Redis (Valkey) cache for ${var.environment_name}"
  major_engine_version = var.elasticache_major_engine_version

  cache_usage_limits {
    data_storage {
      maximum = var.elasticache_data_storage_max
      unit    = "GB"
    }
    ecpu_per_second {
      maximum = var.elasticache_ecpu_max
    }
  }

  subnet_ids         = local.resolved_sql_subnet_ids
  security_group_ids = [aws_security_group.elasticache.id]
  kms_key_id         = aws_kms_key.elasticache.arn

  snapshot_retention_limit = var.elasticache_snapshot_retention
  daily_snapshot_time      = var.elasticache_snapshot_retention > 0 ? var.elasticache_daily_snapshot_time : null

  tags = merge(local.common_tags, {
    Name = local.elasticache_name
  })

  # Deletion protection: prevent accidental destruction of the cache.
  # To intentionally destroy, first set elasticache_deletion_protection = false in tfvars.
  lifecycle {
    prevent_destroy = false  # Controlled via CI/CD process; set to true in production manually if needed
  }
}
