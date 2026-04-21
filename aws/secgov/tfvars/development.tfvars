# =============================================================================
# SecGov Development Environment Configuration
# =============================================================================

environment_type = "development"

# Set to true for a clean environment where the namespace does not yet exist.
# Set to false if the security-api namespace already exists in the cluster
# (e.g., created by another module or a previous deployment)
create_namespace = true

# Enable automatic tenant_a Keycloak setup (realm + clients + users + roles).
# Cascaded from sandbox (devops17) after successful validation.
# The Keycloak pipeline must be applied first so that
# /{env}/riai/keycloak/external_url exists in SSM.
# Requires secrets: KEYCLOAK_ADMIN_PASSWORD, TENANT_USERS_PASSWORD
enable_tenant_setup = true

# Kafka topic defaults for development
kafka_topic_replication_factor  = 1
kafka_topic_retention_ms        = 1209600000  # 14 days
kafka_topic_min_insync_replicas = 1

# Audit - Keep jobs longer for debugging
db_init_job_ttl_seconds = 600

# OTel Monitoring — enabled in development for integration testing
enable_otel_monitoring                 = true
otel_alert_email                       = ""
otel_consumer_lag_threshold            = 2000
otel_lag_alarm_evaluation_periods      = 5
otel_pod_restart_threshold             = 5
otel_no_consumption_evaluation_periods = 3
otel_pg_error_threshold                = 10
otel_log_retention_days                = 14
