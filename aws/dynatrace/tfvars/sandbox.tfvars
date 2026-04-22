# =============================================================================
# Dynatrace - Sandbox Overrides
# =============================================================================

environment_type   = "sandbox"
enable_dynatrace   = true
skip_cert_check    = true

activegate_resources = {
  requests_cpu    = "500m"
  requests_memory = "4Gi"
  limits_cpu      = "1000m"
  limits_memory   = "4Gi"
}
