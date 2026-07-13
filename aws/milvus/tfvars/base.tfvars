# =============================================================================
# Milvus Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# Milvus Configuration
milvus_namespace     = "milvus"
milvus_release_name  = "milvus"
milvus_chart_version = "5.0.22" # Pinned 2026-06-18 (latest - fixes etcd/pulsar CVEs)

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
pulsarv3_enabled = true

# ALB Integration (disabled by default)
enable_alb_integration = false

# =============================================================================
# Milvus Backup Tool
# =============================================================================
# The milvus-backup tool is opt-in per environment. When enabled it deploys:
#   - Namespace `milvus-backup` with a dedicated ServiceAccount (IRSA)
#   - Deployment (milvusdb/milvus-backup:v0.5.15) in server mode on port 8080
#   - ClusterIP Service and ConfigMap
#   - CronJob triggering nightly backups via REST API
#   - Per-env S3 bucket ${env}-${client_id}-database-backup-s3 with
#     `milvus/` prefix (shared across future DBs like Memgraph/Aurora)
# =============================================================================

enable_milvus_backup         = false
milvus_backup_image          = "milvusdb/milvus-backup:v0.5.15"
milvus_backup_namespace      = "milvus-backup"
milvus_backup_service_port   = 8080
milvus_backup_s3_prefix      = "milvus"
milvus_backup_cron_enabled   = true
milvus_backup_cron_schedule  = "0 2 * * *"
milvus_backup_retention_days = 7

