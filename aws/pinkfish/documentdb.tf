resource "random_password" "docdb_master" {
  length  = 32
  special = false
}

resource "aws_docdb_subnet_group" "this" {
  name       = "${local.resource_prefix}pinkconnect-docdb"
  subnet_ids = aws_subnet.private[*].id
}

resource "aws_docdb_cluster_parameter_group" "this" {
  family = "docdb${split(".", var.docdb_engine_version)[0]}.0"
  name   = "${local.resource_prefix}pinkconnect-docdb"

  parameter {
    name  = "audit_logs"
    value = "enabled"
  }

  parameter {
    name  = "profiler"
    value = "enabled"
  }

  parameter {
    name  = "tls"
    value = "enabled"
  }
}

resource "aws_cloudwatch_log_group" "documentdb" {
  for_each = toset(["audit", "profiler"])

  name              = "/aws/docdb/${var.docdb_cluster_identifier}/${each.value}"
  retention_in_days = var.log_retention_days
  kms_key_id        = local.logs_kms_key_arn
}

resource "aws_docdb_cluster" "this" {
  cluster_identifier              = var.docdb_cluster_identifier
  engine                          = "docdb"
  engine_version                  = var.docdb_engine_version
  master_username                 = var.docdb_master_username
  master_password                 = random_password.docdb_master.result
  db_subnet_group_name            = aws_docdb_subnet_group.this.name
  db_cluster_parameter_group_name = aws_docdb_cluster_parameter_group.this.name
  vpc_security_group_ids          = [aws_security_group.documentdb.id]
  port                            = 27017
  storage_encrypted               = true
  kms_key_id                      = local.infrastructure_kms_key_arn
  backup_retention_period         = var.docdb_backup_retention_days
  preferred_backup_window         = var.docdb_preferred_backup_window
  preferred_maintenance_window    = var.docdb_preferred_maintenance_window
  enabled_cloudwatch_logs_exports = ["audit", "profiler"]
  deletion_protection             = var.docdb_deletion_protection
  apply_immediately               = var.docdb_apply_immediately
  skip_final_snapshot             = false
  final_snapshot_identifier       = "${var.docdb_cluster_identifier}-final"

  lifecycle {
    # prevent_destroy is always active to guard against accidental data loss.
    # OpenTofu 1.10 does not support dynamic lifecycle rules. To destroy the
    # cluster (e.g., full environment teardown in sandbox), first run:
    #   tofu state rm aws_docdb_cluster.this
    # Then delete the cluster manually or let CloudFormation retain it.
    prevent_destroy = true
  }

  depends_on = [aws_cloudwatch_log_group.documentdb]
}

resource "aws_docdb_cluster_instance" "this" {
  count = var.docdb_instance_count

  identifier                   = "${var.docdb_cluster_identifier}-${count.index + 1}"
  cluster_identifier           = aws_docdb_cluster.this.id
  instance_class               = var.docdb_instance_class
  engine                       = "docdb"
  auto_minor_version_upgrade   = true
  preferred_maintenance_window = var.docdb_preferred_maintenance_window
  promotion_tier               = count.index
}
