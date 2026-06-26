# =============================================================================
# Performance / Staging Environment (perf01, demo01, demo02, uat01)
# =============================================================================

enable_dynatrace          = true
enable_dynakube           = true
enable_rum_listener_rules = true
enable_s3_log_forwarder   = true

# ActiveGate
activegate_resources = {
  requests_cpu    = "500m"
  requests_memory = "4Gi"
  limits_cpu      = "2000m"
  limits_memory   = "4Gi"
}
activegate_replicas = 3
