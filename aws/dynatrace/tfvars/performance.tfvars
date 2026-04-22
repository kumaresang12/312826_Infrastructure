# =============================================================================
# Dynatrace - Performance Environment Overrides (demo01, perf01)
# =============================================================================

environment_type   = "performance"
enable_dynatrace   = true
skip_cert_check    = true

activegate_resources = {
  requests_cpu    = "500m"
  requests_memory = "6Gi"
  limits_cpu      = "1000m"
  limits_memory   = "6Gi"
}
