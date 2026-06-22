# =============================================================================
# Products Base Configuration
# =============================================================================
# Technical settings shared across all environment types.
# These are defaults that can be overridden by environment-specific tfvars.
# =============================================================================

# =============================================================================
# Marketplace Configuration
# =============================================================================
enable_marketplace_irsa = true

# =============================================================================
# Canvas Configuration
# =============================================================================
canvas_enable_irsa = true

# =============================================================================
# Integration Hub - IH Agent S3 (code-analyser)
# =============================================================================
enable_ih_agent_s3 = true

# =============================================================================
# Canvas Codegen-Apps Configuration
# ECS Fargate substrate for user-provided codegen apps (see canvas-codegen.tf).
# Required per-env GitHub Environment variable passed by pipeline as -var:
#   codegen_apps_acm_certificate_arn — ACM cert covering *.${env}.apps.${domain}
# =============================================================================
enable_codegen_apps              = true
codegen_apps_log_retention_days  = 30
codegen_apps_enable_fargate_spot = true
codegen_apps_container_insights  = true