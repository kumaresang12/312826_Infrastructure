# =============================================================================
# Milvus Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# Milvus Configuration
milvus_namespace    = "milvus"
milvus_release_name = "milvus"
milvus_chart_version = "5.0.23"  # Pinned 2026-06-30 (appVersion 2.6.19 - clears openssl CVEs)

# S3 Configuration
create_s3_bucket        = true
s3_bucket_force_destroy = false
s3_use_iam_role         = true

# Milvus Cluster Configuration
milvus_cluster_enabled = true
milvus_service_type    = "ClusterIP"
milvus_service_port    = 19530

# Storage Configuration
create_storage_class      = true
storage_class_name        = "ebs-gp3-sc"
set_storage_class_default = true

# Pulsar Configuration
pulsar_enabled   = false
pulsarv3_enabled    = true
# it's safe to always init - see the helm chart logic
# wherease there are some scenarios where -not- initing
# will deadlock startup
force_pulsar_init   = true

# ALB Integration (disabled by default)
enable_alb_integration = false
