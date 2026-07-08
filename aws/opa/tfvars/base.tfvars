# =============================================================================
# OPA Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# =============================================================================
# OPA Configuration
# =============================================================================

# Kubernetes namespace for OPA
opa_namespace = "opa"

# S3 sync interval in seconds
opa_sync_interval_seconds = 60

# Data API persistence snapshot interval in seconds
opa_persist_interval_seconds = 5

# Number of days to retain non-current S3 object versions (overridden per environment)
opa_s3_noncurrent_version_days = 30

# =============================================================================
# Tagging Configuration (defaults)
# =============================================================================

# Default product name
product = "common"

# Default owner team
owner = "SRE"

# Default managing team
managed_by = "SRE IAC DevOps"

# =============================================================================
# OPA Policies S3 Sync
# =============================================================================

# Sync policy files from 312826_OPA_Policies repo to S3 on deployment.
# Set to false to skip sync on redeployments where policies haven't changed.
sync_opa_policies_s3 = true
