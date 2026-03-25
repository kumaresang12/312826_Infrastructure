# =============================================================================
# MinIO Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# MinIO Configuration
minio_namespace    = "minio"
minio_release_name = "minio"
# minio_chart_version = ""  # Leave empty for latest version

# Deployment Mode
minio_mode = "standalone"

# Service Configuration
minio_service_type = "ClusterIP"
minio_service_port = 9000
minio_console_port = 9001

# Credentials
minio_root_user          = "admin"
store_credentials_in_ssm = true

# Service Account User (NOT the root user)
# A separate user is created with its own access key for S3 API access
minio_svc_user_name   = "minio-svc"
minio_svc_user_policy = "readwrite"

# Access Key for the Service Account User
# The secret key is auto-generated if not specified
minio_access_key_id = "minio-svc-key"

# Auto-create buckets (comma-separated, leave empty for none)
minio_default_buckets = ""

# =============================================================================
# ALB Integration (disabled by default, enable per environment)
# =============================================================================
enable_alb_integration = false
use_nginx_ingress      = true   # Use nginx-ingress for path rewriting (recommended)
nginx_ingress_class_name = "nginx"
expose_minio_api       = false

# Health Check Configuration
# Note: These are the INTERNAL paths that MinIO responds to, not the ALB route paths
# - Console health: "/" (MinIO Console root)
# - API health: "/minio/health/live" (MinIO built-in health endpoint)
minio_console_health_check_path = "/"
minio_api_health_check_path     = "/minio/health/live"
minio_health_check_interval     = 30
minio_health_check_timeout      = 5

# Listener Rule Priorities (must be unique across all services)
# Used priorities: Keycloak=100, Temporal=110, Milvus=120, nginx-ingress=200
alb_console_listener_rule_priority = 300
alb_api_listener_rule_priority     = 301

# Dedicated subdomain for MinIO S3 API (presigned URLs)
# When enabled, creates <environment_name>-minio.<domain_name> with a
# host-based ALB rule so presigned URLs work correctly.
# DNS CNAME for <environment_name>-minio.<domain_name> must point to the ALB.
# ACM certificate must cover this subdomain (wildcard cert recommended).
enable_minio_api_subdomain               = true
alb_api_subdomain_listener_rule_priority = 302
