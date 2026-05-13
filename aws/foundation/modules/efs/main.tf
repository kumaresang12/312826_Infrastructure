# EFS File System
resource "aws_efs_file_system" "efs" {
  creation_token   = var.creation_token != null ? var.creation_token : var.efs_name
  performance_mode = var.performance_mode
  throughput_mode  = var.throughput_mode
  encrypted        = var.encrypted
  kms_key_id      = var.kms_key_id

  dynamic "lifecycle_policy" {
    for_each = var.lifecycle_policy != null ? [var.lifecycle_policy] : []
    content {
      transition_to_ia                    = lookup(lifecycle_policy.value, "transition_to_ia", null)
      transition_to_primary_storage_class = lookup(lifecycle_policy.value, "transition_to_primary_storage_class", null)
    }
  }

  provisioned_throughput_in_mibps = var.throughput_mode == "provisioned" ? var.provisioned_throughput_in_mibps : null

  tags = merge(var.tags, {
    Name = var.efs_name
  })

  lifecycle {
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# EFS Backup Policy
resource "aws_efs_backup_policy" "policy" {
  count = var.enable_backup_policy ? 1 : 0

  file_system_id = aws_efs_file_system.efs.id

  backup_policy {
    status = "ENABLED"
  }
}

# EFS File System Policy - Enforce in-transit encryption
# This policy matches what AWS Console creates when enabling "Enforce in-transit encryption"
resource "aws_efs_file_system_policy" "policy" {
  count = var.enforce_in_transit_encryption ? 1 : 0

  file_system_id = aws_efs_file_system.efs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "EnforceInTransitEncryption"
    Statement = [
      {
        Sid    = "AllowMountTargetAccess"
        Effect = "Allow"
        Principal = {
          AWS = "*"
        }
        Action = [
          "elasticfilesystem:ClientRootAccess",
          "elasticfilesystem:ClientWrite",
          "elasticfilesystem:ClientMount"
        ]
        Condition = {
          Bool = {
            "elasticfilesystem:AccessedViaMountTarget" = "true"
          }
        }
      },
      {
        Sid    = "DenyInsecureTransport"
        Effect = "Deny"
        Principal = {
          AWS = "*"
        }
        Action = "*"
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      }
    ]
  })

  # AWS normalizes the policy JSON, which can cause perpetual drift
  lifecycle {
    ignore_changes = [policy]
  }
}

# Security Group for EFS (if creating one)
resource "aws_security_group" "efs" {
  count = var.create_security_group ? 1 : 0

  name_prefix = "${var.efs_name}-sg"
  description = "Security group for EFS ${var.efs_name}"
  vpc_id      = var.vpc_id

  ingress {
    description = "NFS"
    from_port   = 2049
    to_port     = 2049
    protocol    = "tcp"
    cidr_blocks = length(var.allowed_cidr_blocks) > 0 ? var.allowed_cidr_blocks : [data.aws_vpc.selected.cidr_block]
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
    description = "All traffic within VPC"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [data.aws_vpc.selected.cidr_block]
  }

  tags = merge(var.tags, {
    Name = "${var.efs_name}-efs-sg"
  })

  lifecycle {
    create_before_destroy = true
    ignore_changes = [
      tags["EnvironmentType"],
    ]
  }
}

# EFS Mount Targets
resource "aws_efs_mount_target" "efs" {
  count = length(var.subnet_ids)

  file_system_id  = aws_efs_file_system.efs.id
  subnet_id       = var.subnet_ids[count.index]
  security_groups = var.create_security_group ? [aws_security_group.efs[0].id] : var.security_group_ids
}

# Data source for VPC information
data "aws_vpc" "selected" {
  id = var.vpc_id
}