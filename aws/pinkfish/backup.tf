resource "aws_backup_vault" "this" {
  count = var.enable_backup ? 1 : 0

  name        = var.backup_vault_name
  kms_key_arn = local.infrastructure_kms_key_arn
}

resource "aws_backup_vault_lock_configuration" "this" {
  count = var.enable_backup && var.enable_backup_vault_lock ? 1 : 0

  backup_vault_name   = aws_backup_vault.this[0].name
  changeable_for_days = 3
  min_retention_days  = var.backup_retention_days
  max_retention_days  = max(var.backup_retention_days, var.backup_copy_retention_days)
}

resource "aws_iam_role" "backup" {
  count = var.enable_backup ? 1 : 0

  name = "${local.resource_prefix}pinkfish-backup"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  count = var.enable_backup ? 1 : 0

  role       = aws_iam_role.backup[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "restore" {
  count = var.enable_backup ? 1 : 0

  role       = aws_iam_role.backup[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

resource "aws_backup_plan" "this" {
  count = var.enable_backup ? 1 : 0

  name = "${local.resource_prefix}pinkfish"

  rule {
    rule_name         = "daily-documentdb"
    target_vault_name = aws_backup_vault.this[0].name
    schedule          = var.backup_schedule

    lifecycle {
      delete_after = var.backup_retention_days
    }

    dynamic "copy_action" {
      for_each = var.backup_copy_destination_vault_arn == "" ? [] : [1]
      content {
        destination_vault_arn = var.backup_copy_destination_vault_arn
        lifecycle {
          delete_after = var.backup_copy_retention_days
        }
      }
    }
  }
}

resource "aws_backup_selection" "documentdb" {
  count = var.enable_backup ? 1 : 0

  iam_role_arn = aws_iam_role.backup[0].arn
  name         = "pinkconnect-documentdb"
  plan_id      = aws_backup_plan.this[0].id
  resources    = [aws_docdb_cluster.this.arn]
}
