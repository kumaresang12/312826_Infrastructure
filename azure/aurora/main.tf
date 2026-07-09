# =============================================================================
# Aurora Module - Root (Azure)
# =============================================================================
# Azure equivalent of aws/aurora. Provisions an Azure Database for PostgreSQL
# Flexible Server with VNet-integrated private access (mirroring Aurora's
# private DB subnet group + security group), TLS enforcement, backups,
# optional zone-redundant HA, and optional read replicas.
#
# AWS -> Azure resource mapping:
#   aws_rds_cluster + aws_rds_cluster_instance  -> azurerm_postgresql_flexible_server
#   aws_db_subnet_group                          -> delegated_subnet_id (DB subnet from network)
#   aws_security_group                           -> NSG on the DB subnet (azure/network) + private access
#   aws_rds_cluster_parameter_group (force_ssl)  -> azurerm_postgresql_flexible_server_configuration (require_secure_transport)
#   aws_iam_role (enhanced monitoring)           -> azurerm_monitor_diagnostic_setting (optional)
#   reader_endpoint                              -> read replicas (optional)
# =============================================================================

data "azurerm_subscription" "current" {}

locals {
  name_prefix = "${var.environment_name}-${lower(var.client_id)}"

  rg_name = var.resource_group_name != "" ? var.resource_group_name : "${local.name_prefix}-postgres-rg"

  # Flexible Server name: globally unique, 3-63 chars, lowercase alphanumeric + hyphen.
  server_name = "${local.name_prefix}-pg"

  private_dns_zone_name = var.private_dns_zone_name != "" ? var.private_dns_zone_name : "${local.name_prefix}-pg.private.postgres.database.azure.com"

  common_tags = merge({
    EnvironmentName = var.environment_name
    EnvironmentType = var.environment_type
    ClientId        = var.client_id
    Project         = var.product
    Owner           = var.owner
    ManagedBy       = var.managed_by
  }, var.tags)
}

# -----------------------------------------------------------------------------
# Resource group
# -----------------------------------------------------------------------------
resource "azurerm_resource_group" "main" {
  count    = var.create_resource_group ? 1 : 0
  name     = local.rg_name
  location = var.location
  tags     = local.common_tags
}

data "azurerm_resource_group" "main" {
  count = var.create_resource_group ? 0 : 1
  name  = local.rg_name
}

locals {
  rg_location = var.create_resource_group ? azurerm_resource_group.main[0].location : data.azurerm_resource_group.main[0].location
}

# -----------------------------------------------------------------------------
# Private DNS zone (private access) — parallels the private DB subnet group
# -----------------------------------------------------------------------------
resource "azurerm_private_dns_zone" "postgres" {
  count               = var.create_private_dns_zone ? 1 : 0
  name                = local.private_dns_zone_name
  resource_group_name = local.rg_name
  tags                = local.common_tags

  depends_on = [azurerm_resource_group.main]
}

resource "azurerm_private_dns_zone_virtual_network_link" "postgres" {
  count                 = var.create_private_dns_zone ? 1 : 0
  name                  = "${local.name_prefix}-pg-dns-link"
  resource_group_name   = local.rg_name
  private_dns_zone_name = azurerm_private_dns_zone.postgres[0].name
  virtual_network_id    = local.resolved_vnet_id
  registration_enabled  = false
  tags                  = local.common_tags
}

locals {
  effective_private_dns_zone_id = var.create_private_dns_zone ? azurerm_private_dns_zone.postgres[0].id : var.existing_private_dns_zone_id
}

# -----------------------------------------------------------------------------
# PostgreSQL Flexible Server — parallels the Aurora cluster + writer instance
# -----------------------------------------------------------------------------
resource "azurerm_postgresql_flexible_server" "main" {
  name                = local.server_name
  resource_group_name = local.rg_name
  location            = local.rg_location
  version             = var.postgresql_version

  # Private access (VNet injection) — mirrors Aurora's private subnet group.
  delegated_subnet_id           = local.resolved_db_subnet_id
  private_dns_zone_id           = local.effective_private_dns_zone_id
  public_network_access_enabled = false

  administrator_login    = var.administrator_login
  administrator_password = var.administrator_password

  sku_name          = var.sku_name
  storage_mb        = var.storage_mb
  auto_grow_enabled = var.storage_auto_grow_enabled

  zone = var.availability_zone

  backup_retention_days        = var.backup_retention_days
  geo_redundant_backup_enabled = var.geo_redundant_backup_enabled

  dynamic "high_availability" {
    for_each = var.enable_high_availability ? [1] : []
    content {
      mode                      = "ZoneRedundant"
      standby_availability_zone = var.standby_availability_zone
    }
  }

  maintenance_window {
    day_of_week  = var.maintenance_window.day_of_week
    start_hour   = var.maintenance_window.start_hour
    start_minute = var.maintenance_window.start_minute
  }

  tags = local.common_tags

  lifecycle {
    # Mirror the AWS module's ignore_changes on master_password; rotate
    # passwords out-of-band. zone/standby can flip during HA failover.
    ignore_changes = [
      administrator_password,
      zone,
      high_availability[0].standby_availability_zone,
    ]
  }

  depends_on = [
    azurerm_private_dns_zone_virtual_network_link.postgres,
    azurerm_resource_group.main,
  ]
}

# -----------------------------------------------------------------------------
# TLS enforcement — parallels rds.force_ssl = 1
# -----------------------------------------------------------------------------
resource "azurerm_postgresql_flexible_server_configuration" "require_secure_transport" {
  name      = "require_secure_transport"
  server_id = azurerm_postgresql_flexible_server.main.id
  value     = var.require_secure_transport ? "on" : "off"
}

# -----------------------------------------------------------------------------
# Allow-listed extensions — parallels shared_preload_libraries / RDS extensions
# -----------------------------------------------------------------------------
# Azure Flexible Server rejects CREATE EXTENSION for any extension that is not
# named in the azure.extensions server parameter. Temporal's advanced-visibility
# schema (v1.2/advanced_visibility.sql) runs `CREATE EXTENSION btree_gin`, so it
# must be allow-listed here (pg_trgm is included for visibility text search).
# This is a dynamic parameter (no server restart required).
resource "azurerm_postgresql_flexible_server_configuration" "azure_extensions" {
  count = length(var.azure_extensions) > 0 ? 1 : 0

  name      = "azure.extensions"
  server_id = azurerm_postgresql_flexible_server.main.id
  value     = join(",", var.azure_extensions)
}

# -----------------------------------------------------------------------------
# Databases — parallels Aurora database_name (+ optional extras)
# -----------------------------------------------------------------------------
# Azure Flexible Server auto-creates a built-in "postgres" maintenance database
# as part of the server. Only manage a dedicated default database when a
# different name is requested; when database_name = "postgres" we rely on the
# auto-created system DB (avoids the "already exists" create collision). The
# handover secret/output still publish var.database_name in both cases.
resource "azurerm_postgresql_flexible_server_database" "default" {
  count = var.database_name == "postgres" ? 0 : 1

  name      = var.database_name
  server_id = azurerm_postgresql_flexible_server.main.id
  charset   = "UTF8"
  collation = "en_US.utf8"

  lifecycle {
    prevent_destroy = false
  }
}

resource "azurerm_postgresql_flexible_server_database" "extra" {
  for_each = toset(var.databases)

  name      = each.value
  server_id = azurerm_postgresql_flexible_server.main.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}

# -----------------------------------------------------------------------------
# Read replicas — parallels the Aurora reader endpoint (AWS module created none)
# -----------------------------------------------------------------------------
resource "azurerm_postgresql_flexible_server" "replica" {
  count = var.read_replica_count

  name                = "${local.server_name}-replica-${count.index + 1}"
  resource_group_name = local.rg_name
  location            = local.rg_location

  create_mode      = "Replica"
  source_server_id = azurerm_postgresql_flexible_server.main.id

  zone = var.read_replica_availability_zone != "" ? var.read_replica_availability_zone : null

  tags = local.common_tags

  lifecycle {
    ignore_changes = [zone]
  }
}

# -----------------------------------------------------------------------------
# Diagnostics — parallels CloudWatch logs export + enhanced monitoring
# -----------------------------------------------------------------------------
resource "azurerm_monitor_diagnostic_setting" "postgres" {
  count = (var.enable_diagnostics && var.log_analytics_workspace_id != "") ? 1 : 0

  name                       = "${local.server_name}-diag"
  target_resource_id         = azurerm_postgresql_flexible_server.main.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category = "PostgreSQLLogs"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}
