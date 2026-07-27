# =============================================================================
# Aurora Module - production profile
# =============================================================================
# Parallels aws/aurora tfvars/production.tfvars (db.r6g.2xlarge ~ MO_Standard_E8ds_v5).
environment_type = "production"

sku_name                     = "MO_Standard_E8ds_v5"
storage_mb                   = 131072
storage_auto_grow_enabled    = true
backup_retention_days        = 14
geo_redundant_backup_enabled = true
enable_high_availability     = true
standby_availability_zone    = "2"
read_replica_count           = 0
