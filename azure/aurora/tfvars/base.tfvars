# =============================================================================
# Aurora Module - Shared tfvars (all environment types)
# =============================================================================
# Core identity/handover variables are passed via -var by the workflow.
# administrator_password is supplied via TF_VAR_administrator_password (secret).

postgresql_version       = "16"
require_secure_transport = true
create_private_dns_zone  = true
database_name            = "postgres"
administrator_login      = "admincoe"
publish_handover_outputs = true
