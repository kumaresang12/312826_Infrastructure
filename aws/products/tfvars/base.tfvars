# =============================================================================
# Products Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# =============================================================================
# Marketplace Configuration
# =============================================================================

# =============================================================================
# Canvas Configuration
# =============================================================================
canvas_enable_irsa = true

# =============================================================================
# Canvas Codegen-Apps Configuration
# ECS Fargate substrate for user-provided codegen apps (see canvas-codegen.tf).
# Required per-env GitHub Environment variable passed by pipeline as -var:
#   codegen_apps_acm_certificate_arn — ACM cert covering *.${env}-codegen-apps.${domain}
# =============================================================================
enable_codegen_apps              = true
codegen_apps_log_retention_days  = 30
codegen_apps_enable_fargate_spot = true
codegen_apps_container_insights  = true

# =============================================================================
# Module Specific Aurora Database Configuration
# =============================================================================

enable_canvas            = true
enable_tools             = true
enable_control_plane     = true
enable_control_tower     = true
enable_enterprise_memory = true
enable_integration_hub   = true

# These namespaces are intentional DB-init namespaces for admin secrets, configmaps,
# and one-shot initialization jobs. They are not the runtime namespaces for the apps.
# Application workloads still run in their own product namespaces such as canvas/tools.
# NOTE: values must be RFC 1123 subdomains (lowercase alphanumeric, '-' or '.'; no underscores).
canvas_db_namespace           = "canvas-db"
tools_db_namespace            = "tools-db"
controltower_db_namespace     = "controltower-db"
enterprisememory_db_namespace = "enterprisememory-db"
integration_hub_db_namespace  = "integrationhub-db"
controlplane_db_namespace     = "controlplane-db"

# Shared Aurora/PostgreSQL admin connection for init jobs
# aurora_endpoint is resolved via SSM lookup (/${environment_name}/riai/aurora/cluster_endpoint)
# To override, uncomment and set a literal value:
# aurora_endpoint = "your-aurora-cluster-endpoint.rds.amazonaws.com"
postgresql_admin_user = "admincoe"
postgresql_port       = 5432
postgresql_ssl_mode   = "require"

# DB init job image/settings (non-Flyway)
db_init_image           = "postgres:15-alpine"
db_init_job_ttl_seconds = 300

# Granular Environment Access
keycloak_default_group_mode = "permissive" # permissive | restricted

# Multi-database definition for Canvas
canvas_databases = {
  canvas_backend = {
    database_name = "canvas_backend"
    db_user       = "canvas_be_user"
    db_schema     = "canvas_backend"
    db_password   = ""
  }

  canvas_em = {
    database_name = "canvas_em"
    db_user       = "canvas_em_user"
    db_schema     = "canvas_em"
    db_password   = ""
  }

  notifications = {
    database_name = "notifications"
    db_user       = "notifications_user"
    db_schema     = "notifications"
    db_password   = ""
  }

  guardrails = {
    database_name = "guardrails"
    db_user       = "guardrails_user"
    db_schema     = "guardrails"
    db_password   = ""
  }

  agent_registry = {
    database_name = "agent_registry"
    db_user       = "agent_registry_user"
    db_schema     = "agent_registry"
    db_password   = ""
  }
}

# Database definition for Control Tower 

controltower_databases = {
  controltower = {
    database_name = "controltower"
    db_user       = "controltower_user"
    db_schema     = "controltower"
    db_password   = ""
  }
}

# Database definition for Control Plane

controlplane_databases = {
  controlplane = {
    database_name = "controlplane"
    db_user       = "controlplane_user"
    db_schema     = "controlplane"
    db_password   = ""
  }
}

# Database definition for Enterprise Memory

enterprisememory_databases = {
  enterprisememory = {
    database_name = "enterprisememory"
    db_user       = "enterprisememory_user"
    db_schema     = "enterprisememory"
    db_password   = ""
  }

  # Since there is a password restriction, new parameter has been added

  cognee = {
    database_name     = "cognee"
    db_user           = "cognee_user"
    db_schema         = "cognee"
    db_password       = ""
    url_safe_password = true
  }
}

# Database definition for Integration Hub

integrationhub_databases = {
  integrationhub = {
    database_name = "integrationhub"
    db_user       = "integrationhub_user"
    db_schema     = "integrationhub"
    db_password   = ""
  }
}

# Database definition for tools

tools_databases = {
  tools = {
    database_name = "tools"
    db_user       = "tools_user"
    db_schema     = "tools"
    db_password   = ""
  }
}

# Database definition for talent acquisition

talent_acquisition_databases = {
  talent_acquisition = {
    database_name = "talentacquisition"
    db_user       = "talentacquisition_user"
    db_schema     = "talentacquisition"
    db_password   = ""
  }
}
