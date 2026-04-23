# =============================================================================
# OpenViking Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# OpenViking Configuration
openviking_namespace    = "openviking"
openviking_release_name = "openviking"
openviking_version      = "v0.3.10"  # Pinned version - check releases at https://github.com/volcengine/OpenViking/releases

# Image Configuration
openviking_image_repository  = "ghcr.io/volcengine/openviking"
openviking_image_pull_policy = "IfNotPresent"

# Service Configuration
openviking_service_type = "ClusterIP"
openviking_service_port = 1933
replica_count           = 1

# Persistence Configuration (RocksDB)
persistence_enabled = true
persistence_size    = "20Gi"

# Storage Configuration (uses existing ebs-gp3-sc in cluster)
storage_class_name = "ebs-gp3-sc"

# Ingress (disabled by default)
ingress_enabled = false

# API Keys (empty by default - set via secrets or SSM)
use_secrets_from_ssm = false

# ALB Integration (disabled by default)
enable_alb_integration = false
