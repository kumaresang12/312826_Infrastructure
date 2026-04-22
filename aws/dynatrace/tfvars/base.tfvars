# =============================================================================
# Dynatrace - Shared Defaults
# =============================================================================

client_id  = "riai"
product    = "riai"
owner      = "RI.AI SRE Devops Team"
managed_by = "opentofu"

# Operator
operator_chart_version = "1.4.1"
dynatrace_namespace    = "dynatrace"

# ActiveGate
activegate_capabilities = ["routing", "kubernetes-monitoring", "dynatrace-api"]

# Features
enable_log_monitoring      = true
enable_metadata_enrichment = true
