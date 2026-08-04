# =============================================================================
# Aurora Module - Input Variables (Azure)
# =============================================================================

# -----------------------------------------------------------------------------
# Environment & identity
# -----------------------------------------------------------------------------
variable "subscription_id" {
  description = "Azure subscription ID to deploy into. Empty = use the ambient subscription (az login / OIDC)."
  type        = string
  default     = ""
}

variable "location" {
  description = "Azure region (e.g. eastus). Parallels AWS aws_region."
  type        = string
}

variable "environment_name" {
  description = "Environment name, used in resource names + handover prefix (e.g. devops18, prod01)."
  type        = string

  validation {
    condition     = length(var.environment_name) > 0
    error_message = "environment_name must not be empty."
  }
}

variable "environment_type" {
  description = "Account/environment classification."
  type        = string
  default     = "sandbox"

  validation {
    condition     = contains(["production", "staging", "engineering", "sandbox"], var.environment_type)
    error_message = "environment_type must be one of: production, staging, engineering, sandbox."
  }
}

variable "client_id" {
  description = "Short client identifier used in names + handover prefix (e.g. riai)."
  type        = string
  default     = "riai"
}

variable "product" {
  description = "Product/vertical tag (Project)."
  type        = string
  default     = "common"
}

variable "owner" {
  description = "Owning team tag."
  type        = string
  default     = "SRE"
}

variable "managed_by" {
  description = "ManagedBy tag."
  type        = string
  default     = "SRE IAC DevOps"
}

# -----------------------------------------------------------------------------
# Resource group
# -----------------------------------------------------------------------------
variable "resource_group_name" {
  description = "Resource group for the PostgreSQL resources. Empty = derive '<env>-<client>-postgres-rg'."
  type        = string
  default     = ""
}

variable "create_resource_group" {
  description = "Create the resource group (true) or use an existing one (false)."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Network handover (from azure/network via Key Vault)
# -----------------------------------------------------------------------------
variable "key_vault_name" {
  description = "Handover Key Vault name (see azure/parameter-store). Used to read network inputs and publish postgres outputs."
  type        = string
}

variable "key_vault_resource_group_name" {
  description = "Resource group of the handover Key Vault."
  type        = string
}

variable "read_network_from_key_vault" {
  description = "Read VNet/subnet IDs from the handover Key Vault (true). If false, supply them via *_override variables."
  type        = bool
  default     = true
}

variable "vnet_id_override" {
  description = "Explicit VNet ID (used when read_network_from_key_vault = false). Needed for the private DNS zone VNet link."
  type        = string
  default     = ""
}

variable "db_subnet_id_override" {
  description = "Explicit DB subnet ID (used when read_network_from_key_vault = false). Must be delegated to Microsoft.DBforPostgreSQL/flexibleServers."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Connectivity (private access via VNet injection)
# -----------------------------------------------------------------------------
variable "create_private_dns_zone" {
  description = "Create the private DNS zone + VNet link (true), or use an existing one (false)."
  type        = bool
  default     = true
}

variable "private_dns_zone_name" {
  description = "Private DNS zone name. Must end in '.private.postgres.database.azure.com'. Empty = derive '<env>-<client>-pg.private.postgres.database.azure.com'."
  type        = string
  default     = ""
}

variable "existing_private_dns_zone_id" {
  description = "Existing private DNS zone ID (used when create_private_dns_zone = false)."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# PostgreSQL engine & sizing
# -----------------------------------------------------------------------------
variable "postgresql_version" {
  description = "PostgreSQL major version (e.g. 16). Parallels Aurora engine_version 16.x."
  type        = string
  default     = "16"
}

variable "sku_name" {
  description = "Flexible Server compute SKU. Tier prefix B_ (Burstable), GP_ (General Purpose), MO_ (Memory Optimized). e.g. B_Standard_B2s (~ db.t4g.medium), MO_Standard_E8ds_v5 (~ db.r6g.2xlarge)."
  type        = string
  default     = "B_Standard_B2s"
}

variable "storage_mb" {
  description = "Storage size in MB (Aurora autoscaled; Flexible Server is fixed/auto-grow). e.g. 32768 = 32 GiB."
  type        = number
  default     = 32768
}

variable "storage_auto_grow_enabled" {
  description = "Enable storage auto-grow."
  type        = bool
  default     = true
}

variable "availability_zone" {
  description = "Primary availability zone for the server (e.g. \"1\")."
  type        = string
  default     = "1"
}

# -----------------------------------------------------------------------------
# Credentials (password auth, parity with Aurora master user/password)
# -----------------------------------------------------------------------------
variable "administrator_login" {
  description = "Admin username. Parallels Aurora master_username (admincoe)."
  type        = string
  default     = "admincoe"
}

variable "administrator_password" {
  description = "Admin password. Parallels Aurora master_password (supply via CI secret / TF_VAR_administrator_password)."
  type        = string
  sensitive   = true
}

variable "database_name" {
  description = "Default database to create. Parallels Aurora database_name (postgres)."
  type        = string
  default     = "postgres"
}

variable "databases" {
  description = "Optional additional databases to create (apps created their own out-of-band in AWS). Empty = parity with AWS."
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Backup & maintenance
# -----------------------------------------------------------------------------
variable "backup_retention_days" {
  description = "Backup retention in days (7-35). Parallels backup_retention_period."
  type        = number
  default     = 7
}

variable "geo_redundant_backup_enabled" {
  description = "Enable geo-redundant backups."
  type        = bool
  default     = false
}

variable "maintenance_window" {
  description = "Maintenance window. day_of_week 0=Sunday. Parallels preferred_maintenance_window (sun 04:00 UTC)."
  type = object({
    day_of_week  = number
    start_hour   = number
    start_minute = number
  })
  default = {
    day_of_week  = 0
    start_hour   = 4
    start_minute = 0
  }
}

# -----------------------------------------------------------------------------
# High availability & read replicas
# -----------------------------------------------------------------------------
variable "enable_high_availability" {
  description = "Enable zone-redundant HA standby (requires GP or MO SKU, not Burstable). Parallels Aurora's cluster failover."
  type        = bool
  default     = false
}

variable "standby_availability_zone" {
  description = "Availability zone for the HA standby (must differ from availability_zone)."
  type        = string
  default     = "2"
}

variable "read_replica_count" {
  description = "Number of read replicas to create (parallels Aurora reader endpoint; AWS module created none)."
  type        = number
  default     = 0
}

variable "read_replica_availability_zone" {
  description = "Availability zone for read replicas. Empty = let Azure choose."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Security / TLS
# -----------------------------------------------------------------------------
variable "require_secure_transport" {
  description = "Enforce SSL/TLS connections. Parallels the cluster parameter group rds.force_ssl = 1."
  type        = bool
  default     = true
}

variable "azure_extensions" {
  description = "PostgreSQL extensions to allow-list on the Flexible Server (azure.extensions server parameter). Azure blocks CREATE EXTENSION unless the extension is allow-listed here. Temporal's advanced-visibility schema requires btree_gin; pg_trgm is included for text search parity. Empty list leaves the parameter unmanaged."
  type        = list(string)
  default     = ["btree_gin", "pg_trgm"]
}

# -----------------------------------------------------------------------------
# Monitoring
# -----------------------------------------------------------------------------
variable "enable_diagnostics" {
  description = "Send server logs/metrics to a Log Analytics workspace (parallels CloudWatch logs export + enhanced monitoring)."
  type        = bool
  default     = false
}

variable "log_analytics_workspace_id" {
  description = "Log Analytics workspace ID for diagnostics (e.g. the one created by azure/foundation)."
  type        = string
  default     = ""
}

# -----------------------------------------------------------------------------
# Handover
# -----------------------------------------------------------------------------
variable "publish_handover_outputs" {
  description = "Write PostgreSQL outputs (endpoint, port, db name, credentials, ...) to the handover Key Vault."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# Tags
# -----------------------------------------------------------------------------
variable "tags" {
  description = "Extra tags merged into the standard tag set."
  type        = map(string)
  default     = {}
}
