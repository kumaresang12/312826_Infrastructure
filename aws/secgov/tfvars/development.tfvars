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

# Kafka Configuration - PLAINTEXT (no authentication)
enable_kafka_user = false
kafka_security_protocol = "PLAINTEXT"
kafka_sasl_mechanism = "NONE"

# Kafka topic defaults for development
kafka_topic_replication_factor  = 1
kafka_topic_retention_ms        = 1209600000  # 14 days
kafka_topic_min_insync_replicas = 1

# Audit - Keep jobs longer for debugging
db_init_job_ttl_seconds = 600
