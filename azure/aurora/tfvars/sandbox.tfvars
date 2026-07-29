# =============================================================================
# Aurora Module - sandbox profile
# =============================================================================
# Parallels aws/aurora tfvars/sandbox.tfvars (db.t4g.medium ~ B_Standard_B2s).
environment_type = "sandbox"

sku_name                     = "B_Standard_B2s"
storage_mb                   = 32768
storage_auto_grow_enabled    = true
backup_retention_days        = 7
geo_redundant_backup_enabled = false
enable_high_availability     = false
read_replica_count           = 0
