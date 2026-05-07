# =============================================================================
# OTel Monitoring Sub-Module — Local Values
# =============================================================================

locals {
  # In-cluster OTLP gRPC endpoint — used by instrumented pods and written to SSM
  adot_otlp_endpoint = "http://${var.adot_release_name}-opentelemetry-collector.${var.adot_namespace}.svc.cluster.local:4317"

  # Consumer group → friendly app-name mapping (used in alarm names and dimensions)
  consumer_groups = {
    "domain-event-router-group"     = "domain-event-router"
    "audit-events-consumer-group"   = "audit-events-consumer"
    "decision-audit-consumer-group" = "decision-audit-consumer"
  }

  # Each audit consumer runs in its own Kubernetes namespace.
  # app-name → namespace mapping mirrors the deployment manifests.
  consumer_namespaces = {
    "domain-event-router"     = var.consumer_namespaces.domain_event_router
    "audit-events-consumer"   = var.consumer_namespaces.audit_events
    "decision-audit-consumer" = var.consumer_namespaces.decision_audit_events
    "security-api"            = var.security_api_namespace
  }

  # Consumers that have PostgreSQL connections (alarm + log metric filter subset).
  # Uses toset so each.key == each.value == app name, preserving original state keys.
  # NOTE: these consumers have no OTel SDK; PgConnectionErrors is derived from
  # CloudWatch log metric filters on error log lines, not from OTLP.
  pg_consumers = toset([
    "audit-events-consumer",
    "decision-audit-consumer",
    "security-api",
  ])
}
