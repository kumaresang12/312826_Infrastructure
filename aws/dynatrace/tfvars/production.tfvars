# =============================================================================
# Dynatrace - Production Overrides
# =============================================================================

environment_type   = "production"
enable_dynatrace   = true
skip_cert_check    = false

activegate_resources = {
  requests_cpu    = "500m"
  requests_memory = "6Gi"
  limits_cpu      = "1000m"
  limits_memory   = "6Gi"
}
